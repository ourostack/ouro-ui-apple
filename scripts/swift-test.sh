#!/bin/bash
# Runs `swift test` with the arguments given, and fails when a test process ended before its tests did:
#   bash scripts/swift-test.sh --skip ComponentSnapshotTests
# AppKit can stop the run loop the tests run in. The process then exits 0 with tests unfinished, and `swift test` passes (#865).
# Xcode 27 starts one process per test target, so every start needs its own end.
set -uo pipefail
log="$(mktemp)"
trap 'rm -f "$log"' EXIT
swift test "$@" 2>&1 | tee "$log"
status=${PIPESTATUS[0]}
[ "$status" -eq 0 ] || exit "$status"
started=$(grep -cE 'Test run started\.' "$log")
finished=$(grep -cE 'Test run with [0-9]+ tests? .*(passed|failed) after' "$log")
if [ "$started" -eq 0 ]; then
  echo "::error::swift test passed without running a test."
  exit 1
fi
if [ "$started" -ne "$finished" ]; then
  echo "::error::swift test passed, but $finished of $started test runs finished: a test process ended with tests still to run. The last tests to start before the log stops are the first to check."
  exit 1
fi
