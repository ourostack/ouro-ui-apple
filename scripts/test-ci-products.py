#!/usr/bin/env python3
"""Offline identity and corruption regressions for the shared simulator build."""
import importlib.util
import io
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import textwrap
import threading
import time
import unittest
from types import SimpleNamespace
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("products", Path(__file__).with_name("ci-products.py"))
products = importlib.util.module_from_spec(spec)
spec.loader.exec_module(products)
real_identity = products.identity
results_spec = importlib.util.spec_from_file_location("results", Path(__file__).with_name("ci-results.py"))
results = importlib.util.module_from_spec(results_spec)
results_spec.loader.exec_module(results)
simulator_spec = importlib.util.spec_from_file_location("simulator", Path(__file__).with_name("ci-simulator.py"))
simulator = importlib.util.module_from_spec(simulator_spec)
simulator_spec.loader.exec_module(simulator)


class CleanupGateTests(unittest.TestCase):
    def workflow(self, name):
        path = Path(__file__).resolve().parent.parent / ".github" / "workflows" / (name + ".yml")
        text = path.read_text(encoding="utf-8")
        body = text.split("      - name: After the tests\n", 1)[1]
        gate = body.split("        if: ", 1)[1].splitlines()[0]
        names = re.findall(r"^      - name: (.+)$", text, re.M)
        export = next(i for i, value in enumerate(names) if value.startswith("Keep every") and "with reused products" in value)
        self.assertLess(export, names.index("After the tests"))
        self.assertLess(names.index("After the tests"), names.index("Observe shutdown of every simulator this proof created"))
        self.assertIn("actions/upload-artifact", body)
        return gate

    def evaluate(self, gate, values):
        for key, value in values.items():
            gate = gate.replace(key, repr(value))
        gate = gate.replace("always()", "True").replace("&&", "and").replace("||", "or")
        return bool(eval(gate, {"__builtins__": {}}, {}))

    def test_duo_skipped_preparation_and_reserve_failures_reach_only_opted_in_cleanup(self):
        gate = self.workflow("duo-tour")
        for products_artifact, tests, reserve, expected in (
            ("", "skipped", "success", False),
            ("", "failure", "failure", False),
            ("", "failure", "success", True),
            ("products", "skipped", "failure", True),
            ("products", "failure", "failure", True),
            ("products", "success", "success", True),
        ):
            values = {"inputs.products-artifact": products_artifact, "inputs.after": "stop",
                      "steps.tests.conclusion": tests, "steps.after-time.outcome": reserve}
            with self.subTest(values=values):
                self.assertEqual(self.evaluate(gate, values), expected)
                self.assertFalse(self.evaluate(gate, {**values, "inputs.after": ""}))

    def test_feel_default_is_unchanged_and_cleanup_reaches_every_failed_or_skipped_attempt(self):
        gate = self.workflow("feel-phones")
        self.assertFalse(self.evaluate(gate, {"inputs.after": ""}))
        self.assertTrue(self.evaluate(gate, {"inputs.after": "stop"}))

    def test_initial_ps_failure_retains_startup_exit_diagnostics_before_cleanup(self):
        path = Path(__file__).resolve().parent.parent / ".github" / "workflows" / "products-proof.yml"
        text = path.read_text(encoding="utf-8")
        blocks = []
        for marker in ("      prepare: &fixture-prepare |\n", "      after: &fixture-after |\n"):
            body = text.split(marker, 1)[1].split("<<'PY'\n", 1)[1].split("        PY\n", 1)[0]
            blocks.append(textwrap.dedent(body))
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        environment = {
            "RUNNER_TEMP": str(root), "RUNNER_ENVIRONMENT": "github-hosted", "GITHUB_ACTIONS": "true", "JOB_MINUTES": "40",
            "GITHUB_REPOSITORY": "synthetic/app", "GITHUB_RUN_ID": "1", "GITHUB_RUN_ATTEMPT": "1",
            "GITHUB_JOB": "duo-tour", "GITHUB_SHA": "1" * 40,
        }
        (root / "product-fixture.log").write_text("http://127.0.0.1:4173\n")
        child = SimpleNamespace(pid=123, poll=lambda: 7, returncode=7)
        with patch.dict(os.environ, environment), patch.object(subprocess, "Popen", return_value=child), \
                patch.object(subprocess, "check_output", side_effect=subprocess.CalledProcessError(1, "ps")):
            with self.assertRaises(subprocess.CalledProcessError):
                exec(compile(blocks[0], "proof-start", "exec"), {})
            started = json.loads((root / "product-fixture.json").read_text())
            self.assertEqual(started["returncode"], 7)
            self.assertEqual(started["status"], "failed")
            with self.assertRaises(SystemExit):
                exec(compile(blocks[1], "proof-finish", "exec"), {})
        output = root / "duo-out"
        self.assertEqual(json.loads((output / "product-fixture-start.json").read_text()), started)
        self.assertIn("startup failed", (output / "product-fixture.log").read_text())
        self.assertEqual(json.loads((output / "product-fixture.json").read_text())["status"], "failed")

    def test_fixture_identity_is_observed_only_after_its_actual_ready_response(self):
        workflow = Path(__file__).resolve().parent.parent / ".github" / "workflows" / "products-proof.yml"
        body = workflow.read_text(encoding="utf-8").split("      prepare: &fixture-prepare |\n", 1)[1]
        body = textwrap.dedent(body.split("<<'PY'\n", 1)[1].split("        PY\n", 1)[0])
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        environment = {
            "RUNNER_TEMP": str(root), "RUNNER_ENVIRONMENT": "github-hosted", "GITHUB_ACTIONS": "true", "JOB_MINUTES": "40",
            "GITHUB_REPOSITORY": "synthetic/app", "GITHUB_RUN_ID": "1", "GITHUB_RUN_ATTEMPT": "1",
            "GITHUB_JOB": "duo-tour", "GITHUB_SHA": "1" * 40,
        }
        def becoming_ready():
            (root / "product-fixture.log").write_text("http://127.0.0.1:4173\n")
            return None
        child = SimpleNamespace(pid=123, poll=becoming_ready, returncode=None)
        def observe(*arguments, **options):
            self.assertIn("http://127.0.0.1:4173\n", (root / "product-fixture.log").read_text())
            return "actual settled interpreter identity"
        with patch.dict(os.environ, environment), patch.object(subprocess, "Popen", return_value=child) as launch, \
                patch.object(subprocess, "check_output", side_effect=observe), patch.object(time, "sleep"):
            exec(compile(body, "proof-start", "exec"), {})
        self.assertEqual(launch.call_args.args[0][0], sys.executable)
        record = json.loads((root / "product-fixture.json").read_text())
        self.assertEqual(record["status"], "running")
        self.assertEqual(record["identity"], "actual settled interpreter identity")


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
        self.run.write_bytes(plistlib.dumps({"UITargetAppPath": "__TESTROOT__/Debug-iphonesimulator/App.app"}))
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

    def test_ui_target_sdk_is_checked_not_xcodes_prebuilt_test_host(self):
        runner = self.folder / "Debug-iphonesimulator" / "AppUITests-Runner.app"
        runner.mkdir()
        (runner / "Info.plist").write_bytes(plistlib.dumps({
            "DTPlatformName": "iphonesimulator", "DTSDKBuild": "prebuilt SDK",
            "DTXcodeBuild": "prebuilt Xcode", "CFBundleExecutable": "AppUITests-Runner",
        }))
        (runner / "AppUITests-Runner").write_bytes(b"prebuilt XCTest host")
        self.run.write_bytes(plistlib.dumps({"UITargetAppPath": "__TESTROOT__/Debug-iphonesimulator/App.app",
                                            "TestHostPath": "__TESTROOT__/Debug-iphonesimulator/AppUITests-Runner.app"}))
        products.check(self.sealed())
        info = plistlib.loads((self.app / "Info.plist").read_bytes())
        info["DTSDKBuild"] = "another SDK"
        (self.app / "Info.plist").write_bytes(plistlib.dumps(info))
        with self.assertRaisesRegex(ValueError, "compiled SDK"):
            products.seal(self.stamp, self.folder)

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
        with self.assertRaisesRegex(ValueError, "compiled SDK"):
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


class OwnedSimulatorTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.environment = patch.dict(os.environ, {
            "RUNNER_TEMP": str(self.root), "GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "github-hosted",
            "GITHUB_REPOSITORY": "synthetic/app", "GITHUB_RUN_ID": "1", "GITHUB_RUN_ATTEMPT": "1",
            "GITHUB_JOB": "native", "GITHUB_SHA": "1" * 40, "OURO_RECORD_SIMULATOR": "1", "UDID": "",
        })
        self.environment.start()
        self.addCleanup(self.environment.stop)
        self.first = "00000000-0000-0000-0000-000000000001"
        self.second = "00000000-0000-0000-0000-000000000002"
        simulator.record_created("proof", self.first, "Synthetic phone", "Synthetic runtime")

    def test_foreign_or_stale_identity_never_calls_the_simulator(self):
        with patch.object(simulator, "simctl") as commands:
            with patch.dict(os.environ, {"UDID": self.second}), self.assertRaisesRegex(ValueError, "contradicts"):
                simulator.finish("proof")
            with patch.dict(os.environ, {"GITHUB_RUN_ID": "other"}), self.assertRaisesRegex(ValueError, "another job"):
                simulator.finish("proof")
            commands.assert_not_called()

    def test_incomplete_shared_or_foreign_creation_never_controls_the_simulator(self):
        for context in ({"GITHUB_SHA": ""}, {"RUNNER_ENVIRONMENT": "self-hosted"}):
            with self.subTest(context=context), patch.dict(os.environ, context), \
                    patch.object(simulator, "simctl") as commands, patch.object(simulator.subprocess, "run") as sdk:
                with self.assertRaisesRegex(ValueError, "GitHub-hosted"):
                    simulator.create("new-proof")
                commands.assert_not_called()
                sdk.assert_not_called()
        with patch.dict(os.environ, {"GITHUB_RUN_ID": "other"}), \
                patch.object(simulator, "simctl") as commands, patch.object(simulator.subprocess, "run") as sdk:
            with self.assertRaisesRegex(ValueError, "another job"):
                simulator.create("proof")
            commands.assert_not_called()
            sdk.assert_not_called()

    def test_foreign_or_retired_current_phone_cannot_wait_quiet_or_finish(self):
        with patch.dict(os.environ, {"UDID": self.second}), patch.object(simulator, "wait_boot") as waiting, \
                patch.object(simulator, "quiet") as controls:
            with self.assertRaisesRegex(ValueError, "latest creation"):
                simulator.main(["wait", "proof", "1"])
            with self.assertRaisesRegex(ValueError, "unique creation"):
                simulator.main(["quiet", self.second])
            waiting.assert_not_called()
            controls.assert_not_called()
        simulator.record_created("proof", self.second, "Synthetic phone", "Synthetic runtime")
        with patch.dict(os.environ, {"UDID": self.first}), patch.object(simulator, "simctl") as controls:
            with self.assertRaisesRegex(ValueError, "contradicts"):
                simulator.finish("proof")
            controls.assert_not_called()

    def test_every_created_attempt_has_actual_before_and_after_state(self):
        states = {self.first: "Booted"}
        calls = []

        def command(*args, **kwargs):
            calls.append(args)
            if args[0] == "shutdown":
                states[args[1]] = "Shutdown"
                return subprocess.CompletedProcess(args, 0, "", "")
            return subprocess.CompletedProcess(args, 0, json.dumps({"devices": {"runtime": [
                {"udid": identifier, "state": state} for identifier, state in states.items()
            ]}}), "")

        def replacement(name):
            simulator.record_created(name, self.second, "Synthetic phone", "Synthetic runtime")
            states[self.second] = "Booted"
            return self.second

        (simulator.state_dir() / f"{self.first}.log").write_text("Synthetic first boot failed.")
        with patch.object(simulator, "simctl", side_effect=command), patch.object(simulator, "create", side_effect=replacement), \
                patch.object(simulator, "wait_boot", side_effect=[1, 0]), patch.object(simulator, "boot"), \
                patch.object(simulator, "booted", return_value=0), patch.dict(os.environ, {"UDID": self.first}):
            self.assertEqual(simulator.main(["wait", "proof", "1"]), 0)
            with patch.dict(os.environ, {"UDID": self.second}):
                self.assertEqual(simulator.finish("proof"), 0)
        _, record = simulator.owned("proof")
        self.assertEqual({item["udid"] for item in record["created"]}, set(states))
        self.assertEqual({item["udid"] for item in record["shutdown"]}, set(states))
        self.assertTrue(all(item["after"]["state"] == "Shutdown" for item in record["shutdown"]))
        self.assertFalse(any(call[0] == "delete" for call in calls))

    def test_missing_malformed_failed_or_unobserved_shutdown_cannot_pass(self):
        for response in (
            subprocess.CompletedProcess([], 0, '{"devices":{}}', ""),
            subprocess.CompletedProcess([], 0, '{"devices":[]}', ""),
            subprocess.CompletedProcess([], 1, "", "failed"),
        ):
            with self.subTest(response=response), patch.object(simulator, "simctl", return_value=response):
                with self.assertRaises(ValueError):
                    simulator.shutdown_owned("proof", self.first)
        booted = subprocess.CompletedProcess([], 0, json.dumps({
            "devices": {"runtime": [{"udid": self.first, "state": "Booted"}]},
        }), "")
        failed = subprocess.CompletedProcess([], 1, "", "shutdown failed")
        with patch.object(simulator, "simctl", side_effect=[booted, failed, booted]), self.assertRaisesRegex(ValueError, "shutdown failed"):
            simulator.shutdown_owned("proof", self.first)
        with patch.object(simulator, "simctl", side_effect=[booted, subprocess.CompletedProcess([], 0, "", ""), booted]):
            with self.assertRaisesRegex(ValueError, "reach Shutdown"):
                simulator.shutdown_owned("proof", self.first)

    def test_failed_shutdown_retains_both_actual_states_and_the_error(self):
        snapshot = {"udid": self.first, "state": "Booted", "name": "Synthetic phone"}
        booted = subprocess.CompletedProcess([], 0, json.dumps({"devices": {"runtime": [snapshot]}}), "")
        with patch.object(simulator, "simctl", side_effect=[booted, subprocess.CompletedProcess([], 0, "", ""), booted]):
            self.assertEqual(simulator.finish("proof"), 1)
        _, record = simulator.owned("proof")
        self.assertEqual(record["shutdown"], [{"udid": self.first, "before": snapshot, "after": snapshot}])
        self.assertEqual(record["errors"][0]["udid"], self.first)
        self.assertIn("reach Shutdown", record["errors"][0]["error"])


class ResultTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.bundle = self.root / "real-input.xcresult"
        self.bundle.mkdir()
        self.output = self.root / "recording"

    def test_recursive_cases_and_raw_activity_associations_are_preserved(self):
        identifiers = ["First/test()", "Second/test(value: slash/and spaces)"]
        tree = {"testNodes": [{"children": [
            {"nodeType": "Test Case", "nodeIdentifier": identifier} for identifier in identifiers
        ]}]}
        activities = {}
        calls = []

        def sdk(*arguments):
            calls.append(arguments)
            if arguments[0] == "export":
                (self.output / "manifest.json").write_text("[]", encoding="utf-8")
                return ""
            if arguments[2] == "tests":
                return json.dumps(tree)
            activity = ' ' + json.dumps({
                "testIdentifier": arguments[-1],
                "testRuns": [{"activities": [{"title": "Pinch inward"}]}],
            }) + "\n"
            activities[arguments[-1]] = activity
            return activity

        with patch.object(results, "command", side_effect=sdk):
            results.export(self.bundle, self.output)
        metadata = self.output / "native-metadata"
        index = json.loads((metadata / "index.json").read_text(encoding="utf-8"))
        self.assertEqual(index["bundle"], str(self.bundle.resolve()))
        self.assertEqual(index["metadata"], str((metadata / "index.json").resolve()))
        collected = self.root / "collected" / "first"
        shutil.copytree(self.output, collected)
        self.assertEqual(json.loads((collected / "native-metadata" / "index.json").read_text()), index)
        self.assertEqual([case["identifier"] for case in index["cases"]], identifiers)
        for case in index["cases"]:
            self.assertEqual((metadata / case["file"]).read_text(encoding="utf-8"), activities[case["identifier"]])
        self.assertEqual([call[-1] for call in calls if call[2] == "activities"], identifiers)
        self.assertEqual(sum(call[0] == "export" for call in calls), 1)

    def test_missing_duplicate_and_malformed_cases_cannot_export(self):
        for raw in ("{}", '{"testNodes":[42]}', '{"testNodes":[null]}', '{"testNodes":[{}]}',
                    '{"testNodes":[{"children":42}]}', '{"testNodes":[{"nodeType":"Test Case"}]}',
                    '{"testNodes":[{"nodeType":"Test Case","nodeIdentifier":"same"},'
                    '{"nodeType":"Test Case","nodeIdentifier":"same"}]}', "not-json"):
            with self.subTest(raw=raw), patch.object(results, "command", return_value=raw):
                with self.assertRaises((ValueError, json.JSONDecodeError)):
                    results.export(self.bundle, self.output)
                self.assertFalse(self.output.exists())

    def test_interrupted_empty_attempt_records_zero_actual_cases_without_inventing_a_verdict(self):
        tree = '{"testNodes":[]}'

        def sdk(*arguments):
            if arguments[0] == "export":
                (self.output / "manifest.json").write_text("[]", encoding="utf-8")
                return ""
            return tree

        with patch.object(results, "command", side_effect=sdk):
            results.export(self.bundle, self.output)
        index = json.loads((self.output / "native-metadata" / "index.json").read_text(encoding="utf-8"))
        self.assertEqual(index["cases"], [])
        self.assertEqual((self.output / "native-metadata" / "tests.json").read_text(encoding="utf-8"), tree)

    def test_scalar_manifests_and_missing_or_foreign_activity_contexts_fail(self):
        for raw in ("null", '"not a manifest"', "42", "[{}]", '[{"attachments":[{}]}]'):
            with self.subTest(manifest=raw), self.assertRaises(ValueError):
                results.attachment_manifest(raw)
        for value in (
            {"error": "activities unavailable"},
            {"testIdentifier": "Other/test", "testRuns": [{"activities": []}]},
            {"testIdentifier": "One/test", "testRuns": []},
            {"testIdentifier": "One/test", "testRuns": [{"activities": [{"childActivities": []}]}]},
        ):
            with self.subTest(activity=value), self.assertRaises(ValueError):
                results.activity_document(json.dumps(value), "One/test")

    def test_sdk_failure_and_missing_manifest_are_not_success(self):
        with patch.object(results, "command", side_effect=subprocess.CalledProcessError(1, "xcrun")):
            with self.assertRaises(subprocess.CalledProcessError):
                results.export(self.bundle, self.output)
        tree = '{"testNodes":[{"nodeType":"Test Case","nodeIdentifier":"One/test"}]}'
        with patch.object(results, "command", side_effect=[tree, ""]):
            with self.assertRaisesRegex(ValueError, "manifest"):
                results.export(self.bundle, self.output)

    def test_always_export_keeps_second_attempt_when_first_export_fails(self):
        folder = self.root / "feel"
        (folder / "feel-attempt-1.xcresult").mkdir(parents=True)
        (folder / "feel.xcresult").mkdir()
        tooling = self.root / "tooling" / "scripts"
        tooling.mkdir(parents=True)
        (tooling / "ci-results.py").write_text("", encoding="utf-8")
        workflow = Path(__file__).resolve().parent.parent / ".github" / "workflows" / "feel-phones.yml"
        lines = workflow.read_text(encoding="utf-8").splitlines()
        start = lines.index("      - name: Keep every raw attempt's activities and attachments with reused products")
        run = next(i for i in range(start, len(lines)) if lines[i] == "        run: |")
        self.assertTrue(any("if: always()" in line for line in lines[start:run]))
        body = []
        for line in lines[run + 1:]:
            if line and not line.startswith("          "):
                break
            body.append(line[10:] if line else "")
        windows_bash = Path(os.environ.get("ProgramFiles", ""), "Git", "bin", "bash.exe")
        bash = str(windows_bash) if os.name == "nt" and windows_bash.is_file() else shutil.which("bash")
        self.assertIsNotNone(bash, "The workflow regression needs Bash.")
        script = "\n".join([
            "python3() { basename \"$3\" >> recorded; case \"$3\" in *attempt-1*) return 1;; esac; }",
            "export RUNNER_TEMP=.",
            *body,
        ])
        done = subprocess.run([bash, "-c", script], cwd=self.root, capture_output=True, text=True, timeout=10)
        self.assertNotEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual((self.root / "recorded").read_text(encoding="utf-8").splitlines(),
                         ["feel-attempt-1.xcresult", "feel.xcresult"])

    def test_missing_and_escaping_exported_files_fail(self):
        tree = '{"testNodes":[{"nodeType":"Test Case","nodeIdentifier":"One/test"}]}'
        for filename in ("missing.txt", "../outside.txt"):
            with self.subTest(filename=filename):
                output = self.root / filename.replace("/", "-")

                def sdk(*arguments):
                    if arguments[0] == "export":
                        (output / "manifest.json").write_text(json.dumps([
                            {"attachments": [{"exportedFileName": filename}]},
                        ]), encoding="utf-8")
                        return ""
                    return tree

                with patch.object(results, "command", side_effect=sdk), self.assertRaises(ValueError):
                    results.export(self.bundle, output)


@unittest.skipIf(os.name == "nt", "The actual hosted fixture process identity uses Unix ps and signals.")
class FixtureCleanupTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        workflow = Path(__file__).resolve().parent.parent / ".github" / "workflows" / "products-proof.yml"
        callback = workflow.read_text(encoding="utf-8").split("      after: &fixture-after |\n", 1)[1]
        callback = callback.split("        PY\n", 1)[0].split("<<'PY'\n", 1)[1]
        self.callback = textwrap.dedent(callback)
        self.env = {
            **os.environ, "RUNNER_TEMP": str(self.root), "RUNNER_ENVIRONMENT": "github-hosted", "GITHUB_ACTIONS": "true",
            "GITHUB_REPOSITORY": "synthetic/app", "GITHUB_RUN_ID": "1", "GITHUB_RUN_ATTEMPT": "1",
            "GITHUB_JOB": "duo-tour", "GITHUB_SHA": "1" * 40,
        }

    def child(self, ignore_term=False):
        program = "import signal,time;"
        if ignore_term:
            program += "signal.signal(signal.SIGTERM,signal.SIG_IGN);"
        program += "print('ready',flush=True);time.sleep(60)"
        child = subprocess.Popen([sys.executable, "-c", program], stdout=subprocess.PIPE, text=True)
        self.assertEqual(child.stdout.readline().strip(), "ready")
        identity = subprocess.check_output(["ps", "-p", str(child.pid), "-o", "lstart=,command="], text=True).strip()
        record = {
            "pid": child.pid, "identity": identity, "started_at": time.time(), "deadline": time.time() + 60,
            "context": {key: self.env[key] for key in (
                "GITHUB_REPOSITORY", "GITHUB_RUN_ID", "GITHUB_RUN_ATTEMPT", "GITHUB_JOB", "GITHUB_SHA",
            )},
        }
        (self.root / "product-fixture.json").write_text(json.dumps(record))
        (self.root / "product-fixture.log").write_text("actual bounded synthetic child\n")
        reaper = threading.Thread(target=child.wait)
        reaper.start()
        def cleanup():
            if child.poll() is None:
                child.terminate()
                try:
                    child.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    child.kill()
                    child.wait(timeout=2)
            reaper.join(timeout=2)
            child.stdout.close()
            self.assertFalse(reaper.is_alive())
        self.addCleanup(cleanup)
        return child, record

    def run_callback(self):
        return subprocess.run([sys.executable, "-I", "-c", self.callback], env=self.env,
                              capture_output=True, text=True, timeout=15)

    def test_actual_child_is_retired_and_evidence_is_inside_upload(self):
        for ignores_term in (False, True):
            with self.subTest(ignores_term=ignores_term):
                child, record = self.child(ignores_term)
                done = self.run_callback()
                self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
                child.wait(timeout=2)
                exported = json.loads((self.root / "duo-out" / "product-fixture.json").read_text())
                self.assertEqual(exported["pid"], child.pid)
                self.assertEqual(exported["identity"], record["identity"])
                self.assertEqual(exported["status"], "stopped")
                self.assertLess(exported["completed_at"] - record["started_at"], 12)
                self.assertTrue((self.root / "duo-out" / "product-fixture.log").is_file())

    def test_replaced_pid_or_foreign_owner_is_not_controlled(self):
        child, record = self.child()
        for change in ("identity", "context", "empty-owner", "repository-only"):
            with self.subTest(change=change):
                bad = {**record}
                if change == "identity":
                    bad["identity"] = "another process"
                else:
                    bad["context"] = {"context": {**record["context"], "GITHUB_RUN_ID": "2"},
                                      "empty-owner": {}, "repository-only": {"GITHUB_REPOSITORY": "synthetic/app"}}[change]
                (self.root / "product-fixture.json").write_text(json.dumps(bad))
                done = self.run_callback()
                self.assertNotEqual(done.returncode, 0, done.stdout + done.stderr)
                self.assertIsNone(child.poll())
                self.assertEqual(json.loads((self.root / "duo-out" / "product-fixture.json").read_text())["status"], "failed")

    def test_already_exited_child_retains_actual_failure_and_raw_start_evidence(self):
        child, record = self.child()
        child.terminate()
        child.wait(timeout=2)
        done = self.run_callback()
        self.assertNotEqual(done.returncode, 0, done.stdout + done.stderr)
        output = self.root / "duo-out"
        self.assertEqual(json.loads((output / "product-fixture-start.json").read_text()), record)
        self.assertEqual(json.loads((output / "product-fixture.json").read_text())["status"], "exited")
        self.assertTrue((output / "product-fixture.log").is_file())


if __name__ == "__main__":
    unittest.main()
