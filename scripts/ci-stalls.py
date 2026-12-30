#!/usr/bin/env python3
"""CI only: what stalled in a UI test run, and whether the app or the Mac held it up (#558, #477).

    python3 -I scripts/ci-stalls.py report <where> <xcodebuild log> [<result bundle>]
    python3 -I scripts/ci-stalls.py hung <where> <xcodebuild log> [<result bundle>]
    python3 -I scripts/ci-stalls.py froze <xcodebuild log> [<result bundle>]

`report` prints Markdown for the app's issue: for each failed test, what XCUITest said, the last step before it (which names
what was being read), and what the app's main thread was doing. `hung` prints the same for only the tests in which the app
itself hung, and nothing when there are none. `froze` says in a line which of the app's own functions kept it from
answering, and exits 0; it exits 1 when nothing proves one did.

`report` leaves out a test that lost a tap while the app went on answering, since nothing stalled (ourostack/poopalz#358).
scripts/ci-ui-infra.sh names the tests that lost one, in the cause the caller puts in OURO_STALL_CAUSE.

What the main thread was doing comes from macOS's spindump reports. XCUITest in Xcode 27 attaches one to the failed test when it
gives up on an app. Xcode 26 attaches none, so scripts/ci-quiet-watch.sh takes them too, beside the log.
"""
import datetime
import json
import os
import re
import subprocess
import sys
import tempfile
from collections import Counter
from pathlib import Path

STEP = re.compile(r"^\s*t = +([\d.]+)s\s+(.*\S)")
ERROR = re.compile(r": error: -\[(?:[^\].]+\.)?([^\] ]+) ([^\]]+)\] : (.*)")
BEGAN = re.compile(r"^\s*t = +[\d.]+s Start Test at (\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)")
ENDED = re.compile(r"^Test Case '-\[(?:[^\].]+\.)?([^\] ]+) ([^\]]+)\]' \w+ \(([\d.]+) seconds\)")
HUNG = "process main thread busy"
LOST = "The simulator lost a tap in "
STARTED = re.compile(r"^Test Case '-\[(?:[^\].]+\.)?([^\] ]+) ([^\]]+)\]' started")
# XCUITest writes a step about once a second while the app answers. In the run of poopalz#358, the test that lost a tap was never
# quiet for more than 3.5 s, and one that passed was for 7.5 s. In runs that had poopalz#289's freeze, it left 20 to 151 s.
QUIET = 10
# On the processor this much of the time, twice: a Mac short of processors would have given the thread less.
BUSY = 0.8
# Two looks at least this many seconds apart are two looks at one freeze, not at one passing piece of work.
APART = 20
# How much of each look the app's own code, and one function of it, must be in. An app that rebuilds a page without end spends
# most of that time in SwiftUI: in the freeze these come from its own code was in 7% of the samples, SettingsView.body in 2.6%.
OWN, ONE = 0.05, 0.02


def clock(text):
    """A time as this Mac's own clock shows it, which is how the log and the spindump both write it."""
    return datetime.datetime.strptime(text, "%Y-%m-%d %H:%M:%S")


def stalls(log):
    """Each failed test, once: what XCUITest said first and in all, the step before it, and when the test began, last tapped
    something, reached that step and ended."""
    seen, failing = {}, None
    step, began, at, tapped = "no step", None, None, None
    for line in log.splitlines():
        if found := BEGAN.match(line):
            # A test whose runner died says nothing of its end, so the next one's start is that.
            for test in seen.values():
                test["ended"] = test["ended"] or clock(found[1])
            began = at = clock(found[1])
            tapped = None
        if found := STEP.match(line):
            step, failing = found[2], None
            at = began and began + datetime.timedelta(seconds=float(found[1]))
            if step.startswith("Synthesize event"):
                tapped = at
        elif found := ERROR.search(line):
            failing = seen.setdefault(f"{found[1]}/{found[2]}", {
                "said": found[3][:200], "all": "", "step": step[:200], "began": began, "at": at, "tapped": tapped, "ended": None})
            failing["all"] += found[3] + "\n"
        elif failing and line.startswith("  - "):
            failing["all"] += line + "\n"
        elif found := ENDED.match(line):
            if (test := seen.get(f"{found[1]}/{found[2]}")) and test["began"] and not test["ended"]:
                test["ended"] = test["began"] + datetime.timedelta(seconds=float(found[3]) + 1)
        elif line.startswith("ci-quiet-watch:"):
            seen.setdefault("the whole run", {"said": line[len("ci-quiet-watch: "):], "all": "", "step": step[:200],
                                              "began": began, "at": at, "tapped": tapped, "ended": None})
    return seen


def app_in(text):
    """The part of a spindump about the app under test: the one app installed on the simulator that isn't a test runner."""
    target = re.search(r"^PID: +(\d+)$", text, re.M)
    heads = list(re.finditer(r"^Process: +(.+) \[(\d+)\].*$", text, re.M))
    found = []
    for number, head in enumerate(heads):
        part = text[head.start():heads[number + 1].start() if number + 1 < len(heads) else len(text)]
        path = re.search(r"^Path: +(.+)$", part, re.M)
        if path and re.search(r"/Containers/Bundle/Application/[^/]+/[^/]+\.app/[^/]+$", path[1]) and not head[1].endswith("-Runner"):
            found.append((head[1], head[2], part))
    aimed = [each for each in found if target and each[1] == target[1]]
    return aimed[0] if aimed else found[0] if len(found) == 1 else None


def look(text):
    """What one spindump shows of the app's main thread, or None when it doesn't show it."""
    app = app_in(text)
    at = re.search(r"^Date/Time: +(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)", text, re.M)
    took = re.search(r"^Duration Sampled: +([\d.]+)s", text, re.M) or re.search(r"^Duration: +([\d.]+)s", text, re.M)
    if not (app and at and took and float(took[1])):
        return None
    name, pid, part = app
    # spindump sometimes leaves the main thread's queue out. It is still the one thread that begins at dyld's `start`.
    thread = (re.search(r"^ +Thread .*com\.apple\.main-thread.*? (\d+) samples.*$", part, re.M) or
              re.search(r"^ +Thread .*? (\d+) samples.*$(?=\n(?: +<.*\n)? *\d+ +start \+)", part, re.M))
    if not thread:
        return None
    cpu = re.search(r"cpu time <?([\d.]+)s", thread[0])
    calls = []
    for line in part[thread.end() + 1:].split("\n"):
        if not line.strip():
            break
        if call := re.match(r"^([ *]*)(\d+) +(.*)$", line):
            calls.append((len(call[1]), int(call[2]), call[3]))
    total = int(thread[1])
    if not calls or not total:
        return None
    # The app's own code is what its bundle holds. A test library can be in there too.
    images = {line.rsplit("/", 1)[-1] for line in part.splitlines() if re.match(r"^ *0x[0-9a-f]+ +- .*\.app/", line)}
    images = {image for image in images if not image.startswith(("XCT", "libXCT"))}
    own, tests, names, places = 0, 0, Counter(), {}
    in_own = in_tests = None
    above = []
    for depth, samples, call in calls:
        above = [each for each in above if each[0] < depth]
        in_own = None if in_own is not None and depth <= in_own else in_own
        in_tests = None if in_tests is not None and depth <= in_tests else in_tests
        image = re.search(r"([^()]+?) \+ \d+\)", call)
        image = image[1].rsplit(" in ", 1)[-1] if image else ""
        if image.startswith("XCT") and in_tests is None:
            in_tests, tests = depth, tests + samples
        # The app's entry point is under everything its main thread does, so it says nothing.
        if image not in images or re.match(r"(static .*\.\$?main\(\)|main|start|\w*_main_executable\w*) \+", call):
            continue
        if in_own is None:
            in_own, own = depth, own + samples
        place = re.search(r"\(([^()<>]+\.\w+):(\d+)", call)
        if not place or re.match(r"(protocol witness|(\w+ )*thunk|partial apply|outlined) ", call):
            continue
        what = re.sub(r"^((implicit )?closure #\d+ in )+", "", call)
        what = re.sub(r" \+ \d+ \(.*|\(.*", "", what).replace(".getter", "").replace("`", "")
        if what not in [each[1] for each in above]:
            above.append((depth, what))
            names[what] += samples
            places.setdefault(what, f"{place[1]}:{place[2]}")
    return {"app": name, "pid": pid, "at": clock(at[1]), "cpu": float(cpu[1]) if cpu else 0.0, "seconds": float(took[1]),
            "own": own / total, "tests": tests / total, "names": Counter({name: samples / total for name, samples in names.items()}), "places": places}


def looks(log, bundle):
    """Every look at the app this run left: the watch's own beside the log, and XCUITest's in the bundle."""
    log = Path(log)
    beside = lambda: sorted(log.parent.glob(f"{log.stem}-look-*.txt"))
    if bundle and Path(bundle).is_dir() and not any("-look-xcode-" in each.name for each in beside()):
        with tempfile.TemporaryDirectory() as folder:
            try:
                subprocess.run(["xcrun", "xcresulttool", "export", "attachments", "--path", bundle, "--output-path", folder],
                               capture_output=True, timeout=90, check=True)
                # Kept beside the log, so the artifact has them in the open and the next call needn't fetch them again.
                files = [each for test in json.loads((Path(folder) / "manifest.json").read_text()) for each in test["attachments"]
                         if each.get("suggestedHumanReadableName", "").startswith("Spindump")]
                for number, each in enumerate(files, 1):
                    text = (Path(folder) / Path(each["exportedFileName"]).name).read_bytes()
                    (log.parent / f"{log.stem}-look-xcode-{number}.txt").write_bytes(text)
            except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
                files = []
                print(f"ci-stalls: no spindumps read from {bundle}: {error}", file=sys.stderr)
            if not files:
                (log.parent / f"{log.stem}-look-xcode-none.txt").write_text("No spindump was read from the result bundle.\n")
    found = [look(each.read_text(errors="replace")) for each in beside()]
    return sorted((each for each in found if each), key=lambda each: each["at"])


def during(test, seen):
    """The looks taken while this test ran."""
    if not test["began"]:
        return []
    return [each for each in seen if test["began"] <= each["at"] and (not test["ended"] or each["at"] <= test["ended"])]


def busy(each):
    return each["cpu"] / each["seconds"] >= BUSY


def froze(test, seen):
    """The app's own function that kept its main thread from answering through two looks, or None.

    Strict, because it takes a second go away. The last look is from the step that failed, and the first from after the test's
    last tap, which the app did answer. From one to the other, each look finds the same process's main thread on a processor nearly
    all the time and in the same function of the app's, with next to none of it XCUITest's own reading of the screen. Work
    that a slow Mac holds up fails that: the thread gets only part of a processor."""
    for first in seen:
        for last in reversed(seen):
            span = [each for each in seen if first["at"] <= each["at"] <= last["at"]]
            if (last["at"] - first["at"]).total_seconds() < APART or {each["pid"] for each in span} != {first["pid"]}:
                continue
            # The spindump's clock shows whole seconds.
            if last["at"] < test["at"].replace(microsecond=0) or (test["tapped"] and first["at"] < test["tapped"].replace(microsecond=0)):
                continue
            same = set.intersection(*({name for name, share in each["names"].items() if share >= ONE} for each in span))
            if same and all(busy(each) and each["own"] >= OWN and each["tests"] < 0.1 for each in span):
                name = max(sorted(same), key=lambda each: sum(one["names"][each] for one in span))
                return f"`{name}` ({first['places'][name]})"
    return None


def say(each):
    """One look, in plain words."""
    app, share = each["app"], each["cpu"] / each["seconds"]
    words = f"At {each['at']:%H:%M:%S}, {app}'s main thread was "
    words += "busy" if share >= BUSY else "mostly waiting" if share < 0.2 else "getting only part of a processor"
    words += f": it ran for {each['cpu']:.1f} of {each['seconds']:.1f} seconds."
    if each["tests"] >= 0.1:
        words += f" XCUITest was using it to read the screen for {each['tests']:.0%} of that time."
    if each["names"] and (share >= BUSY or each["own"] >= 0.5):
        name = each["names"].most_common(1)[0][0]
        words += f" Of {app}'s own code, `{name}` ({each['places'][name]}) was seen most."
    elif each["own"] < 0.1:
        words += f" Next to none of it was in {app}'s own code."
    return words


def load(log, test):
    """How busy the Mac was while this test ran, from the watch's record; None without one."""
    record = Path(log).with_name(f"{Path(log).stem}-load.txt")
    if not test["began"] or not record.is_file():
        return None
    rows = [row for row in map(str.split, record.read_text(errors="replace").splitlines()) if len(row) == 4]
    rows = [(clock(f"{row[0]} {row[1]}"), float(row[2]), row[3]) for row in rows]
    rows = [row for row in rows if test["began"] <= row[0] and (not test["ended"] or row[0] <= test["ended"])]
    if not rows:
        return None
    loads = sorted(row[1] for row in rows)
    return f"The Mac's load was {loads[len(loads) // 2]:.0f} through most of this test and {loads[-1]:.0f} at its highest, on {rows[-1][2]} processors."


def silences(log):
    """The longest each test that ended went without a step, in seconds."""
    longest, name, last, gap = {}, None, 0.0, 0.0
    for line in log.splitlines():
        if found := STARTED.match(line):
            name, last, gap = f"{found[1]}/{found[2]}", 0.0, 0.0
        elif found := STEP.match(line):
            gap, last = max(gap, float(found[1]) - last), float(found[1])
        elif (found := ENDED.match(line)) and name == f"{found[1]}/{found[2]}":
            longest[name] = max(longest.get(name, 0.0), gap, float(found[3]) - last)
            name = None
    return longest


def only_lost_a_tap(name, test, mine, cause, quiet):
    """Whether the simulator lost one of this test's taps and nothing shows the app not answering. A test can lose one tap and
    then find a real freeze, so its errors, its looks and its steps must all be clear of one."""
    return (cause.startswith(LOST) and name in cause[len(LOST):].split() and quiet.get(name, QUIET) < QUIET
            and not any(map(busy, mine)) and not re.search(rf"{HUNG}|Timed out|froze", test["all"]))


def report(where, log, bundle=None, hung=False):
    out, seen, cause = [], looks(log, bundle), os.environ.get("OURO_STALL_CAUSE", "")
    text = Path(log).read_text(errors="replace")
    quiet = silences(text)
    for name, test in stalls(text).items():
        mine = during(test, seen)
        if hung and not froze(test, mine) and HUNG not in test["all"]:
            continue
        if not hung and only_lost_a_tap(name, test, mine, cause, quiet):
            continue
        out.append(f"- `{name}`: {test['said'].replace('`', '')}. The step before it: `{test['step'].replace('`', '')}`")
        out += [f"  - {say(each)}" for each in mine]
        if at := froze(test, mine):
            out.append(f"  - **This is {mine[0]['app']}, not a slow Mac.** Its main thread stayed busy in its own code from one look to the next, in {at}. It gets no other go.")
        elif HUNG in test["all"]:
            out.append("  - XCUITest says the app hung, so it gets no other go.")
        elif mine:
            out.append("  - Nothing here proves the app froze itself, so this counts as the Mac's.")
        if not mine:
            out.append("  - Nobody looked at the app's main thread in time, so what held it up isn't known.")
        if busy_mac := load(log, test):
            out.append(f"  - {busy_mac}")
    return "\n".join([f"**{where}**", "", *out]) + "\n" if out else ""


def main(what, *rest):
    if what in ("report", "hung"):
        print(report(*rest, hung=what == "hung"), end="")
        return 0
    seen = looks(rest[0], rest[1] if len(rest) > 1 else None)
    for name, test in stalls(Path(rest[0]).read_text(errors="replace")).items():
        mine = during(test, seen)
        if at := froze(test, mine):
            print(f"{mine[0]['app']} stopped answering in {name.replace('`', '')}: its own code kept its main thread busy, in {at.replace('`', '')}")
            return 0
    return 1


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:]))
