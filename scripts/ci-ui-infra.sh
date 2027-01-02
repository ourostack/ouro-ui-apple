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
#   a while, so a wait of the test's own overran (`OuroDuoHinge`, #425), or the simulated
#   Duo's iOS kept the keyboard from the app after a fold in each of a test's goes (`OuroDuoHinge.appHasKeys`, #460);
# - `unanswered`: XCUITest asked the simulator for something and got no answer: a screenshot (#43), a launch (#267), a
#   process for the app it launched, an end to one, a turn, a read of the screen, a key press (#385). A read times out this way
#   only when the app did answer and a slow Mac took over a minute to finish it. An app that hangs for 30 s fails with
#   "process main thread busy" instead, which always exits 1 (#393). Ouro Feel says the same of a screen it couldn't read,
#   when it found no fault of the app's (`FeelScreenRead`, #549).
# - `held_up`: XCUITest says the app "has an empty frame" straight after a read of it that took 20 s or more. That read came
#   back empty because it hung, not because the app has no window (#676). With no such read before it, it is the app's.
# - a tap the simulator lost (#532), read from the phone's log by `lost_taps` below. Every test that
#   failed for anything else must have lost one of its own taps.
# None of these earns another go for a test in which the app's own code kept its main thread busy through two looks at it
# (`froze` in scripts/ci-stalls.py, #477): the same freeze can pass on a second go, only slower. That is said on stderr. One look, a
# thread that was waiting, or no look at all proves nothing, so the run keeps its other go.
# `aftermath` is XCUITest tripping over a request the machine left hanging in an earlier test, or a phone of a two-phone
# walk stopping after its test had failed (`OuroPhone.post`). It is no cause by itself.
set -u
log="$1"; bundle="${2:-}"
runner='Lost connection to testmanagerd|never finished bootstrapping|Test runner exited before starting test execution|Simulator device failed to launch [^ ]+\.xctrunner|-Runner \([0-9]+\) encountered an error \(The test runner crashed while preparing to run tests|Failed to establish communication with the test runner|Unable to find a device matching the provided destination specifier|Failed to get list of active applications|Timed out (waiting for AX loaded notification|while loading Accessibility)|xcodebuild (wrote nothing for|was still running after) [0-9]+ s|: error: -\[[^]]+\] : failed(: caught error: "| - )(The Mac stalled: a [0-9]+ s wait took [0-9]+ s|iOS kept the keys from the app after a fold, [0-9]+ times)'
unanswered=': error: -\[[^]]+\] : Failed to (.*: Timed out (while [A-Za-z ]+|waiting for confirmation of orientation change|attempting to launch app)|terminate [^ ]+: Failed to terminate|get background assertion for target app|get launch progress for)|: error: -\[[^]]+\] : Application [^ ]+ does not have a process ID|: error: -\[[^]]+\] : failed - .*could not check: reading the screen failed: .*(Timed out while evaluating UI query|a read of the app hung for [0-9]+ s and came back empty)'
aftermath=': error: -\[[^]]+\] : Invalid usage accessing unfinished future result from nested run loop|: error: -\[[^]]+\] : failed: caught error: "This phone.s test had already failed, so it stopped before '
# Prints each failed test that lost a tap to the simulator, as Class/test. XCUITest makes a pretend touch screen for each
# touch. Sometimes the simulator sets up two for one finger, and the tap never reaches the app, though XCUITest reports it as
# made. The phone's log shows it:
# - cancelled: a finger went down and never came up, and its touch screen was taken away with it still touching;
# - never landed: a touch screen came and went with no finger on it. Typing looks the same, so the test's steps are matched to
#   the touch screens in order, and only when there are as many of one as of the other: the two clocks can be 0.2 s apart.
# The log is read from the phone itself while it's on: the bundle keeps only its last three minutes, and on an iPhone Duo they began
# after the test's last tap. With the phone off, the bundle's is read. No readable log names no test, so the failure stays the app's.
lost_taps() {
  python3 -I - "$1" <<'PY'
import datetime
import json
import os
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path

TOUCHES = ("Tap", "Double", "Two", "Press", "Swipe", "Drag", "Long")


TOUCH_LINES = ("--style", "compact", "--predicate", 'process == "backboardd" AND category == "TouchEvents"')


# A caller whose step is about to end says how long is left for this.
ENDS = time.monotonic() + min(150, float(os.environ.get("OURO_TAPS_SECONDS") or 150))


def tool(*args, limit=150):
    left = max(1, min(limit, ENDS - time.monotonic()))
    return subprocess.run(args, capture_output=True, text=True, timeout=left, check=True).stdout


def unread(whose, why):
    print(f"ci-ui-infra: {whose} can't be read: {(getattr(why, 'stderr', None) or type(why).__name__).strip()[-300:]}", file=sys.stderr)


def results(bundle, *what):
    return json.loads(tool("xcrun", "xcresulttool", "get", "test-results", *what, "--path", bundle))


def times(activities):
    """Each go at a test: when it began and ended, and the words of each step that sent an event, in order."""
    for run in activities.get("testRuns", []):
        at, sent = [], []

        def read(steps, above):
            for step in steps:
                title, start = step.get("title", ""), step.get("startTime")
                if start:
                    at.append(start)
                    if title.startswith("Synthesize event"):
                        sent.append((start, above))
                read(step.get("childActivities", []), above if title.startswith("Synthesize") else title)

        read(run.get("activities", []), "")
        if at:
            yield min(at) - 1, max(at) + 2, [words for _, words in sorted(sent)]


def fingers(log):
    """Every pretend touch screen in the phone's log: when it came, and whether its finger landed and was cancelled.

    An iPhone Duo's own screens come again each time its hinge moves, with no finger. iOS 26 calls a test's touch screens
    "builtin" too, so the phone's own are known by their name.
    """
    screens, own = {}, set()
    for line in log.splitlines():
        when = re.match(r"\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+", line)
        sender = re.search(r"sender(?:ID:)? ?(?:0x)?([0-9A-Fa-f]{8,})", line)
        if sender and when:
            began = datetime.datetime.strptime(when[0], "%Y-%m-%d %H:%M:%S.%f").replace(tzinfo=datetime.timezone.utc)
            screen = screens.setdefault(sender[1].upper(), {"at": began.timestamp(), "landed": False, "cancelled": False})
            if "name: CoreDevice touchscreen" in line:
                own.add(sender[1].upper())
            if "did disappear" in line and re.search(r"contacts: \[pathIndex.*touching", line):
                screen["cancelled"] = True
        elif screens and "presence: touching" in line:
            # The line names no touch screen. A test has one finger down at a time, so it's the newest one's.
            screens[next(reversed(screens))]["landed"] = True
    return [screen for sender, screen in screens.items() if sender not in own]


def lost(began, ended, steps, screens):
    mine = [screen for screen in screens if began <= screen["at"] <= ended]
    if any(screen["cancelled"] for screen in mine):
        return True
    return len(steps) == len(mine) and any(step.startswith(TOUCHES) and not screen["landed"] for step, screen in zip(steps, mine))


def on_phones(udids, began):
    """The touch screens in the log of each phone itself, which goes back to `began`; none from a phone that is off."""
    screens = []
    for udid in udids:
        try:
            screens += fingers(tool("env", "SIMCTL_CHILD_TZ=UTC", "xcrun", "simctl", "spawn", udid, "log", "show", "--start", f"@{int(began)}",
                                    *TOUCH_LINES, limit=60))
        except (OSError, subprocess.SubprocessError) as why:
            unread(f"the log of {udid}", why)
    return screens


def in_bundle(bundle):
    """The touch screens in the last three minutes of the phone's log, which is all Xcode keeps in a result."""
    screens = []
    with tempfile.TemporaryDirectory() as folder:
        tool("xcrun", "xcresulttool", "export", "diagnostics", "--path", bundle, "--output-path", folder)
        for archive in Path(folder).rglob("*.logarchive"):
            screens += fingers(tool("env", "TZ=UTC", "log", "show", "--archive", str(archive), *TOUCH_LINES))
    return screens


def main(bundle):
    summary = results(bundle, "summary")
    failed = {f["testIdentifierString"] for f in summary.get("testFailures", [])}
    goes = {test: list(times(results(bundle, "activities", "--test-id", test))) for test in sorted(failed)}
    began = min((go[0] for each in goes.values() for go in each), default=None)
    if began is None:
        return
    udids = {d.get("device", {}).get("deviceId") for d in summary.get("devicesAndConfigurations", [])} - {None}
    screens = on_phones(sorted(udids), began) or in_bundle(bundle)
    for test, each in goes.items():
        if any(lost(*go, screens) for go in each):
            print(test.removesuffix("()"))


try:
    main(sys.argv[1])
except (OSError, subprocess.SubprocessError) as why:
    unread("the result bundle", why)
    sys.exit(1)
PY
}
# Ends with 1, saying why, when a test failed because the app froze itself.
unless_it_froze() {
  if frozen="$(python3 -I "$(dirname "$0")/ci-stalls.py" froze "$log" ${bundle:+"$bundle"} 2>/dev/null)"; then
    echo "::error title=The app froze::$frozen" >&2
    exit 1
  fi
}
# Prints the line number of each "empty frame" failure that came within 10 s of the end of a read of the app that took 20 s
# or more. The same words can fail the app elsewhere in the log, so a line's text alone doesn't say which it is.
held_up() {
  awk '
    /^Test Case .* started\./ || /Start Test at / { step = ""; hung = 0; next }
    match($0, /^ *t = +[0-9.]+s /) {
      now = substr($0, RSTART, RLENGTH); gsub(/[^0-9.]/, "", now); now += 0
      if (step ~ /Find the (Target Application|Window)/ && now - then >= 20) hung = now
      step = $0; then = now
      next
    }
    / : Element (Target Application|Window) .*cannot request screenshot data because it has an empty frame/ && hung > 0 && then - hung <= 10 { print NR }
  ' "$log"
}
held="$(held_up | tr '\n' ' ')"
# When the simulator's home screen crashes as a test launches the app, XCUITest reports the failed launch, then "crashed" for
# the app and for the home screen. Only a "crashed" after that launch, in the same test, is the machine's.
others="$(awk -v held=" $held" '
  index(held, " " NR " ") { next }
  match($0, /: error: -\[[^]]+\] : /) {
    test = substr($0, RSTART, RLENGTH)
    if (/ : Failed to get launch progress for .*The system shell \(SpringBoard:[0-9]+\) probably crashed/) fell[test] = 1
    if (!(test in fell && / : [^ ]+ crashed$/)) print
  }' "$log" | grep -vE "$runner|$unanswered|$aftermath")"
if [ -n "$others" ]; then
  [ -d "$bundle" ] || exit 1
  # A lost tap never reaches the app, so it can't crash it. iOS also cancels the finger on a notification's banner as the banner
  # opens the app, which looks like a lost tap. Ouro Feel says, passing or failing, when that tap opened the app (#664), so a
  # failed test that says so isn't put down to a lost tap. Another test's words don't count.
  if echo "$others" | grep -v ' : com\.apple\.' | grep -qE ' : [^ ]+ crashed$'; then exit 1; fi
  taps="$(lost_taps "$bundle")" && [ -n "$taps" ] || exit 1
  # `-[Target.Class test]` in xcodebuild's own words, `-[Class/test()]` in the results'.
  short='s/.*-\[([^].]+\.)?([^] ./]+)[ /]([^]()]+)(\(\))?\].*/\2\/\3/'
  opened="$(awk '
    match($0, /-\[[^]]+\]/) && (/Test Case .* started/ || /: error: -\[/) { test = substr($0, RSTART, RLENGTH) }
    /a tapped notification opened / && test { print test }
    /Test Case .* (passed|failed) \(/ { test = "" }' "$log" | sed -E "$short" | sort -u)"
  echo "$others" | sed -E 's/(: error: -\[[^]]+\]).*/\1/' | sed -E "$short" | sort -u |
    while IFS= read -r test; do
      echo "$taps" | grep -qxF "$test" || exit 1
      if echo "$opened" | grep -qxF "$test"; then exit 1; fi
    done || exit 1
  unless_it_froze
  echo "The simulator lost a tap in $(echo "$taps" | tr '\n' ' ' | sed 's/ $//')"
  exit 0
fi
cause="$({ cat "$log"; test -n "$bundle" && xcrun xcresulttool get test-results summary --path "$bundle" 2>/dev/null; } |
  grep -m1 -oE "$runner|$unanswered" | head -1)"
if [ -z "$cause" ] && [ -n "$held" ]; then cause="$(sed -nE "${held%% *}"'s/.*(: error: -\[[^]]+\] : .*)/\1, after a read of it hung/p' "$log")"; fi
[ -n "$cause" ] || exit 1
unless_it_froze
echo "${cause#: error: }"
