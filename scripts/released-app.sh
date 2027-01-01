#!/bin/bash
# OuroApp as an app gets it: the example app and the host's tests, copied out of this repository, with the package from its
# release. Usage: scripts/released-app.sh <version> <new folder>
set -euo pipefail
version=$1 new=$2
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$new/Examples" "$new/Tests"
cp -R "$root/Examples/OuroAppExample" "$new/Examples/"
cp -R "$root/Tests/OuroAppTests" "$new/Tests/"
python3 -I - "$new/Examples/OuroAppExample/project.yml" "$version" <<'PY'
import sys
path, version = sys.argv[1:]
text = open(path, encoding="utf-8").read()
here = "  OuroUIApple:\n    path: ../..\n"
if text.count(here) != 1:
    sys.exit("project.yml no longer names the package by its path")
open(path, "w", encoding="utf-8").write(text.replace(here, f"  OuroUIApple:\n    url: https://github.com/ourostack/ouro-ui-apple.git\n    exactVersion: {version}\n"))
PY
# The same tests on a Mac, which alone runs every core case and the ones with a second process.
mkdir -p "$new/Mac/Tests"
cp -R "$root/Tests/OuroAppTests" "$new/Mac/Tests/"
cat > "$new/Mac/Package.swift" <<SWIFT
// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "NewApp",
    platforms: [.macOS(.v15)],
    dependencies: [.package(url: "https://github.com/ourostack/ouro-ui-apple.git", exact: "$version")],
    targets: [
        .testTarget(
            name: "OuroAppTests",
            dependencies: [.product(name: "OuroApp", package: "ouro-ui-apple"), .product(name: "OuroA2UI", package: "ouro-ui-apple")],
            resources: [.copy("Resources/app-host.cases.json")],
            swiftSettings: [.enableUpcomingFeature("ExistentialAny")]
        ),
    ]
)
SWIFT
cd "$new/Examples/OuroAppExample"
xcodegen generate
