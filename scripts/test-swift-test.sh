#!/bin/bash
# Checks scripts/swift-test.sh against a fake `swift`, offline: bash scripts/test-swift-test.sh
set -u
here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"
cat > "$work/bin/swift" <<'SWIFT'
#!/bin/sh
echo "$*" > "$FAKE_ARGS"
printf '%b\n' "$FAKE_LOG"
exit "$FAKE_STATUS"
SWIFT
chmod +x "$work/bin/swift"
failures=0
# check <what> <swift's exit code> <its output> <wanted exit code>
check() {
  PATH="$work/bin:$PATH" FAKE_ARGS="$work/args" FAKE_STATUS="$2" FAKE_LOG="$3" bash "$here/swift-test.sh" --skip "Two Words" > "$work/log" 2>&1
  got=$?
  if [ "$got" -eq "$4" ] && [ "$(cat "$work/args")" = "test --skip Two Words" ]; then echo "ok: $1"
  else echo "FAIL: $1 (wanted exit $4, got $got)"; cat "$work/log"; failures=$((failures + 1)); fi
}
start='◇ Test run started.'
one='✔ Test run with 1 test in 1 suite passed after 3.782 seconds.'
many='✔ Test run with 539 tests in 80 suites passed after 0.700 seconds.'
bad='✘ Test run with 9 tests in 1 suite failed after 0.013 seconds with 1 issue.'
check "a finished run passes" 0 "$start\n$one" 0
check "two processes that both finish pass" 0 "$start\n$one\n$start\n$many" 0
check "a process that ended early fails" 0 "$start\n◇ Test aClick() started.\n✔ Test aClick() passed after 1.0 seconds." 1
check "one of two processes that ended early fails" 0 "$start\n◇ Test aClick() started.\n$start\n$many" 1
check "a run with no test fails" 0 "Build complete!" 1
check "a failing run keeps swift's exit code" 7 "$start\n$bad" 7
[ "$failures" -eq 0 ] || { echo "$failures failed"; exit 1; }
