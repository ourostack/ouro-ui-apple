#!/bin/sh
# Checks scripts/ci-ui-infra.sh against sample logs, offline: sh scripts/test-ci-ui-infra.sh
set -u
here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
failures=0
# check <what> <expected: retry|fail> <log lines...>
check() {
  what="$1"; want="$2"; shift 2
  printf '%s\n' "$@" > "$work/log"
  cause="$(sh "$here/ci-ui-infra.sh" "$work/log")" && got=retry || got=fail
  if [ "$got" = "$want" ]; then echo "ok: $what${cause:+ ($cause)}"; else echo "FAIL: $what (wanted $want, got $got)"; failures=$((failures + 1)); fi
}
E="/Users/runner/work/x/UITests/FeelCatchesTests.swift:66: error: -[FeelCatchesTests testAPushFilmedInTheApp] : failed - FAIL snap"
check "testmanagerd lost" retry "Lost connection to testmanagerd" "** TEST FAILED **"
check "accessibility lost mid-run (#84)" retry \
  "<unknown>:0: error: -[OuroFeelFixtureUITests.FeelCatchesTests testFlicker] : Failed to get list of active applications: Error Domain=XCTDaemonErrorDomain Code=13" \
  "Test Case '-[OuroFeelFixtureUITests.FeelCatchesTests testFlicker]' failed (75.274 seconds)."
A="<unknown>:0: error: -[FeelCatchesTests testATurnLaysOutLikeAFreshLaunch] : Invalid usage accessing unfinished future result from nested run loop. (NSInternalInconsistencyException)"
L="<unknown>:0: error: -[FeelCatchesTests testAPushUnderATabBar] : Failed to get list of active applications: Accessibility error kAXErrorIPCTimeout from AXUIElementCopyMultipleAttributeValues for 1102"
check "accessibility timed out and XCUITest tripped over it in the next test (run 51289122114)" retry "$L" "$A"
check "the same next to a real assertion" fail "$L" "$A" "$E"
check "XCUITest tripping with no machine failure before it" fail "$A"
S='/x/OuroPhone.swift:60: error: -[FeelCatchesTests testAPushUnderATabBar] : failed: caught error: "This phone'"'"'s test had already failed, so it stopped before posting "dropped"."'
check "a phone that stopped after the machine failed it (poopalz#570)" retry "$L" "$S"
check "a phone that stopped after a real assertion" fail "$E" "$S"
check "a phone that stopped, with no first failure in the log" fail "$S"
check "accessibility never loaded, so the runner never started (#289)" retry \
  "Testing failed:" \
  "	OuroFeelFixtureUITests-Runner (5323) encountered an error (The test runner failed to initialize for UI testing. (Underlying Error: Timed out waiting for AX loaded notification))" \
  "** TEST EXECUTE FAILED **"
check "accessibility never loaded, in other words (poopalz run 51539325780)" retry \
  "Testing failed:" \
  "	PoopalzUITests-Runner (15038) encountered an error (The test runner failed to initialize for UI testing. (Underlying Error: Timed out while loading Accessibility.))" \
  "** TEST FAILED **"
check "only screenshot timeouts (#43)" retry \
  "<unknown>:0: error: -[G testA] : Failed to get screenshot: Timed out while requesting screenshot"
check "only an unanswered read of the screen" retry \
  "<unknown>:0: error: -[G testA] : Failed to get matching snapshots: Timed out while evaluating UI query."
R="/x/FeelUITests.swift:73: error: -[G testA] : failed - FAIL targets big enough: could not check: reading the screen failed:"
check "Ouro Feel couldn't read the screen (#549)" retry "$R Error Domain=X Code=1 \"Timed out while evaluating UI query.\"" "  - no buttons were on screen (not checked)"
check "Ouro Feel's read of an app that hung" fail "$R Unable to perform work on main run loop, process main thread busy for 30.0s"
check "Ouro Feel's lost read next to a fault it found" fail "$R Timed out while evaluating UI query." "$E"
check "a fault Ouro Feel found on a screen it then couldn't read" fail \
  "/x/FeelUITests.swift:73: error: -[G testA] : failed - FAIL targets big enough: 1 target is too small" "  - reading the screen failed: Timed out while evaluating UI query. (not checked)"
# Spoonjoy run 52201223455 (#676): a read of the app hung for 30 s and came back empty, then its picture failed.
S="    t =     0.00s Start Test at 2026-12-28 03:20:01.100"
H="    t =   469.92s     Find the Target Application 'app.spoonjoy'"
N="    t =   500.13s     Requesting snapshot of accessibility hierarchy for app with pid 27903"
P="/x/FeelWhole+UI.swift:61: error: -[G testA] : Element Target Application 'app.spoonjoy' cannot request screenshot data because it has an empty frame"
check "an empty frame straight after a read that hung (#676)" retry "$S" "$H" "$N" "$P"
# An open iPhone Duo's picture is its window's.
W="/x/FeelWhole+UI.swift:118: error: -[G testA] : Element Window (First Match) cannot request screenshot data because it has an empty frame"
check "a window with an empty frame straight after its read hung" retry "$S" "    t =   469.92s     Find the Window (First Match)" "$N" "$W"
check "a window with an empty frame and no read held up" fail "$S" "    t =   499.90s     Find the Window (First Match)" "$N" "$W"
check "the same, in Ouro Feel's words" retry "$R a read of the app hung for 30 s and came back empty"
check "the same, then again in that test with no read held up" fail "$S" "$H" "$N" "$P" "    t =   900.00s     Find the Target Application 'app.spoonjoy'" "    t =   900.10s     Checking" "$P"
check "the same next to a real assertion" fail "$S" "$H" "$N" "$P" "$E"
check "an empty frame with no read held up" fail "$S" "    t =   499.90s     Find the Target Application 'app.spoonjoy'" "$N" "$P"
check "the same, in Ouro Feel's words" fail "$S" "$H" "$N" "$R the app came back with an empty frame, twice"
check "an empty frame long after the read that hung" fail "$S" "$H" "$N" "    t =   540.00s Swipe up" "    t =   541.00s Checking" "$P"
check "an empty frame after a long step that was no read" fail "$S" "    t =   469.92s     Synthesize event" "$N" "$P"
check "an empty frame in the test after the one whose read hung" fail "$S" "$H" "$N" "$S" "    t =     1.00s Launch app.spoonjoy" "$P"
check "a read of an app that hung (#393)" fail \
  "<unknown>:0: error: -[G testA] : Failed to get matching snapshots: Unable to perform work on main run loop, process main thread busy for 30.0s"
check "an unanswered read of the screen next to a real assertion" fail \
  "<unknown>:0: error: -[G testA] : Failed to get matching snapshots: Timed out while evaluating UI query." "$E"
check "a screenshot timeout next to a real assertion" fail \
  "<unknown>:0: error: -[G testA] : Failed to get screenshot: Timed out while requesting screenshot" "$E"
check "an app launch the simulator timed out, and an app it never handed back" retry \
  "<unknown>:0: error: -[FeelCatchesTests testAPushUnderATabBar] : Failed to launch <XCUIApplicationImpl: 0x1 bot.ouro.feel.fixture> via Xcode: Timed out while launching application via Xcode." \
  "<unknown>:0: error: -[FeelCatchesTests testLateOrLingeringChrome] : Failed to get background assertion for target app with pid 0: No failure details provided"
check "an app launch the simulator never reported on (#267)" retry \
  "<unknown>:0: error: -[OuroHXGalleryUITests.ComponentClaimTests testAnEmptyStatesSymbolSitsAboveItsTitle] : Failed to get launch progress for <XCUIApplicationImpl: 0x106bcfa40 bot.ouro.hx.gallery at /Users/runner/work/x/OuroHXGallery.app>: Timed out while requesting launch progress."
check "a launch it never reported on next to a real assertion" fail \
  "<unknown>:0: error: -[G testA] : Failed to get launch progress for <XCUIApplicationImpl: 0x1 bot.ouro.hx.gallery>" "$E"
S="FeelUITests.swift:18: error: -[G testA] : Failed to get launch progress for <XCUIApplicationImpl: 0x1 com.poopalz.app at /x/Poopalz.app>: Simulator device failed to launch com.poopalz.app. The system shell (SpringBoard:6742) probably crashed. (Underlying Error: The request to terminate \"com.poopalz.app\" failed. The system shell (SpringBoard:6742) probably crashed.)"
D="<unknown>:0: error: -[G testA] : com.poopalz.app crashed"
B="<unknown>:0: error: -[G testA] : com.apple.springboard crashed"
check "a home screen that crashed as the app launched (poopalz run 51996187610)" retry "$S" "$D" "$B"
check "the same next to a real assertion" fail "$S" "$D" "$B" "$E"
check "an app that crashed by itself" fail "$D"
check "an app that crashed before the home screen did" fail "$D" "$S" "$B"
check "an app that crashed in another test" fail "$S" "$D" "$B" "<unknown>:0: error: -[G testB] : com.poopalz.app crashed"
check "a launch timeout next to a real assertion" fail \
  "<unknown>:0: error: -[G testA] : Failed to launch <X> via Xcode: Timed out while launching application via Xcode." "$E"
P="<unknown>:0: error: -[G testA] : Application 'bot.ouro.gatefold' does not have a process ID"
check "a launch that never gave the app a process (anyhoo run 51401678408)" retry "$P"
check "a launch with no process next to a real assertion" fail "$P" "$E"
check "xcodebuild hung and the watch stopped it (#164)" retry \
  "<unknown>:0: error: -[G testA] : Failed to launch <X> via Xcode: Timed out while launching application via Xcode." \
  "Details:  DTServiceHub - Error resuming pid 6807 'Error Domain=DTXMessage Code=1 \"Failed to send signal 19 to process 6807: 3\"'" \
  "ci-quiet-watch: xcodebuild wrote nothing for 600 s; stopped it (#164)"
check "only a key press the simulator never took (#385)" retry \
  "<unknown>:0: error: -[G testA] : Failed to synthesize event: Timed out while synthesizing event."
check "a query it never answered (run 51270230617)" retry \
  "<unknown>:0: error: -[G testA] : Failed to resolve query: Timed out while evaluating UI query."
check "a test runner the simulator didn't know (run 51693362658, #420)" retry \
  "2026-12-25 02:25:43.153 xcodebuild[7884:29195] [MT] IDELaunchReport: x:Launching XrayProbeUITests Finished with error: Simulator device failed to launch bot.ouro.ax.xray-probe-uitests.xctrunner."
check "a test runner that crashed before any test (run 51327979674, #420)" retry "Testing failed:" \
  "	XrayProbeUITests-Runner (7729) encountered an error (The test runner crashed while preparing to run tests: XrayProbeUITests-Runner at -[XCTWaiter(StallHandling) handleStalledWait:])"
check "an app that crashed under its own unit tests" fail "Testing failed:" \
  "	OuroHXGallery (7729) encountered an error (The test runner crashed while preparing to run tests: OuroHXGallery at main)"
check "an app the simulator didn't know" fail \
  "2026-12-25 02:25:43.153 xcodebuild[7884:29195] [MT] IDELaunchReport: x:Launching G Finished with error: Simulator device failed to launch bot.ouro.hx.gallery."
check "a turn it never confirmed and a launch it never made" retry \
  "<unknown>:0: error: -[G testA] : Failed to set device orientation: Timed out waiting for confirmation of orientation change." \
  "<unknown>:0: error: -[G testB] : Failed to launch bot.ouro.feel.fixture: Timed out attempting to launch app."
check "an app it could not end" retry \
  "<unknown>:0: error: -[G testA] : Failed to terminate bot.ouro.feel.fixture:5711: Failed to terminate bot.ouro.feel.fixture:0"
check "a control the app doesn't have" fail \
  "<unknown>:0: error: -[G testA] : Failed to tap \"Like\" Button: No matches found for Elements matching predicate"
check "a run stopped for its length (#199)" retry "ci-quiet-watch: xcodebuild was still running after 2700 s; stopped it (#164, #199)"
for machine in "Lost connection to testmanagerd" "ci-quiet-watch: xcodebuild wrote nothing for 600 s; stopped it" \
  "ci-quiet-watch: xcodebuild was still running after 2700 s; stopped it"; do
  check "a real assertion before: $machine (#393)" fail "$E" "$machine"
  check "a real assertion after: $machine (#393)" fail "$machine" "$E"
done
check "an assertion whose own words name a timeout" fail \
  "/x/T.swift:1: error: -[G testA] : failed - Failed to load: Timed out while waiting for the page"
check "two causes on one line" retry "Failed to get list of active applications: Lost connection to testmanagerd"
if [ "$(sh "$here/ci-ui-infra.sh" "$work/log" | wc -l)" -eq 1 ]; then echo "ok: one line of cause"; else echo "FAIL: more than one line of cause cuts the requeue mark off its warning"; failures=$((failures + 1)); fi
M="/x/FoldPostureTests.swift:163: error: -[FoldPostureTests testFold] : failed - The Mac stalled: a 90 s wait took 1263 s. The posture driver did not answer \"Open\" within 90 seconds."
C="/x/FoldPostureTests.swift:33: error: -[FoldPostureTests testFold] : failed: caught error: \"The Mac stalled: a 90 s wait took 1263 s. The posture driver did not answer \"Open\" within 90 seconds.\""
check "a Mac that stopped for 21 minutes, and the error that ends its test (#425)" retry "$M" "$C"
check "the same next to a real assertion" fail "$M" "$E"
K="/x/FoldPostureTests.swift:264: error: -[FoldPostureTests testFold] : failed - iOS kept the keys from the app after a fold, 3 times (#460)"
L="/x/FoldPostureTests.swift:310: error: -[FoldPostureTests testFold] : XCTAssertEqual failed: (\"Fold \") is not equal to (\"Fold night\") - what was typed should survive the fold"
check "iOS kept the keys after a fold in every go (#460)" retry "$K"
check "iOS kept the keys, and what was typed was lost too" fail "$K" "$L"
check "a posture driver that didn't answer in time" fail \
  "/x/FoldPostureTests.swift:163: error: -[FoldPostureTests testFold] : failed - The posture driver did not answer \"Open\" within 90 seconds."
check "a real assertion" fail "$E" "** TEST FAILED **"
check "a run that passed" fail "** TEST SUCCEEDED **"
# A tap the simulator lost (#532): real lines from phones' logs, behind a pretend xcrun and log.
mkdir -p "$work/phone" "$work/taps.xcresult"
cat > "$work/phone/xcrun" <<'XCRUN'
#!/bin/sh
case "$*" in
  *summary*) cat "$PHONE/summary.json" ;;
  *"spawn PHONE-1 log show --start @1798301819 "*) cat "$PHONE/own" ;;
  *simctl*) exit 1 ;;
  *export*) for out; do :; done; [ -e "$PHONE/no-log" ] || mkdir -p "$out/system.logarchive" ;;
  *activities*) case "$*" in *testA*) cat "$PHONE/a.json" ;; *) cat "$PHONE/b.json" ;; esac ;;
esac
XCRUN
printf '#!/bin/sh\ncat "$PHONE/touches"\n' > "$work/phone/log"; chmod +x "$work"/phone/*
T="2026-12-26 16:17:"; B="Df backboardd[1887:2aa8c] [com.apple.BackBoard:TouchEvents]"
# touches <second> <sender> <healthy|cancelled|empty>
touches() {
  echo "$T$1.796 $B digitizer attached (sender $2) service:<BKIOHIDService: 0x1145d8780>"
  echo "$T$1.797 $B init: <BKDirectTouchState: 0x114415340; touchScreen; builtin; senderID: 0x$2; contacts: contacts: []; destinations: []>"
  [ "$3" = empty ] || echo "$T$1.798 $B contact 2 presence: touching"
  if [ "$3" = healthy ]; then echo "$T$1.850 $B contact 2 presence: none"; fi
  if [ "$3" = cancelled ]; then
    echo "$T$1.966 $B cancel -- digitizer did disappear:<BKDirectTouchState: 0x114414700; senderID: 0x$2; contacts: contacts: [pathIndex: 2; touchIdentifier: 140; touching; locked]>"
  fi
  echo "$T$1.968 $B cancel -- digitizer did disappear:<BKDirectTouchState: 0x114415340; senderID: 0x$2; contacts: contacts: []; destinations: []>"
}
# went <file> <second> <step>: a test that ran for ten seconds from there and made that one step in its third.
went() {
  start=$((1798301820 + $2))
  printf '{"testRuns":[{"activities":[{"title":"Start Test","startTime":%s},{"title":"%s","startTime":%s,"childActivities":[{"title":"Synthesize event","startTime":%s.7}]},{"title":"Tear Down","startTime":%s}]}]}' \
    "$start" "$3" "$((start + 2))" "$((start + 2))" "$((start + 10))" > "$work/phone/$1.json"
}
# taps <what> <expected> <log lines...>: `check`, with a bundle.
taps() {
  what="$1"; want="$2"; shift 2; printf '%s\n' "$@" > "$work/log"
  cause="$(PHONE="$work/phone" PATH="$work/phone:$PATH" sh "$here/ci-ui-infra.sh" "$work/log" "$work/taps.xcresult")" && got=retry || got=fail
  if [ "$got" = "$want" ]; then echo "ok: $what${cause:+ ($cause)}"; else echo "FAIL: $what (wanted $want, got $got)"; failures=$((failures + 1)); fi
}
FA="/x/T.swift:427: error: -[U.G testA] : XCTAssertTrue failed"; FB="/x/T.swift:9: error: -[U.G testB] : XCTAssertTrue failed"
echo '{"testFailures":[{"testIdentifierString":"G/testA()"},{"testIdentifierString":"G/testB()"}]}' > "$work/phone/summary.json"
went a 0 'Tap \"Flush\" Button'; went b 20 'Tap \"Send\" Button'
{ touches 02 105F65E000097 cancelled; touches 22 105F65E000098 healthy; } > "$work/phone/touches"
taps "a tap cancelled with the finger down (poopalz runs 51906739089 and 51970032227)" retry "$FA"
taps "the same, in the results' own words" retry "UITests: error: -[G/testA()] : XCTAssertTrue failed"
taps "the same beside an unanswered read" retry "$FA" "<unknown>:0: error: -[U.G testC] : Failed to get matching snapshots: Timed out while evaluating UI query."
taps "a cancelled tap in an app that then crashed (run 52233678162)" fail "$FA" "<unknown>:0: error: -[U.G testA] : bot.ouro.housesitter crashed"
NOTIFIED="/x/T.swift:21: error: -[U.G testA] : failed - FAIL a tapped notification opens what it is about: 1 of 2 tapped notifications didn't open what they were about"
taps "a cancelled tap on a banner that opened the app" fail "$NOTIFIED" '  - with the app closed, a tapped notification opened the app, but "Dinner?" never showed'
taps "a cancelled tap on a banner that never opened the app" retry "$NOTIFIED" "  - with the app closed, a tapped notification didn't open the app"
PASSED='[ouro-feel] PASS a tapped notification opens what it is about: a tapped notification opened "Chat", with the app closed and in the background'
taps "a banner's tap that opened the app, then a failure in the same test" fail "Test Case '-[U.G testA]' started." "$PASSED" "$FA"
taps "a lost tap after another test's notification opened the app" retry "Test Case '-[U.G testC]' started." "$PASSED" \
  '  - with the app closed, a tapped notification opened the app, but "Dinner?" never showed' \
  "Test Case '-[U.G testC]' passed (9.1 seconds)." "Test Case '-[U.G testA]' started." "$FA"
taps "a healthy tap, then a failed assertion" fail "$FB"
taps "a lost tap in one test and a real failure in another (#393)" fail "$FA" "$FB"
{ touches 02 105F65E000097 empty; touches 22 105F65E000098 healthy; } > "$work/phone/touches"
taps "a tap whose finger never landed (poopalz run 51948388206)" retry "$FA"
{ touches 02 105F65E000097 empty; touches 04 105F65E000099 healthy; } > "$work/phone/touches"
taps "more touch screens than steps, so which one was the tap is unknown" fail "$FA"
{ touches 02 105F65E000097 empty; touches 22 105F65E000098 healthy; } > "$work/phone/touches"
went a 0 'Type into \"Name\" TextField'
taps "typing, which has no finger either" fail "$FA"
went a 0 'Tap \"Flush\" Button'
# The bundle keeps only the log's last three minutes, which on an iPhone Duo began after the last tap (poopalz runs 51966115880 and 51963283978).
echo '{"testFailures":[{"testIdentifierString":"G/testA()"}],"devicesAndConfigurations":[{"device":{"deviceId":"PHONE-1"}}]}' > "$work/phone/summary.json"
touches 02 105F65E000097 cancelled > "$work/phone/own"; : > "$work/phone/touches"
taps "a lost tap that only the phone's own log still has" retry "$FA"
touches 02 105F65E000097 healthy > "$work/phone/own"
taps "a healthy tap in the phone's own log" fail "$FA"
# An iPhone Duo's own screens, which came again when its hinge moved (run 52169042154).
hinge="$T"'01.268 '"$B digitizer attached (sender 10EF4F800000D) service:<BKIOHIDService: 0x10ef6a580; senderID: 0x10EF4F800000D; eventSource: builtin; name: CoreDevice touchscreen(158E5B29-4A2B-48CA-A9D8-BBE4A3E795DC); transport: CoreDevice>"
{ echo "$hinge"; touches 02 105F65E000097 empty; } > "$work/phone/own"
taps "a tap whose finger never landed, after the hinge moved" retry "$FA"
echo "$hinge" > "$work/phone/own"
taps "a hinge that moved, and no touch screen of the test's" fail "$FA"
rm "$work/phone/own"; touches 02 105F65E000097 cancelled > "$work/phone/touches"
taps "a phone that is off, and a lost tap in the bundle's log" retry "$FA"
touch "$work/phone/no-log"
taps "a phone log that isn't there" fail "$FA"
mv "$work/phone/no-log" "$work/phone/had-no-log"; printf '#!/bin/sh\nexit 1\n' > "$work/phone/log"
taps "a phone log that can't be read" fail "$FA"
# Nothing here may sample or photograph the machine the test runs on.
mkdir -p "$work/idle"; for tool in xcrun sample screencapture pgrep sudo; do printf '#!/bin/sh\nexit 1\n' > "$work/idle/$tool"; done
chmod +x "$work"/idle/*; PATH="$work/idle:$PATH"
# The watch itself: a command that goes quiet is stopped with 124 and the line above; one that finishes keeps its status.
OURO_QUIET_WATCH_NAP=1 sh "$here/ci-quiet-watch.sh" 2 "$work/quiet.log" sh -c 'echo started; exec sleep 30'; got=$?
if [ "$got" -eq 124 ] && grep -q "wrote nothing for 2 s" "$work/quiet.log" && sh "$here/ci-ui-infra.sh" "$work/quiet.log" >/dev/null; then
  echo "ok: a quiet command is stopped and earns its retry"
else echo "FAIL: a quiet command (status $got)"; failures=$((failures + 1)); fi
OURO_RUN_LIMIT=2 OURO_QUIET_WATCH_NAP=1 sh "$here/ci-quiet-watch.sh" 5 "$work/long.log" sh -c 'while :; do echo busy; sleep 1; done'; got=$?
if [ "$got" -eq 124 ] && sh "$here/ci-ui-infra.sh" "$work/long.log" >/dev/null; then
  echo "ok: a command that runs too long is stopped and earns its retry"
else echo "FAIL: a command that runs too long (status $got)"; failures=$((failures + 1)); fi
OURO_QUIET_WATCH_NAP=1 sh "$here/ci-quiet-watch.sh" 5 "$work/busy.log" sh -c 'echo one; sleep 2; echo two; exit 3'; got=$?
if [ "$got" -eq 3 ] && grep -q two "$work/busy.log" && ! grep -q "wrote nothing" "$work/busy.log"; then
  echo "ok: a command that finishes keeps its status and output"
else echo "FAIL: a command that finishes (status $got)"; failures=$((failures + 1)); fi

# While its log is quiet, the watch looks at the app under test twice: not at the test runner or iOS's own apps, and at
# nothing when two apps could be the one (#477).
mkdir -p "$work/stuck"; B="/U/CoreSimulator/Devices/D/data/Containers/Bundle/Application"
printf '#!/bin/sh\ncat "%s/processes"\n' "$work" > "$work/stuck/ps"
printf '#!/bin/sh\nshift; [ "$1" = spindump ] || exit 0\npid=$2; while [ "$1" != -o ]; do shift; done; echo "looked at $pid" > "$2"\n' > "$work/stuck/sudo"
chmod +x "$work/stuck/ps" "$work/stuck/sudo"
printf '%s\n' "   11 $B/A/My App.app/My App" "   12 $B/B/U-Runner.app/U-Runner" "   13 /R/CoreSimulator/Volumes/iOS/Applications/Maps.app/Maps" \
  "   14 $B/A/My App.app/PlugIns/W.appex/W" "   15 /Applications/Other.app/Contents/MacOS/Other" > "$work/processes"
PATH="$work/stuck:$PATH" OURO_QUIET_WATCH_LOOK=1 OURO_QUIET_WATCH_NAP=1 sh "$here/ci-quiet-watch.sh" 30 "$work/stuck.log" sleep 10
if [ "$(cat "$work"/stuck-look-*.txt)" = "looked at 11
looked at 11" ] && [ "$(wc -l < "$work/stuck-load.txt")" -ge 5 ]; then echo "ok: an app is looked at twice while the log is quiet"
else echo "FAIL: an app is looked at twice while the log is quiet"; ls "$work"; failures=$((failures + 1)); fi
echo "   16 $B/C/Pals.app/Pals" >> "$work/processes"
PATH="$work/stuck:$PATH" OURO_QUIET_WATCH_LOOK=1 OURO_QUIET_WATCH_NAP=1 sh "$here/ci-quiet-watch.sh" 30 "$work/pair.log" sleep 4
if ls "$work"/pair-look-* 2>/dev/null; then echo "FAIL: with two apps on the phone, neither is looked at"; failures=$((failures + 1))
else echo "ok: with two apps on the phone, neither is looked at"; fi
sed -i.old '$d' "$work/processes"

# The Duo's after-tests step aims to leave five minutes for its artifact, and lets a longer photo tour finish (#518).
awk '/^      - name: Leave time to upload the result$/ { found=1; next }
     found && /^        run: \|$/ { on=1; next }
     on && /^          / { print substr($0, 11); next }
     on { exit }' "$here/../.github/workflows/duo-tour.yml" > "$work/after-time.sh"
printf '#!/bin/sh\necho "$NOW"\n' > "$work/bin-date"
mkdir -p "$work/clock"; cp "$work/bin-date" "$work/clock/date"; chmod +x "$work/clock/date"
after_time() {
  NOW="$1" JOB_MINUTES=60 JOB_BEGAN=1000 GITHUB_OUTPUT="$work/after-output" PATH="$work/clock:$PATH" \
    bash "$work/after-time.sh" > "$work/after-said" 2>&1
}
: > "$work/after-output"
if [ -s "$work/after-time.sh" ] && after_time 2000 && grep -qx 'minutes=15' "$work/after-output"; then
  echo "ok: a long after-tests tour has at most 15 minutes"
else echo "FAIL: the after-tests cap"; failures=$((failures + 1)); fi
: > "$work/after-output"
if after_time 4000 && grep -qx 'minutes=5' "$work/after-output"; then
  echo "ok: after-tests leaves five minutes to upload"
else echo "FAIL: the after-tests upload reserve"; failures=$((failures + 1)); fi
: > "$work/after-output"
if ! after_time 4241 && [ ! -s "$work/after-output" ] && grep -q 'Not enough time' "$work/after-said"; then
  echo "ok: after-tests fails instead of using the upload reserve"
else echo "FAIL: the after-tests deadline"; failures=$((failures + 1)); fi
if ruby -e '
  require "yaml"
  steps = YAML.load_file(ARGV[0]).fetch("jobs").fetch("duo-tour").fetch("steps")
  budget = steps.find { |s| s["id"] == "after-time" }
  after = steps.find { |s| s["name"] == "After the tests" }
  upload = steps.find { |s| s["id"] == "upload-duo" }
  abort unless budget["if"].include?("always()") && after["if"].include?("steps.after-time.outcome == \047success\047") &&
    after["timeout-minutes"] == "${{ fromJSON(steps.after-time.outputs.minutes) }}" && upload["if"] == "always()"
' "$here/../.github/workflows/duo-tour.yml"; then
  echo "ok: the budget gates after-tests and the upload still runs"
else echo "FAIL: the after-tests workflow wiring"; failures=$((failures + 1)); fi

# A run that goes quiet leaves what was stuck beside its log, even when one process never answers (#518).
printf '#!/bin/sh\necho 21; echo 22\n' > "$work/stuck/pgrep"; printf '#!/bin/sh\necho picture > "$2"\n' > "$work/stuck/screencapture"
printf '#!/bin/sh\n[ "$1" = 22 ] && exec sleep 90\necho "sampled $1"\n' > "$work/stuck/sample"; chmod +x "$work"/stuck/*
began="$(date +%s)"
PATH="$work/stuck:$PATH" OURO_QUIET_WATCH_KEEP=5 OURO_QUIET_WATCH_NAP=1 sh "$here/ci-quiet-watch.sh" 2 "$work/halt.log" sleep 60; got=$?
if [ "$got" -eq 124 ] && grep -q "sampled 21" "$work/halt-stopped-21.txt" && grep -q "looked at 11" "$work"/halt-look-*.txt &&
  [ -s "$work/halt-stopped.png" ] && [ -s "$work/halt-stopped.txt" ] && [ $(($(date +%s) - began)) -lt 40 ]; then
  echo "ok: a stopped run keeps what was stuck"
else echo "FAIL: a stopped run keeps what was stuck (status $got)"; ls "$work"; failures=$((failures + 1)); fi

# phone <what> <expected: pass|fail|fresh> <first go: exit, log> <second go: exit, log>: the step feel-phones.yml runs its
# tests in, with a pretend xcodebuild that says each go's log in turn. `fresh` is a pass that asks for a fresh runner.
awk '/^        run: \|/ { on = 1; body = ""; next } on && /[^ ]/ && !/^          / { if (body ~ /set_aside 2/) printf "%s", body; on = 0 } on { body = body substr($0, 11) "\n" }' \
  "$here/../.github/workflows/feel-phones.yml" > "$work/step.sh"
mkdir -p "$work/bin" "$work/products" "$work/tooling"; ln -s "$here" "$work/tooling/scripts"; : > "$work/products/a.xctestrun"
printf '#!/bin/sh\nexit 0\n' > "$work/bin/xcrun"
printf '#!/bin/sh\nn=$(($(cat "%s/goes") + 1)); echo $n > "%s/goes"; cat "%s/go$n"; exit "$(cat "%s/exit$n")"\n' "$work" "$work" "$work" "$work" > "$work/bin/xcodebuild"
chmod +x "$work/bin/xcrun" "$work/bin/xcodebuild"
phone() {
  what="$1"; want="$2"; echo "$3" > "$work/exit1"; printf '%b' "$4" > "$work/go1"; echo "$5" > "$work/exit2"; printf '%b' "$6" > "$work/go2"
  echo 0 > "$work/goes"; : > "$work/env"; rm -rf "$work/feel"
  if (cd "$work" && PATH="$work/bin:$PATH" RUNNER_TEMP="$work" PRODUCTS="$work/products" ONLY_TESTING="" APP_NAME=App UDID=U OURO_SIM_DEVICE=Phone \
    PAGES_ONLY="${pages:-}" OURO_REQUEUED="${requeued:-0}" FEEL_SECONDS="${seconds:-2220}" OURO_QUIET_WATCH_NAP=1 GITHUB_ENV="$work/env" GITHUB_STEP_SUMMARY=/dev/null bash step.sh > "$work/said" 2>&1); then
    if grep -q OURO_BROKEN_RUNNER=1 "$work/env"; then got=fresh; else got=pass; fi
  else got=fail; fi
  if [ "$got" = "$want" ]; then echo "ok: $what"; else echo "FAIL: $what (wanted $want, got $got)"; cat "$work/said"; failures=$((failures + 1)); fi
}
six="[ouro-feel] clear: ok\n$(for t in 1 2 3 4 5 6; do printf "%s" "Test Case '-[U.Feel test$t]' passed (1 seconds).\n"; done)"
lost="${six}Lost connection to testmanagerd\nExecuted 7 tests, with 1 failure\n"
phone "six pass, the seventh loses the simulator, and the second go runs nothing (#393)" fresh 65 "$lost" 0 "Executed 0 tests, with 0 failures\n"
phone "the same, and the seventh passes on the second go" pass 65 "$lost" 0 "Executed 1 test, with 0 failures\n"
phone "the same, and the seventh finds jank on the second go" fail 65 "$lost" 65 "$E\nExecuted 1 test, with 1 failure\n"
# Poopalz run 52029858320 (#558): two of ten tests stalled for 448 and 346 s, and 343 s were left of the step.
stalled="${six}$(for t in "testA 448" "testB 346"; do set -- $t; printf "%s" "<unknown>:0: error: -[U.Feel $1] : Failed to get matching snapshots: Timed out while evaluating UI query.\nTest Case '-[U.Feel $1]' failed ($2.5 seconds).\n"; done)Executed 8 tests, with 2 failures\n"
cut="ci-quiet-watch: xcodebuild was still running after 343 s; stopped it (#164, #199)\n"
goes() { if [ "$(cat "$work/goes")" = "$1" ]; then echo "ok: $2"; else echo "FAIL: $2 ($(cat "$work/goes") goes)"; failures=$((failures + 1)); fi; }
seconds=343; phone "two tests stall, with too little time for a second go (#558)" fresh 65 "$stalled" 0 "Executed 2 tests, with 0 failures\n"
goes 1 "it asks for the fresh runner at once"
if grep -q 'Feel/testA.*Timed out while evaluating UI query' "$work/stalls/1.md"; then echo "ok: the stall is kept for the app's issue"
else echo "FAIL: the stall is kept for the app's issue"; cat "$work/stalls/1.md"; failures=$((failures + 1)); fi
requeued=1; phone "the same on the fresh runner" fail 65 "$stalled" 0 "Executed 2 tests, with 0 failures\n"
if grep -q OURO_NO_VERDICT=1 "$work/env"; then echo "ok: it says the tests gave no result"; else echo "FAIL: it says the tests gave no result"; failures=$((failures + 1)); fi
phone "a failed check on the fresh runner" fail 65 "$E\nExecuted 1 test, with 1 failure\n" 0 ""
if grep -q OURO_NO_VERDICT "$work/env"; then echo "FAIL: it says the tests failed"; failures=$((failures + 1)); else echo "ok: it says the tests failed"; fi; requeued=0
phone "a failed check beside the stalls, with too little time" fail 65 "$stalled$E\n" 0 "Executed 2 tests, with 0 failures\n"; seconds=2220
phone "two tests stall, with time for a second go" pass 65 "$stalled" 0 "Executed 2 tests, with 0 failures\n"
goes 2 "it runs them again on the same runner"
says() { if grep -q "after a reboot: \"[^\"]*$1" "$work/said"; then echo "ok: $2"; else echo "FAIL: $2"; cat "$work/said"; failures=$((failures + 1)); fi; }
phone "two tests stall, and the second go is cut off before a test ends (#558)" fresh 65 "$stalled" 124 "$cut"
says "still running after 343 s" "it names the cut, not the first go's stall"
phone "two tests stall, and the second go runs none" fresh 65 "$stalled" 0 "Executed 0 tests, with 0 failures\n"
says "it ran no test" "it says the second go ran no test"
# The same stall, with the app's own code on a processor in both looks at it (#477).
cat > "$work/bin/looks" <<'LOOKS'
#!/bin/sh
for at in 09:58:39 10:00:06; do
  { echo "Date/Time:        2026-12-27 $at.658 +0000"; echo "PID:              11"; echo "Duration:         3.00s"; echo
    echo "Process:          App [11]"; echo "Path:             /Containers/Bundle/Application/B/App.app/App"; echo
    echo '  Thread 0x1    DispatchQueue "com.apple.main-thread"(1)    300 samples (1-300)    priority 47    cpu time 2.9s'
    echo "  300  Page.body.getter + 1 (Page.swift:12,9 in App + 1) [0x1] 1-300"; echo
    echo "           0x1 -        0x2  app 1 (1)  <U>  /Containers/Bundle/Application/B/App.app/App"; } > "$1/test-look-$(echo $at | tr -d :).txt"
done
LOOKS
chmod +x "$work/bin/looks"
printf '#!/bin/sh\nn=$(($(cat "%s/goes") + 1)); echo $n > "%s/goes"; cat "%s/go$n"; "%s/bin/looks" "%s/feel"; exit "$(cat "%s/exit$n")"\n' "$work" "$work" "$work" "$work" "$work" "$work" > "$work/bin/xcodebuild"
froze="${six}    t =     0.00s Start Test at 2026-12-27 09:56:00.751\n<unknown>:0: error: -[U.Feel testA] : Failed to get matching snapshots: Timed out while evaluating UI query.\nTest Case '-[U.Feel testA]' failed (300.5 seconds).\nExecuted 7 tests, with 1 failure\n"
rm -rf "$work/stalls"; phone "an app that froze itself" fail 65 "$froze" 0 "Executed 1 test, with 0 failures\n"
goes 1 "it gets no second go"
if grep -q 'This is App, not a slow Mac.*`Page.body` (Page.swift:12)' "$work/stalls/1.md" && grep -q "::error title=The app froze::App stopped answering in Feel/testA" "$work/said"; then
  echo "ok: the check and the app's issue say where it froze"
else echo "FAIL: the check and the app's issue say where it froze"; cat "$work/said" "$work/stalls/1.md"; failures=$((failures + 1)); fi
printf '#!/bin/sh\nn=$(($(cat "%s/goes") + 1)); echo $n > "%s/goes"; cat "%s/go$n"; exit "$(cat "%s/exit$n")"\n' "$work" "$work" "$work" "$work" > "$work/bin/xcodebuild"
phone "the second go runs out of time" fresh 65 "$stalled" 124 "Executed 1 test, with 0 failures\n$cut"
phone "the second go finds jank, then runs out of time" fail 65 "$stalled" 124 "$E\nExecuted 1 test, with 1 failure\n$cut"
phone "the first go runs out of time" fresh 124 "${six}Executed 6 tests, with 0 failures\n$cut" 0 ""
goes 1 "it gets no second go on the same runner"
phone "a selector that matches nothing" fail 0 "Executed 0 tests, with 0 failures\n" 0 ""
if grep -q OURO_NO_VERDICT=1 "$work/env"; then echo "ok: it says no test gave a result"; else echo "FAIL: it says no test gave a result"; failures=$((failures + 1)); fi
phone "tests that never started" fail 65 "xcodebuild: error: no such scheme\n" 0 ""
if grep -q OURO_NO_VERDICT=1 "$work/env"; then echo "ok: it says none gave a result there either"; else echo "FAIL: it says none gave a result there either"; failures=$((failures + 1)); fi
# A job that only saves an app's pages is no check, so nothing makes it red (#578).
pages=1; requeued=1; seconds=343; phone "saving pages, a stall on the fresh runner too" fresh 65 "$stalled" 0 ""; requeued=0; seconds=2220
phone "saving pages, a page that can't be opened" pass 65 "$E\nExecuted 1 test, with 1 failure\n" 0 ""
if [ ! -e "$work/feel/whole" ]; then echo "ok: its pages are marked as perhaps not all"; else echo "FAIL: its pages are marked as perhaps not all"; failures=$((failures + 1)); fi
phone "saving every page" pass 0 "${six}Executed 6 tests, with 0 failures\n" 0 ""
if [ -e "$work/feel/whole" ]; then echo "ok: its pages are whole"; else echo "FAIL: its pages are whole"; failures=$((failures + 1)); fi
# A probe tries something on purpose, so its stalls stay off the issue somebody acts on (#680).
awk '/^        run: \|/ { on = 1; body = ""; next } on && /[^ ]/ && !/^          / { if (body ~ /Nothing stalled/) printf "%s", body; on = 0 } on { body = body substr($0, 11) "\n" }
  END { if (on && body ~ /Nothing stalled/) printf "%s", body }' "$here/../.github/workflows/feel-phones.yml" > "$work/stalls.sh"
printf '#!/bin/sh\necho "$*" >> "%s/told"\n[ "$2" = list ] && echo "[]"\nexit 0\n' "$work" > "$work/bin/gh"; chmod +x "$work/bin/gh"
mkdir -p "$work/stalls"; echo "- testA" > "$work/stalls/1.md"
for each in "probe/a-tap no" "someone/a-fix yes" "main yes"; do
  set -- $each; : > "$work/told"; : > "$work/summary"
  PATH="$work/bin:$PATH" RUNNER_TEMP="$work" BRANCH="$1" TITLE=T RUN=R APP_REF=A GH_REPO=o/r GITHUB_STEP_SUMMARY="$work/summary" bash "$work/stalls.sh" > "$work/said" 2>&1 || true
  if grep -q "issue create" "$work/told"; then got=yes; else got=no; fi
  if [ "$got" = "$2" ] && grep -q "Stalled in" "$work/summary"; then echo "ok: a stall on $1 opens an issue: $2"
  else echo "FAIL: a stall on $1 opens an issue: $2 (got $got)"; cat "$work/said"; failures=$((failures + 1)); fi
done
# A test that stops two fresh Macs is named, and that failure asks for no rerun (#632). Another test's failure still does.
twice() {
  what="$1" want="$2" why="$3" first="$4" second="$5"
  printf '%b' "$first" > "$work/first.log"; printf '%b' "$second" > "$work/second.log"
  said="$(GITHUB_ENV="$work/env" sh scripts/ci-broken-runner.sh "$why" "$work/first.log" | tr '\n' ' ')"
  on="$(SAID="$said" python3 -I -c '
import importlib.util, os
spec = importlib.util.spec_from_file_location("plan", "scripts/ci-requeue-plan.py")
plan = importlib.util.module_from_spec(spec); spec.loader.exec_module(plan)
job = {"id": 1, "name": "Ouro Feel shard 2 of 3 (free)", "conclusion": "success", "run_attempt": 1, "started_at": "1"}
print(plan.plan("feel", [job], lambda i: os.environ["SAID"])[0].get("stopped", ""))')"
  again="$(OURO_REQUEUED=1 OURO_STOPPED_ON="$on" GITHUB_ENV="$work/env" sh scripts/ci-broken-runner.sh "$why" "$work/second.log")" && again="it passed"
  case "$again" in *"stopped on two fresh Macs"*"rerun it on"*) got=both ;; *"$want stopped on two fresh Macs"*) got="$want" ;; *"rerun it on a fresh runner (#74)"*) got=runner ;; *) got="$again" ;; esac
  if [ "$got" = "$want" ]; then echo "ok: $what"; else echo "FAIL: $what: $again"; failures=$((failures + 1)); fi
}
fell() { printf "<unknown>:0: error: -[FixtureUITests.Catches %s] : Failed to get matching snapshot: Timed out while evaluating UI query.\\\\nTest Case '-[FixtureUITests.Catches %s]' failed (181.8 seconds).\\\\n" "$1" "$1"; }
long="xcodebuild was still running after 2700 s"; quiet="xcodebuild wrote nothing for 600 s"
running="Test Case '-[FixtureUITests.Catches testA]' started.\nTest Case '-[FixtureUITests.Catches testA]' passed (2.0 seconds).\nTest Case '-[FixtureUITests.Catches testB]' started.\n"
twice "the same test fails on two Macs" Catches/testA "$long" "$(fell testA)" "$(fell testZ)$(fell testA)"
twice "different tests fail on two Macs" runner "Timed out" "$(fell testA)" "$(fell testB)"
twice "the same test hangs on two Macs" Catches/testB "$quiet" "$running" "$running"
twice "two slow Macs run out of time in the same test" runner "$long" "$running" "$running"
twice "no test ran on either" runner "The simulator did not boot" "" ""
test "$failures" -eq 0
