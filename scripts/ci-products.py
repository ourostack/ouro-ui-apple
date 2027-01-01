#!/usr/bin/env python3
"""Identity for an app's compiled simulator tests, shared within one workflow run.

    python3 -I scripts/ci-products.py record <stamp>
    xcodebuild build-for-testing ...
    sh scripts/tested-packages.sh save <project-or-workspace> <Products>/ci-packages
    python3 -I scripts/ci-products.py seal <stamp> <Products>
    tar -cf products.tar -C <Build> Products
    python3 -I scripts/ci-products.py check <products.tar>

Run from the app's checkout with PROJECT or WORKSPACE, SCHEME, CONFIGURATION
(default Debug) and BUILD_ARGUMENTS (one per line) matching the build. Record
after preparation and before compilation; seal checks that neither changed.
Keep the stamp and build outside the checkout, separate from prepared source.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import platform
import plistlib
import subprocess
import sys
import tarfile
import unicodedata

MANIFEST = "ci-products.json"
PACKAGES = "ci-packages/Package.resolved"


def command(*arguments, trim=True):
    done = subprocess.run(arguments, capture_output=True, text=True, encoding="utf-8")
    if done.returncode:
        raise ValueError(f"{arguments[0]} failed: {done.stderr.strip()}")
    return done.stdout.strip() if trim else done.stdout


def digest(data):
    return hashlib.sha256(data).hexdigest()


def prepared_source():
    names = set()
    for options in [[], ["--ignored"]]:
        names.update(command("git", "ls-files", "--others", "--exclude-standard", "-z", *options, trim=False).split("\0"))
    files = {}
    for name in sorted(names - {""}):
        path = Path(name)
        # Compilation writes resolution and user state; its actual pins are sealed separately.
        resolution = path.name == "Package.resolved" and (
            path.parent == Path(".") or path.parts[-3:-1] == ("xcshareddata", "swiftpm")
        )
        if (resolution or path.name in {".DS_Store", "IDEWorkspaceChecks.plist"}
                or ("xcuserdata" in path.parts and path.suffix != ".xcscheme")):
            continue
        if path.is_symlink() and not path.resolve(strict=True).is_relative_to(Path.cwd()):
            raise ValueError("Prepared source contains a link outside the checkout.")
        if path.is_file():
            files[path.as_posix()] = digest(path.read_bytes())
    return files


def identity():
    dirty = subprocess.run(
        ["git", "diff", "--quiet", "HEAD", "--"], capture_output=True, text=True
    )
    if dirty.returncode == 1:
        raise ValueError("Preparation changed tracked source; build and reuse a clean revision.")
    if dirty.returncode:
        raise ValueError(f"Cannot check the compiled source: {dirty.stderr.strip()}")
    project, workspace = os.environ.get("PROJECT", ""), os.environ.get("WORKSPACE", "")
    if bool(project) == bool(workspace):
        raise ValueError("Give PROJECT or WORKSPACE, exactly one.")
    container = PurePosixPath(project or workspace)
    if container.is_absolute() or ".." in container.parts:
        raise ValueError("The project or workspace must be relative to the app's checkout.")
    setting = Path(container, "project.pbxproj" if project else "contents.xcworkspacedata")
    scheme = os.environ.get("SCHEME", "")
    if not scheme:
        raise ValueError("Give SCHEME for the compiled tests.")
    return {
        "revision": command("git", "rev-parse", "HEAD"),
        "container_kind": "project" if project else "workspace",
        "container": str(container),
        "container_sha256": digest(setting.read_bytes()),
        "scheme": scheme,
        "configuration": os.environ.get("CONFIGURATION", "Debug"),
        "build_arguments": [line for line in os.environ.get("BUILD_ARGUMENTS", "").splitlines() if line],
        "prepared_source": prepared_source(),
        "xcode": command("xcodebuild", "-version"),
        "sdk": command("xcrun", "--sdk", "iphonesimulator", "--show-sdk-version"),
        "sdk_build": command("xcrun", "--sdk", "iphonesimulator", "--show-sdk-build-version"),
        "architecture": platform.machine(),
    }


def inventory(products):
    files = {}
    for path in sorted(products.rglob("*")):
        relative = path.relative_to(products).as_posix()
        if relative == MANIFEST:
            continue
        if path.is_symlink():
            path.resolve(strict=True).relative_to(products.resolve())
            files[relative] = {"link": os.readlink(path)}
        elif path.is_file():
            files[relative] = {"sha256": digest(path.read_bytes())}
    return files


def check_products(products, recorded):
    packages = products / PACKAGES
    if not packages.is_file():
        raise ValueError("Products lack tested-package evidence; run tested-packages.sh save after compilation.")
    pins = json.loads(packages.read_text(encoding="utf-8"))
    if not isinstance(pins, dict) or not isinstance(pins.get("pins"), list):
        raise ValueError("The compiled products' tested-package evidence is invalid.")
    runs = list(products.glob("*.xctestrun"))
    if len(runs) != 1 or not runs[0].name.startswith(recorded["scheme"] + "_iphonesimulator"):
        raise ValueError("Products must contain the requested scheme's single simulator .xctestrun.")
    with runs[0].open("rb") as stream:
        run = plistlib.load(stream)

    def strings(value):
        if isinstance(value, dict):
            for item in value.values():
                yield from strings(item)
        elif isinstance(value, list):
            for item in value:
                yield from strings(item)
        elif isinstance(value, str):
            yield value

    prefix = "__TESTROOT__/" + recorded["configuration"] + "-iphonesimulator/"
    if not any(value.startswith(prefix) for value in strings(run)):
        raise ValueError("The test products do not use the recorded build configuration.")

    def applications(value):
        if isinstance(value, dict):
            # A UI test's host is Xcode's prebuilt runner, not the app compiled with this SDK.
            target = value.get("UITargetAppPath") or value.get("TestHostPath")
            if isinstance(target, str) and PurePosixPath(target).suffix == ".app":
                yield target
            for item in value.values():
                yield from applications(item)
        elif isinstance(value, list):
            for item in value:
                yield from applications(item)

    apps = set(applications(run))
    if not apps:
        raise ValueError("The simulator test configuration names no compiled app.")
    for target in sorted(apps):
        if not target.startswith(prefix):
            raise ValueError("The compiled app does not use the recorded build configuration.")
        path = products / target.removeprefix("__TESTROOT__/") / "Info.plist"
        path.resolve(strict=True).relative_to(products.resolve())
        with path.open("rb") as stream:
            info = plistlib.load(stream)
        if info.get("DTPlatformName") != "iphonesimulator":
            raise ValueError(f"{path.parent.name} is not a compiled iPhone simulator app.")
        if info.get("DTSDKBuild") != recorded["sdk_build"]:
            raise ValueError(f"{path.parent.name}: compiled SDK {info.get('DTSDKBuild')!r} differs from recorded SDK {recorded['sdk_build']!r}.")
        if info.get("DTXcodeBuild") != recorded["xcode"].splitlines()[-1].removeprefix("Build version "):
            raise ValueError("The compiled app's Xcode differs from the recorded Xcode.")
        binary = path.parent / info["CFBundleExecutable"]
        binary.resolve(strict=True).relative_to(products.resolve())
        if recorded["architecture"] not in command("xcrun", "lipo", "-archs", str(binary)).split():
            raise ValueError("The compiled app does not contain the recorded native architecture.")


def seal(stamp, products):
    recorded = json.loads(stamp.read_text(encoding="utf-8"))
    if recorded != identity():
        raise ValueError("Source, generated project or toolchain changed during compilation.")
    check_products(products, recorded)
    manifest = {"version": 1, "identity": recorded, "files": inventory(products)}
    (products / MANIFEST).write_text(json.dumps(manifest, sort_keys=True) + "\n", encoding="utf-8")
    print(f"Sealed {len(manifest['files'])} compiled files at {recorded['revision']}.")


def check(archive):
    with tarfile.open(archive) as bundle:
        members = bundle.getmembers()
        canonical = lambda path: unicodedata.normalize("NFC", path).casefold()
        links = {canonical(PurePosixPath(member.name).as_posix()): member.linkname for member in members if member.issym()}

        def resolved(parts):
            pending, stack, followed = list(parts), [], 0
            while pending:
                part = pending.pop(0)
                if part in {"", "."}:
                    continue
                if part == "..":
                    if len(stack) <= 1:
                        raise ValueError("The compiled archive contains a link outside Products.")
                    stack.pop()
                    continue
                stack.append(part)
                if stack[0] != "Products":
                    raise ValueError("The compiled archive contains a link outside Products.")
                target = links.get(canonical("/".join(stack)))
                if target is not None:
                    followed += 1
                    if followed > 40 or PurePosixPath(target).is_absolute():
                        raise ValueError("The compiled archive contains a cyclic or absolute link.")
                    stack.pop()
                    pending = target.split("/") + pending
            return "/".join(stack)

        files = {}
        manifest = None
        seen = set()
        for member in members:
            path = PurePosixPath(member.name)
            if path.is_absolute() or ".." in path.parts or path.parts[:1] != ("Products",):
                raise ValueError("The compiled archive contains a path outside Products.")
            if canonical(path.as_posix()) in seen:
                raise ValueError("The compiled archive contains a duplicate path.")
            seen.add(canonical(path.as_posix()))
            resolved(path.parts)
            if any(canonical("/".join(path.parts[:i])) in links for i in range(1, len(path.parts))):
                raise ValueError("The compiled archive contains an entry beneath a symbolic link.")
            if member.isdir():
                continue
            relative = path.relative_to("Products").as_posix()
            if member.issym() or member.islnk():
                if member.islnk():
                    resolved(PurePosixPath(member.linkname).parts)
                if member.issym():
                    files[relative] = {"link": member.linkname}
                    continue
            if member.isfile() or member.islnk():
                with bundle.extractfile(member) as stream:
                    data = stream.read()
                if relative == MANIFEST:
                    manifest = json.loads(data)
                else:
                    files[relative] = {"sha256": digest(data)}
            else:
                raise ValueError("The compiled archive contains a non-product entry.")
        if not isinstance(manifest, dict) or set(manifest) != {"version", "identity", "files"}:
            raise ValueError("The compiled archive lacks its sealed identity; record and seal the build first.")
        if type(manifest["version"]) is not int or manifest["version"] != 1:
            raise ValueError("The compiled archive has an unsupported identity version.")
        current = identity()
        if manifest["identity"] != current:
            raise ValueError("Compiled tests belong to another source, project, configuration or toolchain; rebuild them.")
        if manifest["files"] != files:
            raise ValueError("Compiled products are incomplete or changed after sealing; rebuild the artifact.")
        if PACKAGES not in files or "sha256" not in files[PACKAGES]:
            raise ValueError("Compiled products lack their tested-package evidence.")
        runs = [name for name in files if name.endswith(".xctestrun") and "/" not in name]
        if len(runs) != 1 or not runs[0].startswith(current["scheme"] + "_iphonesimulator"):
            raise ValueError("The archive lacks the requested scheme's single simulator .xctestrun.")
        print(f"Verified {len(files)} compiled files at {current['revision']}, {current['xcode'].splitlines()[0]}.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="operation", required=True)
    record = commands.add_parser("record")
    record.add_argument("stamp", type=Path)
    sealing = commands.add_parser("seal")
    sealing.add_argument("stamp", type=Path)
    sealing.add_argument("products", type=Path)
    checking = commands.add_parser("check")
    checking.add_argument("archive", type=Path)
    args = parser.parse_args()
    if args.operation == "record":
        recorded = identity()
        args.stamp.write_text(json.dumps(recorded, sort_keys=True) + "\n", encoding="utf-8")
        print(f"Recorded clean source {recorded['revision']} before compilation.")
    elif args.operation == "seal":
        seal(args.stamp, args.products)
    else:
        check(args.archive)


if __name__ == "__main__":
    try:
        main()
    except ValueError as error:
        print(f"::error::Compiled tests cannot be reused: {error}", file=sys.stderr)
        sys.exit(1)
