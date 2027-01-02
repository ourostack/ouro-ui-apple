#!/bin/bash
# Installs XcodeGen from its GitHub release, pinned by version and SHA-256, so CI never asks Homebrew for it (#318).
# Homebrew's sandbox check failed CI jobs before they built anything, and its bottles differed by image: run
# 49285750690 got 2.49.0 on macos-26 and 2.48.0 on xcode-27.
#
#   scripts/install-xcodegen.sh [--prefix DIR]
#
# It installs DIR/bin/xcodegen and DIR/share/xcodegen/SettingPresets, the layout of the zip's own install.sh and of
# Homebrew's formula. xcodegen reads its build-setting presets from ../share/xcodegen beside its binary; without them it
# prints `No "base" settings found` and still writes a project, a different one. DIR defaults to
# .build/tools/xcodegen-<version> in this checkout, and a DIR that already holds this version is used without a
# download. Under GitHub Actions it adds DIR/bin to $GITHUB_PATH, so the job's later steps run this xcodegen; elsewhere,
# when DIR/bin is not on PATH, it prints the line that adds it.
#
# To move to a newer XcodeGen, set version and sha256 below. GitHub publishes each release asset's digest:
#   gh api repos/yonaskolb/XcodeGen/releases/tags/<version> --jq '.assets[] | select(.name == "xcodegen.zip") | .digest'
set -euo pipefail

version=2.49.0
sha256=ae5598b33a19ad1e23e775d6648f97375c3529c970905f489358a21055b65e53
url="https://github.com/yonaskolb/XcodeGen/releases/download/$version/xcodegen.zip"

root=$(cd "$(dirname "$0")/.." && pwd)
prefix="$root/.build/tools/xcodegen-$version"
while [ $# -gt 0 ]; do
  case "$1" in
    --prefix)
      [ $# -ge 2 ] || { echo "install-xcodegen: --prefix needs a directory" >&2; exit 2; }
      prefix="$2"; shift 2 ;;
    --prefix=*) prefix="${1#--prefix=}"; shift ;;
    -h|--help) sed -n '2,/^set -euo pipefail$/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
    *) echo "install-xcodegen: unknown argument '$1'; usage: scripts/install-xcodegen.sh [--prefix DIR]" >&2; exit 2 ;;
  esac
done

if [ "$(uname -s)" != Darwin ]; then
  echo "install-xcodegen: XcodeGen's release is a macOS binary, and this is $(uname -s)" >&2
  exit 2
fi

mkdir -p "$prefix"
prefix=$(cd "$prefix" && pwd)
bin="$prefix/bin/xcodegen"
presets="$prefix/share/xcodegen/SettingPresets"

# The version an install in DIR reports, or nothing when its binary or its presets are missing.
installed_version() {
  [ -x "$bin" ] && [ -f "$presets/base.yml" ] || return 0
  "$bin" --version 2>/dev/null | sed -n 's/^Version: //p' || true
}

if [ "$(installed_version)" = "$version" ]; then
  echo "install-xcodegen: XcodeGen $version is already in $prefix"
else
  # Staged inside DIR, so each move below is a rename on one disk.
  stage=$(mktemp -d "$prefix/.install.XXXXXX")
  trap 'rm -rf "$stage"' EXIT
  echo "install-xcodegen: downloading $url"
  # GitHub's download server sometimes answers 403 once, which curl retries only with --retry-all-errors.
  curl --fail --silent --show-error --location --retry 5 --retry-all-errors --connect-timeout 30 --max-time 300 \
    --output "$stage/xcodegen.zip" "$url"
  actual=$(shasum -a 256 "$stage/xcodegen.zip" | awk '{ print $1 }')
  if [ "$actual" != "$sha256" ]; then
    echo "install-xcodegen: xcodegen.zip's SHA-256 is $actual, not the pinned $sha256; nothing was installed" >&2
    exit 1
  fi
  unzip -q "$stage/xcodegen.zip" -d "$stage"
  if ! [ -x "$stage/xcodegen/bin/xcodegen" ] || ! [ -f "$stage/xcodegen/share/xcodegen/SettingPresets/base.yml" ]; then
    echo "install-xcodegen: xcodegen.zip has no xcodegen/bin/xcodegen or xcodegen/share/xcodegen/SettingPresets" >&2
    exit 1
  fi
  mkdir -p "$prefix/bin" "$prefix/share"
  # The presets go in before the binary, so a binary is never there without them.
  rm -rf "$prefix/share/xcodegen"
  mv "$stage/xcodegen/share/xcodegen" "$prefix/share/xcodegen"
  mv -f "$stage/xcodegen/bin/xcodegen" "$bin"
  got=$(installed_version)
  if [ "$got" != "$version" ]; then
    echo "install-xcodegen: the installed xcodegen reports version '${got:-none}', not $version" >&2
    exit 1
  fi
  echo "install-xcodegen: installed XcodeGen $version in $prefix"
fi

if [ -n "${GITHUB_PATH:-}" ]; then
  echo "$prefix/bin" >> "$GITHUB_PATH"
  echo "install-xcodegen: $prefix/bin is on PATH for this job's later steps"
else
  case ":$PATH:" in
    *":$prefix/bin:"*) ;;
    *) echo "install-xcodegen: to use it in this shell: export PATH=\"$prefix/bin:\$PATH\"" ;;
  esac
fi
