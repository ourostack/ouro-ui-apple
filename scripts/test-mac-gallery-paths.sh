#!/bin/sh
set -eu

script="$(cd "$(dirname "$0")" && pwd)/mac-gallery-paths.sh"
workflow="$(dirname "$script")/../.github/workflows/gallery-mac-presses.yml"
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
cd "$dir"
git init -q
git config user.name test
git config user.email test@example.invalid
mkdir -p Examples/OuroHXGallery/Sources Sources/OuroFeelCore docs
echo before > Examples/OuroHXGallery/Sources/FoldPages.swift
echo before > Sources/OuroFeelCore/check.swift
echo before > docs/guide.md
git add .
git commit -qm base
base="$(git rev-parse HEAD)"

echo after > docs/guide.md
git commit -qam unrelated
test "$(sh "$script" "$base" HEAD)" = changed=false

echo after > Sources/OuroFeelCore/check.swift
git commit -qam dependency
test "$(sh "$script" "$base" HEAD)" = changed=true

git rm -q Examples/OuroHXGallery/Sources/FoldPages.swift
git commit -qm deletion
test "$(sh "$script" HEAD^ HEAD)" = changed=true

if sh "$script" invalid HEAD >/dev/null 2>&1; then exit 1; fi
if sh "$script" "" HEAD >/dev/null 2>&1; then exit 1; fi
if sh "$script" "$base" "" >/dev/null 2>&1; then exit 1; fi

gate="$(sed -n '/^  gate:$/,$p' "$workflow" | sed -n '/^      - run: |$/,$p' | tail -n +2 | sed 's/^          //')"
test -n "$gate"
check_gate() {
    PATHS_RESULT="$1" CHANGED="$2" PRESSES_RESULT="$3" sh -ec "$gate"
}
check_gate success true success
check_gate success false skipped
for result in cancelled failure skipped ''; do
    if check_gate success true "$result"; then exit 1; fi
done
if check_gate failure false skipped; then exit 1; fi
if check_gate success '' skipped; then exit 1; fi
echo "Mac gallery path checks passed"
