#!/bin/bash
# The starter as somebody making a new app meets it: an app from scripts/new-app.sh, built against this checkout, then its tests, with
# Tests/StarterApp's beside them. It joins no board to the service: a debug build uses the one for made-up ideas.
#
#   scripts/starter-app.sh build <work dir>
#   scripts/starter-app.sh test <work dir> <simulator>
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$2"
work=$(cd "$2" && pwd)
run() {
  local log="$work/$1.log"; shift
  if ! "$@" > "$log" 2>&1; then
    grep -E "error:|XCTAssert|failed" "$log" | sort -u | head -40
    tail -30 "$log"
    exit 1
  fi
  grep -E "Test Case.*(passed|failed|skipped)|\*\* TEST" "$log" || true
}
project=(-project "$work/tide-times/TideTimes.xcodeproj" -scheme TideTimes -derivedDataPath "$work/build" CODE_SIGNING_ALLOWED=NO)

case $1 in
  build)
    "$root/scripts/new-app.sh" "Tide Times" --no-board --into "$work/tide-times" --ouro-ui "$root"
    if grep -rniE "starter.?app|OURO_UI_VERSION" "$work/tide-times"; then echo "starter-app: a name from the template is left" >&2; exit 1; fi
    cp "$root/Tests/StarterApp/BoardUITests.swift" "$work/tide-times/UITests/"
    (cd "$work/tide-times" && xcodegen generate)
    # Names that YAML or Swift would take for something else.
    for name in Yes Page Ideas Button "Home Screen"; do
      "$root/scripts/new-app.sh" "$name" --no-board --into "$work/names/$name" --ouro-ui "$root"
      (cd "$work/names/$name" && xcodegen generate --quiet)
    done
    run name xcodebuild build -project "$work/names/Button/Button.xcodeproj" -scheme Button -derivedDataPath "$work/build" \
      CODE_SIGNING_ALLOWED=NO -destination "generic/platform=iOS Simulator" ARCHS=arm64
    # The build people get: only it has the app's own board.
    run release xcodebuild build "${project[@]}" -configuration Release -destination "generic/platform=iOS Simulator" ARCHS=arm64
    run build xcodebuild build-for-testing "${project[@]}" -destination "generic/platform=iOS Simulator" ARCHS=arm64
    ;;
  test)
    run test xcodebuild test-without-building "${project[@]}" -destination "id=$3" -resultBundlePath "$work/tests.xcresult"
    ;;
  *) sed -n '5,6p' "$0" >&2; exit 2 ;;
esac
