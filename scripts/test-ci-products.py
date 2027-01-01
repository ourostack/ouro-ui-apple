#!/usr/bin/env python3
"""Offline identity and corruption regressions for the shared simulator build."""
import importlib.util
import io
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("products", Path(__file__).with_name("ci-products.py"))
products = importlib.util.module_from_spec(spec)
spec.loader.exec_module(products)
real_identity = products.identity


class ProductTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.folder = self.root / "Products"
        self.folder.mkdir()
        self.recorded = {
            "revision": "1" * 40, "scheme": "App", "configuration": "Debug",
            "xcode": "Xcode 27.1\nBuild version 18A1",
            "sdk_build": "24A1", "architecture": "arm64",
        }
        self.stamp = self.root / "stamp.json"
        self.stamp.write_text(json.dumps(self.recorded), encoding="utf-8")
        self.run = self.folder / "App_iphonesimulator27.1-arm64.xctestrun"
        self.run.write_bytes(plistlib.dumps({"TestBundlePath": "__TESTROOT__/Debug-iphonesimulator/App.app"}))
        self.app = self.folder / "Debug-iphonesimulator" / "App.app"
        self.app.mkdir(parents=True)
        (self.app / "Info.plist").write_bytes(plistlib.dumps({
            "DTPlatformName": "iphonesimulator", "DTSDKBuild": "24A1",
            "DTXcodeBuild": "18A1", "CFBundleExecutable": "App",
        }))
        (self.app / "App").write_bytes(b"synthetic compiled product")
        self.packages = self.folder / products.PACKAGES
        self.packages.parent.mkdir()
        self.packages.write_text('{"pins": [], "version": 2}\n', encoding="utf-8")
        self.identity = patch.object(products, "identity", return_value=self.recorded).start()
        self.addCleanup(patch.stopall)
        patch.object(products, "command", return_value="arm64").start()

    def archive(self):
        archive = self.root / "products.tar"
        with tarfile.open(archive, "w") as bundle:
            bundle.add(self.folder, arcname="Products")
        return archive

    def sealed(self):
        products.seal(self.stamp, self.folder)
        return self.archive()

    def test_matching_products_and_wrong_identity(self):
        archive = self.sealed()
        products.check(archive)
        for name in ("revision", "scheme", "configuration", "xcode", "sdk_build", "architecture"):
            with self.subTest(name=name):
                self.identity.return_value = {**self.recorded, name: "different"}
                with self.assertRaisesRegex(ValueError, "another source"):
                    products.check(archive)
        self.identity.return_value = self.recorded

    def test_changed_binary_and_missing_manifest_fail(self):
        self.sealed()
        (self.app / "App").write_bytes(b"changed after compilation")
        with self.assertRaisesRegex(ValueError, "changed after sealing"):
            products.check(self.archive())
        (self.folder / products.MANIFEST).unlink()
        with self.assertRaisesRegex(ValueError, "lacks its sealed identity"):
            products.check(self.archive())

    def test_wrong_compiled_scheme_sdk_and_missing_tests_fail(self):
        self.run.rename(self.folder / "Other_iphonesimulator27.1-arm64.xctestrun")
        with self.assertRaisesRegex(ValueError, "requested scheme"):
            products.seal(self.stamp, self.folder)
        (self.folder / "Other_iphonesimulator27.1-arm64.xctestrun").rename(self.run)
        info = plistlib.loads((self.app / "Info.plist").read_bytes())
        info["DTSDKBuild"] = "other SDK"
        (self.app / "Info.plist").write_bytes(plistlib.dumps(info))
        with self.assertRaisesRegex(ValueError, "compiled app's SDK"):
            products.seal(self.stamp, self.folder)
        self.run.unlink()
        with self.assertRaisesRegex(ValueError, "single simulator"):
            products.seal(self.stamp, self.folder)

    def test_source_changes_after_recording_fail(self):
        self.identity.return_value = {**self.recorded, "revision": "2" * 40}
        with self.assertRaisesRegex(ValueError, "changed during compilation"):
            products.seal(self.stamp, self.folder)

    def test_preparation_cannot_change_tracked_source_behind_head(self):
        with patch.object(products, "identity", wraps=real_identity):
            with patch.object(subprocess, "run", return_value=subprocess.CompletedProcess([], 1, "", "")):
                with self.assertRaisesRegex(ValueError, "Preparation changed tracked source"):
                    products.identity()

    def test_ignored_project_scheme_and_prepared_source_change_identity(self):
        workspace = self.root / "App.xcworkspace"
        workspace.mkdir()
        (workspace / "contents.xcworkspacedata").write_text(
            '<Workspace><FileRef location="group:Generated.xcodeproj"/></Workspace>', encoding="utf-8"
        )
        names = [" Generated.swift", "Generated.xcodeproj/project.pbxproj",
                 "Generated.xcodeproj/xcshareddata/xcschemes/App.xcscheme"]
        for name in names:
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("prepared", encoding="utf-8")

        def answer(*args, **kwargs):
            if args[:2] == ("git", "ls-files"):
                return "\0".join(names) + "\0" if "--ignored" in args else ""
            return "1" * 40 if args[:2] == ("git", "rev-parse") else "toolchain"

        before = Path.cwd()
        os.chdir(self.root)
        try:
            with patch.dict(os.environ, {"PROJECT": "", "WORKSPACE": "App.xcworkspace", "SCHEME": "App"}):
                with patch.object(products, "command", side_effect=answer):
                    with patch.object(subprocess, "run", return_value=subprocess.CompletedProcess([], 0, "", "")):
                        recorded = real_identity()
                        self.assertEqual(set(recorded["prepared_source"]), set(names))
                        for name in names:
                            with self.subTest(input=name):
                                path = self.root / name
                                path.write_text("changed preparation", encoding="utf-8")
                                self.assertNotEqual(recorded, real_identity())
                                path.write_text("prepared", encoding="utf-8")
        finally:
            os.chdir(before)

    def test_package_evidence_is_required_and_sealed(self):
        self.packages.unlink()
        with self.assertRaisesRegex(ValueError, "tested-package evidence"):
            products.seal(self.stamp, self.folder)
        self.packages.write_text('{"pins": [{"identity": "ouro", "state": {"revision": "compiled"}}]}', encoding="utf-8")
        self.sealed()
        self.packages.write_text('{"pins": []}', encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "changed after sealing"):
            products.check(self.archive())

    def test_archive_cannot_escape_products(self):
        archive = self.sealed()
        with tarfile.open(archive, "a") as bundle:
            member = tarfile.TarInfo("Products/../../outside")
            bundle.addfile(member)
        with self.assertRaisesRegex(ValueError, "outside Products"):
            products.check(archive)

    def test_indirect_symlink_escape_and_cycles_fail_before_extraction(self):
        self.sealed()
        for links in [
            {"a/b": "../d", "escape": "a/b/../../outside"},
            {"a/B": "../d", "escape": "a/b/../../outside"},
            {"cycle-a": "cycle-b", "cycle-b": "cycle-a"},
        ]:
            with self.subTest(links=links):
                manifest = json.loads((self.folder / products.MANIFEST).read_text(encoding="utf-8"))
                manifest["files"].update({name: {"link": target} for name, target in links.items()})
                archive = self.root / "links.tar"
                with tarfile.open(archive, "w") as bundle:
                    for path in self.folder.rglob("*"):
                        if path.is_file() and path.name != products.MANIFEST:
                            bundle.add(path, arcname="Products/" + path.relative_to(self.folder).as_posix())
                    for name, target in links.items():
                        member = tarfile.TarInfo("Products/" + name)
                        member.type, member.linkname = tarfile.SYMTYPE, target
                        bundle.addfile(member)
                    data = json.dumps(manifest).encode()
                    member = tarfile.TarInfo("Products/" + products.MANIFEST)
                    member.size = len(data)
                    bundle.addfile(member, io.BytesIO(data))
                with self.assertRaisesRegex(ValueError, "link outside Products|cyclic"):
                    products.check(archive)

    def test_reused_package_versions_come_from_the_compiled_archive(self):
        self.packages.write_text('{"pins": [{"identity": "ouro", "state": {"revision": "compiled"}}]}', encoding="utf-8")
        (self.root / "app" / "App.xcodeproj").mkdir(parents=True)
        tooling = self.root / "tooling" / "scripts"
        tooling.mkdir(parents=True)
        scripts = Path(__file__).resolve().parent
        helper = (scripts / "tested-packages.sh").read_text(encoding="utf-8")
        helper = helper.replace("python3 -I", f'"{Path(sys.executable).as_posix()}" -I')
        (tooling / "tested-packages.sh").write_text(helper, encoding="utf-8")
        lines = (scripts.parent / ".github" / "workflows" / "feel-phones.yml").read_text(encoding="utf-8").splitlines()
        start = lines.index("      - name: The package versions in these compiled tests")
        start = next(i for i in range(start, len(lines)) if lines[i] == "        run: |") + 1
        body = []
        for line in lines[start:]:
            if line and not line.startswith("          "):
                break
            body.append(line[10:] if line else "")
        windows_bash = Path(os.environ.get("ProgramFiles", ""), "Git", "bin", "bash.exe")
        bash = str(windows_bash) if os.name == "nt" and windows_bash.is_file() else shutil.which("bash")
        self.assertIsNotNone(bash, "The workflow regression needs Bash.")
        script = "\n".join(["export PROJECT=App.xcodeproj PRODUCTS=Products RUNNER_TEMP=. GITHUB_STEP_SUMMARY=summary", *body])
        done = subprocess.run([bash, "-c", script], cwd=self.root, capture_output=True, text=True, timeout=10)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        saved = json.loads((self.root / "packages" / "Package.resolved").read_text(encoding="utf-8"))
        self.assertEqual(saved["pins"][0]["state"]["revision"], "compiled")
        self.assertIn("compiled", done.stdout)

    def test_workflow_identity_failure_cannot_unpack_or_pass_through_tee(self):
        runner = self.root / "runner"
        app = runner / "app"
        tooling = runner / "tooling" / "scripts"
        app.mkdir(parents=True)
        tooling.mkdir(parents=True)
        (tooling / "ci-products.py").write_text("", encoding="utf-8")
        windows_bash = Path(os.environ.get("ProgramFiles", ""), "Git", "bin", "bash.exe")
        bash = str(windows_bash) if os.name == "nt" and windows_bash.is_file() else shutil.which("bash")
        self.assertIsNotNone(bash, "The workflow regression needs Bash.")
        folder = Path(__file__).resolve().parent.parent / ".github" / "workflows"
        for file, name in [
            ("duo-tour.yml", "Verify and unpack this revision's compiled tests"),
            ("feel-phones.yml", "Verify this revision's compiled tests"),
        ]:
            with self.subTest(workflow=file):
                lines = (folder / file).read_text(encoding="utf-8").splitlines()
                start = lines.index("      - name: " + name)
                start = next(i for i in range(start, len(lines)) if lines[i] == "        run: |") + 1
                body = []
                for line in lines[start:]:
                    if line and not line.startswith("          "):
                        break
                    body.append(line[10:] if line else "")
                script = "\n".join([
                    "python3() { echo 'synthetic identity mismatch' >&2; return 1; }",
                    "tar() { echo unpacked > ../unpacked; }",
                    "export GITHUB_STEP_SUMMARY=../summary RUNNER_TEMP=. DERIVED=derived",
                    *body,
                ])
                done = subprocess.run([bash, "-c", script], cwd=app, capture_output=True, text=True, timeout=10)
                self.assertNotEqual(done.returncode, 0, done.stdout + done.stderr)
                self.assertIn("synthetic identity mismatch", done.stdout + done.stderr)
                self.assertFalse((runner / "unpacked").exists())


if __name__ == "__main__":
    unittest.main()
