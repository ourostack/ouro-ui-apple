#!/bin/sh
# CI only: did a UI test run fail because of the machine rather than the app?
#
#   sh scripts/ci-ui-infra.sh <xcodebuild log> [result bundle]
#
# Prints the cause and exits 0 when the run earns another go, on a fresh runner; exits 1 otherwise. A test failure that
# isn't the machine's, such as a failed assertion, always exits 1, whatever the machine did beside it (#393). Machine
# failures:
# - `runner`: the test runner or its simulator went away (#42, #84) or never started (#289, #420), or scripts/ci-quiet-watch.sh
#   stopped xcodebuild, because its log went quiet (#164) or it ran too long (#199, #299), or the whole Mac stopped for
#   a while, so a wait overran (`OuroDuoHinge`, scripts/ci-quiet-watch.sh, #425);
# - `unanswered`: XCUITest asked the simulator for something and got no answer: a screenshot (#43), a launch (#267), a
#   process for the app it launched, an end to one, a turn, a key press (#385).
# `beside` is no cause by itself, only beside one of those: XCUITest tripping over a request the machine left hanging in
# an earlier test, and a read of the screen that timed out. The app answers those reads on its main thread, so an app
# that hangs now and then says the same, and a rerun would hide it (#393).
set -u
log="$1"; bundle="${2:-}"
runner='Lost connection to testmanagerd|never finished bootstrapping|Test runner exited before starting test execution|Simulator device failed to launch [^ ]+\.xctrunner|-Runner \([0-9]+\) encountered an error \(The test runner crashed while preparing to run tests|Failed to establish communication with the test runner|Unable to find a device matching the provided destination specifier|Failed to get list of active applications|Timed out (waiting for AX loaded notification|while loading Accessibility)|xcodebuild (wrote nothing for|was still running after) [0-9]+ s|ci-quiet-watch: the Mac stalled: a [0-9]+ s wait took [0-9]+ s|: error: -\[[^]]+\] : failed(: caught error: "| - )The Mac stalled: a [0-9]+ s wait took [0-9]+ s'
unanswered=': error: -\[[^]]+\] : Failed to (.*: Timed out (while [A-Za-z ]+|waiting for confirmation of orientation change|attempting to launch app)|terminate [^ ]+: Failed to terminate|get background assertion for target app|get launch progress for)|: error: -\[[^]]+\] : Application [^ ]+ does not have a process ID'
beside=': error: -\[[^]]+\] : (Invalid usage accessing unfinished future result from nested run loop|Failed to [^:]*: Timed out while evaluating UI query)'
grep ': error: -\[' "$log" | grep -qvE "$runner|$unanswered|$beside" && exit 1
cause="$({ cat "$log"; test -n "$bundle" && xcrun xcresulttool get test-results summary --path "$bundle" 2>/dev/null; } |
  grep -vE "$beside" | grep -m1 -oE "$runner|$unanswered" | head -1)"
[ -n "$cause" ] || exit 1
echo "${cause#: error: }"
