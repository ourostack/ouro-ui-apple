#!/bin/bash
# tested-packages.sh against xcodebuild itself: a made-up package gets a new release between Feel's build and the upload's.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; work="$(mktemp -d)"; cd "$work"
git init -q kit
release() {
  mkdir -p kit/Sources/Kit
  printf '// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: "Kit", products: [.library(name: "Kit", targets: ["Kit"])], targets: [.target(name: "Kit")])\n' > kit/Package.swift
  echo "public let version = \"$1\"" > kit/Sources/Kit/Kit.swift
  git -C kit add -A; git -C kit -c user.name=t -c user.email=t@example.com commit -qm "$1"; git -C kit tag "$1"
}
app() { # app <folder> <from version>
  mkdir -p "$1/Tool"; printf 'import Kit\nprint(version)\n' > "$1/Tool/main.swift"
  cat > "$1/project.yml" <<Y
name: App
options: { deploymentTarget: { macOS: "15.0" } }
packages: { Kit: { url: "file://$work/kit", from: $2 } }
targets: { Tool: { type: tool, platform: macOS, sources: [Tool], dependencies: [{ package: Kit }] } }
schemes: { Tool: { build: { targets: { Tool: all } } } }
Y
  (cd "$1" && xcodegen generate -q)
}
build() { # build <folder> [flags]
  local at="$1"; shift
  (cd "$at" && xcodebuild build -project App.xcodeproj -scheme Tool -configuration Release -derivedDataPath dd CODE_SIGNING_ALLOWED=NO "$@" > build.log 2>&1)
}
made() { "$1/dd/Build/Products/Release/Tool"; }
fail() { echo "FAIL: $1"; tail -25 "${2:-/dev/null}"; exit 1; }
same() { sh "$here/tested-packages.sh" "$1" "$2/App.xcodeproj" "$work/tested"; }

release 1.0.0
app feel 1.0.0; build feel || fail "Feel's build" feel/build.log
[ "$(made feel)" = 1.0.0 ] || fail "Feel built $(made feel)"
same save feel
release 1.1.0

app loose 1.0.0; build loose || fail "the loose build" loose/build.log
[ "$(made loose)" = 1.1.0 ] || fail "without the list the upload should get 1.1.0, got $(made loose)"
if same check loose; then fail "check passed other versions"; fi
echo "ok: without the list the upload gets the newer release, and check stops it"

app upload 1.0.0; same use upload
build upload -onlyUsePackageVersionsFromResolvedFile || fail "the build with the list" upload/build.log
[ "$(made upload)" = 1.0.0 ] || fail "with the list the upload got $(made upload)"
same check upload
echo "ok: with the list the upload gets what Feel tested"

release 2.0.0
app moved 2.0.0; same use moved
if build moved -onlyUsePackageVersionsFromResolvedFile; then fail "a list that doesn't fit the project built $(made moved)"; fi
grep -iE "error|resolved" moved/build.log | head -5
echo "ok: a list that doesn't fit the project stops the build"

if sh "$here/tested-packages.sh" use moved/App.xcodeproj "$work/nothing"; then fail "a missing list was used"; fi
echo "ok: a missing list stops"
