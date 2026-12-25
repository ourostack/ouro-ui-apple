#!/usr/bin/env python3
"""Runs one journey on two iPhone simulators at once: phone A runs one UI test while phone B runs another, against one backend.

    python3 -I scripts/two-phones.py run --project App.xcodeproj --scheme App \\
        --a AppUITests/TwoPhones/testInviter --b AppUITests/TwoPhones/testJoiner --out .build/two-phones \\
        [--backend 'npm run dev -- --port $OURO_BACKEND_PORT' --backend-url 'http://127.0.0.1:$OURO_BACKEND_PORT/health'] [--push] [--status] [--build-argument NAME=value ...]
    python3 -I scripts/two-phones.py --selftest

It builds the tests once, starts the backend and waits for it to answer, then boots one simulator at a time, each once the
Mac has settled. A Mac that stays busy stops the walk. A GitHub-hosted runner, where the walk is all there is to wait for,
settles once, after both, and goes on after 10 minutes. Then it runs both tests together. The backend command must keep running: if it ends, the walk stops at once. Each run reads its phone (OURO_PHONE, A or B) and the folder they share
(OURO_PHONES_DIR) through OuroPhone (OuroHXTesting).

It passes only when both tests ran and passed. A test that failed, was skipped or never ran fails the walk, and so does a
name that matches no test: `xcodebuild` alone calls the last two a success. On a GitHub-hosted runner, a walk that failed only
because of the machine (scripts/ci-ui-infra.sh says which failures are) is walked once more on new phones, and the first
go's results move to --out's `first-go`. In --out it leaves, for each phone, the
result bundle and log, the pictures (phones/shots) and the backend's log.

--push says the walk waits for real pushes from APNs, which takes two things. The Mac must be a physical one: a simulator
borrows its host's device certificate to get a push token, and a virtual machine, which every GitHub-hosted runner is, has
none. So it is run by hand, on a commit you have read, and never by GitHub Actions: a pull request to a public repository
could otherwise run its own code on that Mac. And the app must be signed with the aps-environment entitlement, so this builds signed to run locally, never
CODE_SIGNING_ALLOWED=NO. With --push it stops before any test when either is missing, and a walk in which no phone saw a push fails: the push steps
were skipped. Without --push the tests read
OuroPhone.getsPushes as false, and the result says that no push was checked. Nothing here ever fakes a push (`simctl push`).

--status puts the result on the commit, as the GitHub status "Two phones, real pushes" or "Two phones, no pushes", so a
pull request can show, or require, a walk that a physical Mac ran. It needs a clean checkout of a pushed commit.

Each run picks two free ports, so walks side by side never share a backend. The backend command and both tests get them
as OURO_BACKEND_PORT and OURO_BACKEND_PORT_2 (OuroPhone.backendPort and backendPort2), and --backend-url may name them:
'http://127.0.0.1:$OURO_BACKEND_PORT/health', in single quotes so the shell leaves it alone. A fixed port works too; the
walk then stops if something already answers there.

On a GitHub-hosted runner it removes the jobs a new iPhone runs on its first day (indexing, photo analysis, widgets, Siri and
the like: FIRST_BOOT_JOBS) once each simulator is up, since two of them overload its 3 cores for longer than the tests take. The push daemon, com.apple.apsd, goes too: no push
can arrive on a virtual machine, and there it retries without a pause. --keep-job com.apple.chronod keeps one the app needs,
here for its widgets. Anywhere else every job stays. --min-ios 27.0 stops the walk when a simulator runs an older iOS. If the tests still
start on an overloaded Mac, the result says so.

--boot-command (or OURO_SIM_BOOT) names a program that boots a simulator in place of `simctl boot`, for a Mac with rules
about that. It gets the UDID as its one argument and returns once that simulator is ready: exit 0 is ready, 75 is "not
now, try later" and anything else is a failed boot. A 75 for phone A stops the walk; for phone B, whose turn comes while
the Mac is still busy from phone A, it is tried again for up to 15 minutes. Every simulator the walk boots goes through it.
With --push it must leave the simulator's push daemon, com.apple.apsd, running: without it there is no push token.

--b-command, in place of --b, makes phone B a program instead of a simulator, for a Mac that may not run two. It runs in the
project's folder from the moment phone A's test starts, with OURO_PHONE=B, OURO_PHONES_DIR and both ports, and acts through
the backend. It trades signals with phone A as files in OURO_PHONES_DIR (OuroPhoneSignals): it posts "joined" by writing
B.joined.signal, reads A.invite.signal, and A.ended means phone A is done. Its exit code is phone B's result. When either
one fails, the other is stopped. The report and the status then say "One phone", since phone B's screens were never used.

When a --push walk fails, it saves what each simulator's push services and the app logged to --out's `private` folder before
deleting the simulator. Those files can hold device tokens: don't publish them.

Variables named OURO_BACKEND_ENV hold secrets for the backend: lines of NAME=value that only the backend command gets.
The build and the tests never see them.
"""
import argparse
import contextlib
import importlib.util
import io
import json
import math
import os
import plistlib
import re
import shlex
import shutil
import signal
import socket
import string
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("ci_simulator", HERE / "ci-simulator.py")
sim = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sim)

PHONES = ("A", "B")
STOPPED, NEVER = "stopped", "never started"
# A second simulator booting beside the first took over 300 s in 2 of 3 hosted walks, and booted when given another go.
BOOT_LIMIT = 600
BACKEND_LIMIT = 300
NOT_NOW = 75
LOG_LIMIT = 180
PUSH_PROCESSES = ("SpringBoard", "apsd", "usernotificationsd")
NOT_NOW_PAUSE = 30
SETTLE_LIMIT = 900
SETTLED_LOAD_PER_CORE = 10
# A guard, not the usual wait: with the jobs below gone, a hosted runner took 41, 69 and 142 s to settle (run 51311425321, #388).
HOSTED_SETTLE_LIMIT = 600
# On a virtual machine the push daemon can't get the certificate it needs, so it retries without a pause. Without it a
# simulator logged about 13,000 lines a minute instead of 130,000 (run 51303712133). No push can arrive there either way.
PUSH_DAEMON = "com.apple.apsd"
# What a new iPhone does on its first day: index, analyse, sync and draw widgets. No walk looks at any of it. Never put a job
# here that a test needs: SpringBoard, usernotificationsd, testmanagerd.
FIRST_BOOT_JOBS = ["com.apple." + job for job in """PosterBoard chronod knowledgeconstructiond amsengagementd mediaanalysisd
    mediaanalysisd.service photoanalysisd searchd corespotlightservice spotlightknowledged spotlightknowledged.updater hybridsearchd
    suggestd siriactionsd siriknowledged contacts.postersyncd assetsd.nebulad cloudphotod managedassetsd homed weatherd triald
    icloudmailagent ScreenTimeAgent gamed intelligenceplatformd modelmanagerd newsd familycircled findmy.findmylocated remindd
    assistantd fitcore ap.adprivacyd financed SafariBookmarksSyncAgent FamilyControlsAgent email.maild navd intelligencetasksd parsecd
    ClipServices.clipserviced GameController.gamecontrollerd jetpackassetd nanotimekitcompaniond videosubscriptionsd siriinferenced
    Safari.passwordbreachd ap.promotedcontentd modelcatalogd wcd sirittsd imautomatichistorydeletionagent avatarsd fileindexerd
    Safari.SafeBrowsing.Service geoanalyticsd generativeexperiencesd voicebankingd""".split()]
SIGN_LOCALLY = ["CODE_SIGN_IDENTITY=-", "CODE_SIGN_STYLE=Manual", "DEVELOPMENT_TEAM=", "PROVISIONING_PROFILE_SPECIFIER="]


class Problem(Exception):
    pass


class BackendProblem(Problem):
    pass


def backend_environment(text):
    """The lines of OURO_BACKEND_ENV as a dict. A bad line is named by its number, never printed: it may be a secret."""
    out = {}
    for number, line in enumerate((text or "").splitlines(), 1):
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        name, eq, value = line.partition("=")
        if not eq or not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", name.strip()):
            raise Problem(f"OURO_BACKEND_ENV line {number} is not NAME=value (write a key's line breaks as \\n)")
        out[name.strip()] = value
    return out


def verdict(summary):
    """What a phone's `xcresulttool get test-results summary` says: None when every test ran and passed, or why not."""
    if summary is None:
        return "left no result, so its test never ran"
    passed, failed, skipped = (int(summary.get(k) or 0) for k in ("passedTests", "failedTests", "skippedTests"))
    if failed:
        first = next((f.get("failureText", "") for f in summary.get("testFailures") or []), "")
        return f"failed: {first}" if first else "failed"
    if skipped:
        return "was skipped, so nothing was checked"
    if not passed:
        return "ran no test: check the name"
    return None


def read_summary(bundle):
    if not bundle.exists():
        return None
    out = subprocess.run(["xcrun", "xcresulttool", "get", "test-results", "summary", "--path", str(bundle)],
                         capture_output=True, text=True, timeout=180)
    try:
        return json.loads(out.stdout) if out.returncode == 0 else None
    except ValueError:
        return None


STARTED = []
# A signal that lands after a command starts and before it is in STARTED would leave that command running, so `launch`
# holds signals for that moment: `starting` says it is on, and `signal` keeps the one that came.
HELD = {"starting": False, "signal": None}


def launch(command, log, env=None, cwd=None):
    """Starts a command in a process group of its own, and remembers it, so `stop_all` can end it and its children."""
    HELD["starting"] = True
    try:
        process = subprocess.Popen(command, env=env, cwd=cwd, stdout=open(log, "wb"), stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL,
                                   start_new_session=True)
        STARTED.append(process)
    finally:
        HELD["starting"] = False
    if HELD["signal"]:
        raise SystemExit(128 + HELD["signal"])
    return process


def stop(process, grace=10):
    """Ends a process and everything in its group: asked first, then killed. A group outlives its first process, so the
    kill is sent even when that one has ended."""
    if process not in STARTED:
        return
    STARTED.remove(process)
    for sign in (signal.SIGTERM, signal.SIGKILL):
        try:
            os.killpg(process.pid, sign)
            process.wait(grace)
        except (ProcessLookupError, PermissionError):
            pass
        except subprocess.TimeoutExpired:
            pass


def stop_all():
    for process in list(STARTED):
        stop(process)


def leftovers(udids, listing=None):
    """Pids of any xcodebuild or simctl still naming one of our simulators, such as a `simctl diagnose` in its own group."""
    if listing is None:
        listing = subprocess.run(["ps", "-axww", "-o", "pid=,command="], capture_output=True, text=True).stdout
    found = []
    for line in listing.splitlines():
        pid, _, command = line.strip().partition(" ")
        tool = os.path.basename(command.split(" ", 1)[0])
        if tool in ("xcodebuild", "simctl", "xcrun") and any(udid in command for udid in udids):
            found.append(int(pid))
    return found


def clean_up(udids, clear=lambda *a: sim.quietly(*a)):
    """Ends every process the walk started, then deletes its two simulators. A second Ctrl-C doesn't cut it short."""
    for sign in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(sign, signal.SIG_IGN)
    stop_all()
    for pid in leftovers(udids):
        try:
            os.kill(pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
    for udid in udids:
        clear("shutdown", udid)
        clear("delete", udid)


def end_on_signals():
    """Makes an interrupt or a termination leave through `finally`, even for a run started in the background."""
    def leave(number, _):
        if HELD["starting"]:
            HELD["signal"] = number
            return
        raise SystemExit(128 + number)
    for sign in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(sign, leave)


BACKEND = {"process": None}


def pause(seconds):
    """Every wait after the backend is up goes through here, so a backend that ends stops the walk straight away."""
    process = BACKEND["process"]
    if process and process.poll() is not None:
        raise BackendProblem(f"the backend stopped with exit code {process.returncode} during the walk")
    time.sleep(seconds)


def waiting(load=lambda: os.getloadavg()[0], clock=time.monotonic, nap=pause):
    """How many threads want a core right now, over about 15 s. The 1-minute load can't say: it is an average that fades, so
    after a load of 400 it reads over 30 for more than 2 minutes on an idle Mac. macOS updates it every 5 s as
    load = load * k + threads * (1 - k), with k = e^(-5/60), so two readings give the threads between them. A Mac that sleeps
    seconds past an update before the first reading can still miscount the updates by one, so settle() asks twice."""
    k, first, start = math.exp(-5 / 60), load(), clock()
    while load() == first and clock() - start < 6:
        nap(0.25)  # up to the next update, so the time between the readings is whole updates
    first, start = load(), clock()
    nap(15.5)
    faded = k ** int((clock() - start) // 5)  # whole updates only: a late wake-up at 18 s has still seen 3
    return max(0.0, (load() - first * faded) / (1 - faded))


def settle(when, load=None, clock=time.monotonic, nap=pause, alone=None, limit=None):
    """Waits until the Mac is quiet enough to add to. Going on regardless slows every session on it, and the test runners then
    time out before any test runs. A shared Mac goes by its 1-minute load, which also covers what others did a moment ago. A
    hosted runner goes by the threads waiting now, low twice in a row, since one count can catch a lull: 26, then 114 and 229
    (run 51297938291). Nobody else is slowed there, so it goes on after a while.
    Returns the number it went on at."""
    alone = sim.alone_on_this_mac() if alone is None else alone
    limit = (HOSTED_SETTLE_LIMIT if alone else SETTLE_LIMIT) if limit is None else limit
    load = load or (waiting if alone else lambda: os.getloadavg()[0])
    most, start, first = SETTLED_LOAD_PER_CORE * (os.cpu_count() or 1), clock(), load()
    now, needed = first, 2 if alone else 1
    low = int(now < most)
    while low < needed and clock() - start < limit:
        nap(5)
        now = load()
        low = low + 1 if now < most else 0
    print(f"{'Threads waiting' if alone else 'Load'} {when}: {first:.0f}, then {now:.0f} after {clock() - start:.0f} s (settled is under {most})", flush=True)
    if now >= most and not alone:
        raise Problem(f"this Mac is too busy {when}: its 1-minute load is {now:.0f}, and stayed at {most} or more for "
                      f"{limit:.0f} s. No test ran. Try again when it is quiet")
    return now


def overloaded(now, cores=None):
    """What a walk's result says when its tests started on a hosted runner this busy. None when it wasn't: any other Mac this
    busy stopped the walk."""
    cores = cores or os.cpu_count() or 1
    if now < SETTLED_LOAD_PER_CORE * cores:
        return None
    return f"the tests started on an overloaded Mac: {now:.0f} threads were waiting for its {cores} cores"


def boot(udid, command, log):
    """Boots one simulator and waits for it: the exit code, or None when it wasn't ready in time, and what the command said."""
    if not command:
        sim.boot(udid)
        return sim.wait_boot(udid, BOOT_LIMIT, nap=pause), ""
    process, end = launch([command, udid], log), time.monotonic() + BOOT_LIMIT
    while process.poll() is None and time.monotonic() < end:
        pause(0.2)
    code = process.poll()
    stop(process)
    return code, " ".join(log.read_text(errors="replace").split())[-600:]


def boot_phone(phone, name, udids, command, log, patience, clock=time.monotonic, nap=pause):
    """One phone, ready to use. One that failed or hung is replaced once, as ci-simulator does (spoonjoy-apple#218). A boot
    command that says "not now" is asked again for `patience` seconds. Fills `udids` first, so whatever exists gets deleted."""
    for last in (False, True):
        udids[phone] = sim.create(name)
        end = clock() + patience
        code, said = boot(udids[phone], command, log)
        while command and code == NOT_NOW:
            if clock() + NOT_NOW_PAUSE > end:
                raise Problem(f"the boot command would not boot phone {phone} now: {said} No test ran. Try again later")
            nap(NOT_NOW_PAUSE)
            settle(f"to try phone {phone} again", limit=max(0, end - clock()))
            code, said = boot(udids[phone], command, log)
        if code == 0:
            return
        why = f"no boot within {BOOT_LIMIT} s" if code is None else f"its boot exited {code}"
        why += f" ({said})" if said else ""
        if last:
            raise Problem(f"phone {phone} did not boot, on two simulators: {why}. No app code ran.")
        print(f"::warning title=Infrastructure retry::Phone {phone}: {why}. Booting a fresh one.", flush=True)
        sim.quietly("shutdown", udids[phone])
        sim.quietly("delete", udids[phone])
        patience = SETTLE_LIMIT  # the failed boot has just raised the load


def ask(udid, *what, limit=120):
    """A command inside the simulator: its output, or None when it failed or gave no answer in time."""
    try:
        done = subprocess.run(["xcrun", "simctl", "spawn", udid, *what], capture_output=True, text=True, timeout=limit, stdin=subprocess.DEVNULL)
    except subprocess.TimeoutExpired:
        return None
    return done.stdout if done.returncode == 0 else None


def job_files(udid):
    """{job: its launchd file in this simulator's iOS}. PosterBoard, for one, has none."""
    files = {}
    try:
        root = sim.simctl("getenv", udid, "IPHONE_SIMULATOR_ROOT").stdout.strip()
    except subprocess.TimeoutExpired:
        root = ""
    for kind in ("LaunchDaemons", "LaunchAgents") if root else ():
        for path in sorted(Path(root, "System/Library", kind).glob("*.plist")):
            try:
                files[plistlib.loads(path.read_bytes()).get("Label")] = str(path)
            except Exception:
                continue  # one unreadable file is one job left running
    return files


def quiet(phone, udid, keep=(), ask=ask, files=job_files, clock=time.monotonic):
    """Removes a new simulator's first-boot jobs and push daemon, on a hosted runner only: nobody else uses that Mac, it is
    thrown away, and `--push` never runs there.
    `simctl boot --disabledJob` is accepted and does nothing. One bootout takes every job with a file at once, where removing
    them one by one takes seconds each. Its exit code says nothing (113 with every job gone), so launchd's own list decides.
    A job that stays costs time, not the walk."""
    start, wanted, known = clock(), [job for job in [PUSH_DAEMON, *FIRST_BOOT_JOBS] if job not in keep], files(udid)

    def running():
        listed = ask(udid, "launchctl", "list")
        return None if listed is None else {line.split("\t")[-1] for line in listed.splitlines()} & set(wanted)

    before = running()
    paths = [known[job] for job in wanted if job in known]
    if paths:
        ask(udid, "launchctl", "bootout", "system", *paths)
    left = running()
    for job in sorted(left if left is not None else [job for job in wanted if job not in known]):
        ask(udid, "launchctl", "remove", job, limit=30)
    left = running() if left is None or left else left
    said = "launchd gave no list, so nobody knows which jobs run" if left is None else f"still running: {', '.join(sorted(left)) or 'none'}"
    if PUSH_DAEMON in keep:
        daemon = "kept"
    elif left is None or before is None:
        daemon = "unknown, since launchd gave no list"
    else:
        daemon = "still running" if PUSH_DAEMON in left else "removed" if PUSH_DAEMON in before else "not found, so not removed"
    print(f"Phone {phone}: removed first-boot jobs in {clock() - start:.0f} s; {said}; push daemon: {daemon}", flush=True)


def boot_one_by_one(names, udids, command=None, out=None, clock=time.monotonic, keep=(), alone=None):
    """Returns how busy the Mac is when the tests start. A hosted runner is asked once, after the last phone: waiting before
    phone B too made no walk quicker or steadier (run 51297938291, #388)."""
    alone = sim.alone_on_this_mac() if alone is None else alone
    now = 0 if alone else settle("to boot a simulator")
    patience = 0
    for phone in names:
        began = clock()
        boot_phone(phone, names[phone], udids, command, out and out / f"boot-{phone}.log", patience)
        ready = clock()
        print(f"Phone {phone}: booted in {ready - began:.0f} s", flush=True)
        if alone:
            quiet(phone, udids[phone], keep)
        if not alone or phone == list(names)[-1]:
            now = settle(f"after booting phone {phone}")
        patience = max(0, SETTLE_LIMIT - (clock() - ready))
    return now


def check_ios(udids, least):
    """Says which iOS each phone runs, and stops the walk when one is older than --min-ios: ci-simulator takes the newest the
    Mac has for this Xcode, which after an image change can be last year's."""
    try:
        listed = json.loads(sim.simctl("list", "devices", "-j", timeout=sim.LIST_LIMIT).stdout)["devices"]
    except (subprocess.TimeoutExpired, ValueError, KeyError, TypeError):
        listed = {}  # no answer: unknown, which stops only a walk that asked for an iOS
    for phone, udid in udids.items():
        runtime = next((name for name, devices in listed.items() if any(device["udid"] == udid for device in devices)), "")
        found = re.search(r"\.iOS-(\d+(?:-\d+)*)$", runtime)
        ios = found.group(1).replace("-", ".") if found else None
        print(f"Phone {phone}: iOS {ios or 'unknown'}", flush=True)
        if least and (not ios or sim.version(ios) < sim.version(least)):
            raise Problem(f"phone {phone} runs iOS {ios or 'unknown'}, and this walk needs {least} or later. No test ran")


def check_still_up(udids):
    """xcodebuild boots a simulator that is down by itself, which would go around the boot command."""
    listed = json.loads(sim.simctl("list", "devices", "-j").stdout)["devices"]
    up = {device["udid"] for devices in listed.values() for device in devices if device["state"] == "Booted"}
    for phone, udid in udids.items():
        if udid not in up:
            raise Problem(f"phone {phone} shut down after it booted. No test ran")


def build(args, out, derived):
    log = out / "build.log"
    command = ["xcodebuild", "build-for-testing", *container(args), "-scheme", args.scheme, "-configuration", args.configuration,
               "-destination", "generic/platform=iOS Simulator", "-derivedDataPath", str(derived), *SIGN_LOCALLY, *args.build_argument]
    process = launch(command, log)
    code = process.wait()
    stop(process)
    if code:
        lines = log.read_text(errors="replace").splitlines()
        print("\n".join(list(dict.fromkeys(l for l in lines if "error:" in l))[:40] or lines[-60:]))
        raise Problem(f"the build failed (xcodebuild exited {code}); see {log}")
    runs = sorted((derived / "Build/Products").glob("*.xctestrun"))
    if len(runs) != 1:
        raise Problem(f"the build left {len(runs)} .xctestrun files, not 1: give a scheme with one test plan")
    return runs[0]


def container(args):
    return ["-project", args.project] if args.project else ["-workspace", args.workspace]


def check_push_entitlement(derived):
    """A simulator app's entitlements are in its binary's __entitlements section; without aps-environment, no token."""
    apps = [a for a in (derived / "Build/Products").glob("*-iphonesimulator/*.app") if not a.name.endswith("-Runner.app")]
    for app in apps:
        for binary in app.iterdir():
            if binary.is_file() and (binary.name == app.stem or binary.suffix == ".dylib") and b"<key>aps-environment</key>" in binary.read_bytes():
                return
    raise Problem("the built app has no aps-environment entitlement, so APNs will give it no token. Set CODE_SIGN_ENTITLEMENTS "
                  f"on the app target, and don't pass CODE_SIGNING_ALLOWED=NO. Looked in: {', '.join(a.name for a in apps) or 'no app'}")


def is_virtual():
    out = subprocess.run(["sysctl", "-n", "kern.hv_vmm_present"], capture_output=True, text=True)
    return out.stdout.strip() == "1"


def check_push_host(virtual, environ):
    if environ.get("GITHUB_ACTIONS"):
        raise Problem("--push never runs in GitHub Actions. Run it by hand on a physical Mac, on a commit you have read")
    if virtual:
        raise Problem("this Mac is a virtual machine, so its simulators can get no push token from APNs (\"Could not get "
                      "certificate from simulator\"). Run the walk with --push on a physical Mac, or without --push here")


def status_target(git=lambda *a: subprocess.run(["git", *a], capture_output=True, text=True, check=True).stdout.strip()):
    """The commit a status goes on. A result from edited files says nothing about the commit, so those are refused."""
    try:
        if git("status", "--porcelain"):
            raise Problem("--status needs a clean checkout: the result would be put on a commit that isn't what ran")
        return git("rev-parse", "HEAD")
    except subprocess.CalledProcessError as e:
        raise Problem(f"--status needs a git checkout: {e.stderr.strip()}")


def pushes_seen(folder, script=False):
    """The pushes OuroPhone.waitForPush found, one file each: what proves a push came, rather than that one was asked for.
    A script is no phone, so nothing it writes counts."""
    return sorted(p.name for p in folder.glob("A.*.push" if script else "*.push"))


def status_words(push, passed, script=False):
    context = ("One phone, " if script else "Two phones, ") + ("real pushes" if push else "no pushes")
    if not passed:
        return context, "The walk failed"
    who = "Phone A and the script playing phone B passed" if script else "Both phones passed"
    return context, f"{who}, and a real push arrived" if push else f"{who}. No push was checked"


def post_status(commit, push, passed, script=False):
    context, description = status_words(push, passed, script)
    out = subprocess.run(["gh", "api", f"repos/{{owner}}/{{repo}}/statuses/{commit}", "-f", f"state={'success' if passed else 'failure'}",
                          "-f", f"context={context}", "-f", f"description={description}"],
                         capture_output=True, text=True)
    if out.returncode:
        raise Problem(f"could not put the result on {commit}: {out.stderr.strip()}")


def free_ports():
    """Two ports nothing is using, by the names the backend and the tests read. Both are held until both are picked."""
    with socket.socket() as one, socket.socket() as two:
        for each in (one, two):
            each.bind(("127.0.0.1", 0))
        return {"OURO_BACKEND_PORT": str(one.getsockname()[1]), "OURO_BACKEND_PORT_2": str(two.getsockname()[1])}


def answers(url):
    try:
        with urllib.request.urlopen(url, timeout=5):
            return True
    except urllib.error.HTTPError as e:
        return e.code < 500
    except OSError:
        return False


def start_backend(command, url, env, log):
    """The backend in its own process group, once it answers `url` with anything but a server error."""
    if url and answers(url):
        raise Problem(f"something already answers {url}, so the tests would talk to it and not to this walk's backend. "
                      "Use $OURO_BACKEND_PORT, or stop it")
    process = launch(["bash", "-eo", "pipefail", "-c", command], log, env)
    end = time.monotonic() + BACKEND_LIMIT
    while url and not answers(url):
        if process.poll() is not None:
            stop(process)
            raise BackendProblem(f"the backend stopped with exit code {process.returncode} before it answered {url}")
        if time.monotonic() > end:
            stop(process)
            raise BackendProblem(f"the backend did not answer {url} within {BACKEND_LIMIT} s")
        time.sleep(1)
    return process


def scrub(log, secrets):
    """Takes the secrets' values out of the backend's log: GitHub masks a run's log, but not an uploaded file."""
    if not log.exists():
        return
    data = log.read_bytes()
    for value in secrets.values():
        # A key is also looked for a line at a time, since a backend may print it with its line breaks.
        for part in {value, *value.replace("\\n", "\n").splitlines()}:
            if len(part) >= 8:
                data = data.replace(part.encode(), b"***")
    log.write_bytes(data)


def test_started(log):
    """Whether xcodebuild says the test itself is running, which can be minutes after xcodebuild starts."""
    return log.exists() and re.search(rb"^Test Case '.*' started", log.read_bytes(), re.M) is not None


def apps_built(derived):
    """The process names of the apps the build made, leaving out the test runners."""
    names = []
    for app in sorted(Path(derived).glob("Build/Products/*-iphonesimulator/*.app")):
        if not app.name.endswith("-Runner.app"):
            try:
                names.append(plistlib.loads((app / "Info.plist").read_bytes())["CFBundleExecutable"])
            except (OSError, ValueError, KeyError, plistlib.InvalidFileException):
                names.append(app.stem)
    return names


def save_simulator_logs(udids, out, seconds, apps, limit=LOG_LIMIT):
    """What the push services and the app logged while the tests ran, one file a phone, so a push APNs took and no phone
    showed can be explained. They can hold device tokens: only this user can read them, and nothing prints or uploads them."""
    folder = out / "private"
    folder.mkdir(mode=0o700, exist_ok=True)
    which = " OR ".join(f"process == {json.dumps(name)}" for name in (*PUSH_PROCESSES, *apps))
    started = {}
    for phone, udid in udids.items():
        log = folder / f"{phone}-simulator.log"
        log.touch(mode=0o600)
        started[phone] = launch(["xcrun", "simctl", "spawn", udid, "log", "show", "--last", f"{int(seconds // 60) + 1}m", "--info", "--style", "compact",
                                 "--predicate", which], log)
    end = time.monotonic() + limit
    for phone, process in started.items():
        while process.poll() is None and time.monotonic() < end:
            time.sleep(0.5)
        code = process.poll()
        stop(process)
        how = "cut off at its time limit" if code is None else "saved" if code == 0 else f"incomplete: log show exited {code}"
        print(f"Phone {phone}'s simulator log, {how}: {folder / f'{phone}-simulator.log'}. It can hold device tokens, so keep it private.", flush=True)


def run_phones(commands, folder, limit, script=None, clock=time.monotonic, nap=pause):
    """Runs both phones' commands at once. `<phone>.ended` tells the other phone not to wait for a signal that can't come.
    `script`, a (command, env, log, cwd), is phone B: it starts once phone A's test does, and either one failing stops the other."""
    running, codes = {}, {}

    def ended(phone, code):
        codes[phone] = code
        (folder / f"{phone}.ended").write_text("")

    for phone, (command, env, log) in commands.items():
        running[phone] = launch(command, log, env)
    end, waiting = clock() + limit, script
    while running:
        if waiting and test_started(commands["A"][2]):
            command, env, log, cwd = waiting
            running["B"], waiting = launch(command, log, env, cwd), None
        for phone, process in list(running.items()):
            if phone not in running:
                continue
            code = process.poll()
            if code is None and clock() <= end:
                continue
            stop(process)
            del running[phone]
            ended(phone, code)
            if script and code != 0:
                for other, still in list(running.items()):
                    stop(still)
                    del running[other]
                    ended(other, STOPPED)
        nap(0.5)
    if waiting:
        ended("B", NEVER)
    return codes


def machines_failure(codes, out):
    """Why the walk failed, when that was the runner's doing and not the app's: scripts/ci-ui-infra.sh says which failures are.
    A phone whose only failure is that the other one ended says nothing either way. None for any other failure."""
    cause = None
    for phone, code in codes.items():
        failures = [line for line in (out / f"{phone}.log").read_text(errors="replace").splitlines() if ": error: -[" in line]
        if code == 0 or failures and all("The other phone's test ended without posting" in line for line in failures):
            continue
        asked = subprocess.run(["sh", str(HERE / "ci-ui-infra.sh"), str(out / f"{phone}.log"), str(out / f"{phone}.xcresult")], capture_output=True, text=True)
        if code is None or asked.returncode:
            return None
        cause = f"phone {phone}: {asked.stdout.strip()}"
    return cause


def set_aside(out):
    """Moves the first go's results to first-go/, so the second go starts in an empty folder of its own."""
    first = out.with_name(out.name + "-first-go")
    out.rename(first)
    for built in (first / "build", *first.glob("derived-*")):
        shutil.rmtree(built, ignore_errors=True)
    out.mkdir()
    first.rename(out / "first-go")


def walk(args, secrets, second_go=False):
    """The walk's exit code, or None when only a hosted runner failed and it should walk again."""
    out = Path(args.out).resolve()
    if out.exists() and any(there.name != "first-go" or not second_go for there in out.iterdir()):
        raise Problem(f"{out} already has files in it: give --out a new folder, so old results can't pass for new ones")
    if args.push:
        check_push_host(is_virtual(), os.environ)
    if args.boot_command and not shutil.which(args.boot_command):
        raise Problem(f"the boot command {args.boot_command} is not a program this can run")
    commit = status_target() if args.status else None
    folder = out / "phones"
    (folder / "shots").mkdir(parents=True)
    derived = Path(args.derived_data).resolve() if args.derived_data else out / "build"
    names = {phone: f"two-phones-{phone}-{os.getpid()}" for phone in (PHONES[:1] if args.b_command else PHONES)}
    udids = {}
    end_on_signals()
    try:
        began = time.monotonic()
        xctestrun = build(args, out, derived)
        print(f"Built the app and its tests in {time.monotonic() - began:.0f} s", flush=True)
        if args.push:
            check_push_entitlement(derived)
        ports = free_ports()
        # Before the phones: a new simulator keeps the Mac busy for minutes, and a backend is slow to start then.
        if args.backend:
            BACKEND["process"] = start_backend(args.backend, string.Template(args.backend_url).safe_substitute(ports),
                                               {**os.environ, **secrets, **ports}, out / "backend.log")
        load = boot_one_by_one(names, udids, args.boot_command, out, keep=args.keep_job)
        check_ios(udids, args.min_ios)
        if args.boot_command:
            check_still_up(udids)
        commands = {}
        for phone, test in zip(names, (args.a, args.b)):
            env = {**os.environ, "TEST_RUNNER_OURO_PHONE": phone, "TEST_RUNNER_OURO_PHONES_DIR": str(folder),
                   "TEST_RUNNER_OURO_PHONES_PUSH": "1" if args.push else "0", **{f"TEST_RUNNER_{name}": port for name, port in ports.items()}}
            for pair in args.test_environment:
                name, _, value = pair.partition("=")
                env[f"TEST_RUNNER_{name}"] = value
            commands[phone] = (["xcodebuild", "test-without-building", "-xctestrun", str(xctestrun), "-destination", f"id={udids[phone]}",
                                # A busy Mac lists its simulators late, and xcodebuild otherwise gives up on one that is booted.
                                "-destination-timeout", "300", f"-only-testing:{test}", "-parallel-testing-enabled", "NO", "-derivedDataPath", str(out / f"derived-{phone}"),
                                "-resultBundlePath", str(out / f"{phone}.xcresult")], env, out / f"{phone}.log")
        script = None
        if args.b_command:
            script = (["bash", "-eo", "pipefail", "-c", args.b_command], {**os.environ, **ports, "OURO_PHONE": "B", "OURO_PHONES_DIR": str(folder)},
                      out / "B.log", Path(args.project or args.workspace).resolve().parent)
        began = time.monotonic()
        codes = run_phones(commands, folder, args.limit, script)
        cause = None if second_go or not sim.alone_on_this_mac() else machines_failure(codes, out)
        if cause:
            print(f"::warning title=Infrastructure retry::The runner failed, not the app ({cause}). Walking once more on new phones.", flush=True)
            return None
        status = report(codes, {phone: read_summary(out / f"{phone}.xcresult") for phone in names}, (args.a, args.b or args.b_command), args.push,
                        pushes_seen(folder, bool(script)), bool(script), overloaded(load))
        if commit:
            post_status(commit, args.push, status == 0, bool(script))
        if args.push and status:
            save_simulator_logs(udids, out, time.monotonic() - began, apps_built(derived))
        return status
    except BackendProblem:
        stop_all()
        scrub(out / "backend.log", secrets)
        print("The end of the backend's log:", *(out / "backend.log").read_text(errors="replace").splitlines()[-40:], sep="\n", flush=True)
        raise
    finally:
        BACKEND["process"] = None
        clean_up(list(udids.values()))
        scrub(out / "backend.log", secrets)


def report(codes, summaries, tests, push, seen=(), script=False, busy=None):
    """0 when both phones passed. Says how each did, in the log and the job's summary."""
    status, lines, title = 0, [], "One-phone walk" if script else "Two-phone walk"
    for phone, test in zip(PHONES, tests):
        code, scripted = codes.get(phone), script and phone == "B"
        problem = None if scripted else verdict(summaries[phone])
        if code == STOPPED:
            problem = "was stopped, because the other one failed"
        elif code == NEVER:
            problem = "never started, because phone A's test didn't"
        elif code is None:
            problem = "ran out of time" + (f"; it {problem}" if problem else "")
        elif code != 0 and not problem:
            problem = f"exited {code}; see {phone}.log" if scripted else f"passed, but xcodebuild exited {code}"
        name = "Phone B, played by a script" if scripted else f"Phone {phone}"
        if problem:
            status = 1
            print(f"::error title={title}::{name} ({test}) {problem}".replace("\n", " "))
        lines.append(f"- {name}, `{test}`: {problem or 'passed'}")
    if push and status == 0 and not seen:
        status = 1
        print(f"::error title={title}::{'Phone A never' if script else 'Neither phone'} saw a push, so the push steps were skipped")
    if push:
        lines.append(f"- Pushes: {len(seen)} real, from APNs" if status == 0 else "- Pushes: **not proven**, since the walk failed")
    else:
        lines.append("- Pushes: **not checked**. They need a physical Mac: run this walk there with `--push`")
        print(f"::warning title={title}::No push was checked: this walk ran without --push, which needs a physical Mac")
    if busy:
        lines.append(f"- **Overloaded**: {busy}" + (". Look at that before the app: slow taps and launches can fail a walk" if status else ""))
        if status:
            print(f"::error title={title}, overloaded::{busy}. That alone can fail a walk".replace("\n", " "))
    if script:
        lines.append("- This was **one phone and a script**, not a two-phone walk: phone B's screens were not used")
    text = "\n".join([f"### {title}", "", *lines, ""])
    print(text)
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as f:
            f.write(text + "\n")
    return status


def parse(argv):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("command", choices=["run"])
    which = p.add_mutually_exclusive_group(required=True)
    which.add_argument("--project")
    which.add_argument("--workspace")
    p.add_argument("--scheme", required=True)
    p.add_argument("--configuration", default="Debug")
    p.add_argument("--a", required=True, help="phone A's test: Target/Class/test")
    second = p.add_mutually_exclusive_group(required=True)
    second.add_argument("--b", help="phone B's test: Target/Class/test")
    second.add_argument("--b-command", help="a program that plays phone B through the backend, so only one simulator runs")
    p.add_argument("--out", required=True)
    p.add_argument("--derived-data", default="")
    p.add_argument("--backend", default="")
    p.add_argument("--backend-url", default="")
    p.add_argument("--push", action="store_true", help="wait for real pushes; a physical Mac only")
    p.add_argument("--status", action="store_true", help="put the result on the commit, on GitHub")
    p.add_argument("--build-argument", action="append", default=[])
    p.add_argument("--test-environment", action="append", default=[], metavar="NAME=value")
    p.add_argument("--boot-command", default=os.environ.get("OURO_SIM_BOOT"), help="a program that boots the simulator whose UDID it is given")
    p.add_argument("--min-ios", metavar="27.0", help="the oldest iOS the simulators may run; an older one stops the walk")
    p.add_argument("--keep-job", action="append", default=[], metavar="com.apple.name", help="a first-boot job the app needs, which a hosted runner would remove")
    p.add_argument("--limit", type=int, default=1500, help="seconds both tests have, from their start")
    return p.parse_args(argv)


def main(argv):
    if argv == ["--selftest"]:
        return selftest()
    try:
        args = parse(argv)
        # The backend's secrets go to the backend alone, so they leave this process's own environment first.
        secrets = backend_environment(os.environ.pop("OURO_BACKEND_ENV", ""))
        status = walk(args, secrets)
        if status is None:
            set_aside(Path(args.out).resolve())
            status = walk(args, secrets, second_go=True)
        return status
    except Problem as e:
        print(f"::error title=Two-phone walk::{e}")
        return 1


# Runs a real walk() against a stand-in xcodebuild that starts a child and ignores SIGTERM, as a busy one does, and says
# what was still alive when the first simulator was deleted.
STAND_IN = """#!/bin/bash
trap '' TERM
sleep 300 & echo $! >> "$PIDS"; echo $$ >> "$PIDS"
case "$*" in *build-for-testing*) if [ "$STAGE" != build ] && [ "$STAGE" != starting ]; then
  mkdir -p "$DERIVED/Build/Products"; touch "$DERIVED/Build/Products/x.xctestrun"; kill -9 $!; exit 0; fi;; esac
echo ready >> "$PIDS.ready"
if [ "$STAGE" = fail ]; then exit 1; fi
wait
"""
DRIVER = """
import importlib.util, os, sys
spec = importlib.util.spec_from_file_location("walk", sys.argv[1]); walk = importlib.util.module_from_spec(spec); spec.loader.exec_module(walk)
def alive(pid):
    state = walk.subprocess.run(["ps", "-o", "stat=", "-p", pid], capture_output=True, text=True).stdout.strip()
    return bool(state) and not state.startswith("Z")
def quietly(*what):
    pids = open(os.environ["PIDS"]).read().split()
    print(what[0], what[1], "alive:", [p for p in pids if alive(p)], flush=True)
walk.sim.quietly = quietly
walk.boot_phone = lambda phone, name, udids, *a: udids.update({phone: "udid-" + phone.lower()})
walk.settle = lambda when: 0.0
walk.quiet = lambda *a: None
walk.check_ios = lambda *a: None
if os.environ["STAGE"] == "backend":
    # The backend ends while phone A boots.
    walk.boot_phone = lambda phone, name, udids, *a: (udids.update(A="udid-a"), [walk.pause(0.1) for _ in range(600)])
if os.environ["STAGE"] == "starting":
    # The signal lands once the command is up and before the runner has it on its list.
    popen = walk.subprocess.Popen
    def slow(command, **k):
        process = popen(command, **k)
        if command[0] == "xcodebuild":
            while not os.path.exists(os.environ["PIDS"] + ".ready"):
                walk.time.sleep(0.05)
            os.kill(os.getpid(), walk.signal.SIGTERM)
            walk.time.sleep(0.2)
        return process
    walk.subprocess.Popen = slow
sys.exit(walk.main(sys.argv[2:]))
"""


def check_nothing_outlives_the_walk(folder):
    for stage, sign in (("starting", signal.SIGTERM), ("build", signal.SIGINT), ("test", signal.SIGINT), ("test", signal.SIGTERM), ("fail", None)):
        here = folder / f"{stage}-{sign}"
        (here / "bin").mkdir(parents=True)
        (here / "bin/xcodebuild").write_text(STAND_IN)
        (here / "bin/xcodebuild").chmod(0o755)
        (here / "pids").write_text("")
        env = {**os.environ, "PATH": f"{here / 'bin'}:{os.environ['PATH']}", "PIDS": str(here / "pids"), "STAGE": stage, "DERIVED": str(here / "dd")}
        backend = f'sleep 300 & echo $! >> {shlex.quote(str(here / "pids"))}; echo $$ >> {shlex.quote(str(here / "pids"))}; wait'
        process = subprocess.Popen([sys.executable, "-I", "-c", DRIVER, str(Path(__file__).resolve()), "run", "--project", "p", "--scheme", "s", "--a", "a",
                                    "--b", "b", "--out", str(here / "out"), "--derived-data", str(here / "dd"), "--backend", backend],
                                   env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        ready, end = here / "pids.ready", time.monotonic() + 60
        wanted = 1 if stage in ("build", "starting") else 2
        while sign and stage != "starting" and not (ready.exists() and len(ready.read_text().split()) >= wanted) and time.monotonic() < end:
            time.sleep(0.1)
        if sign and stage != "starting":
            process.send_signal(sign)
        said = process.communicate(timeout=120)[0]
        assert process.returncode == (128 + sign if sign else 1), (stage, process.returncode, said)
        cleared = [line for line in said.splitlines() if "alive:" in line]
        booted = [] if stage in ("build", "starting") else ["shutdown udid-a", "delete udid-a", "shutdown udid-b", "delete udid-b"]
        assert [line.split(" alive:")[0] for line in cleared] == booted, (stage, said)
        for pid in (here / "pids").read_text().split():
            state = subprocess.run(["ps", "-o", "stat=", "-p", pid], capture_output=True, text=True).stdout.strip()
            assert not state or state.startswith("Z"), (stage, sign, "still running", pid)
        assert all(line.endswith("alive: []") for line in cleared), (stage, sign, said)
        assert len((here / "pids").read_text().split()) >= wanted * 2, "the stand-ins did start"


def check_a_dead_backend_stops_the_walk(folder):
    (folder / "bin").mkdir(parents=True)
    (folder / "bin/xcodebuild").write_text(STAND_IN)
    (folder / "bin/xcodebuild").chmod(0o755)
    env = {**os.environ, "PATH": f"{folder / 'bin'}:{os.environ['PATH']}", "PIDS": str(folder / "pids"), "STAGE": "backend", "DERIVED": str(folder / "dd"),
           "OURO_BACKEND_ENV": "KEY=a-made-up-secret"}
    done = subprocess.run([sys.executable, "-I", "-c", DRIVER, str(Path(__file__).resolve()), "run", "--project", "p", "--scheme", "s", "--a", "a", "--b", "b",
                           "--out", str(folder / "out"), "--derived-data", str(folder / "dd"), "--backend", 'sleep 2; echo "it broke: $KEY"; exit 3'],
                          env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=50)
    assert done.returncode == 1 and "stopped with exit code 3" in done.stdout, done.stdout
    assert "it broke: ***" in done.stdout and "a-made-up-secret" not in done.stdout, "its log is shown, without secrets"
    assert "delete udid-a" in done.stdout and not (folder / "out/A.log").exists(), "the simulators go, and no test started"


def check_order(folder):
    """Build, then the backend, then a phone at a time, then the tests: a backend started beside a new simulator was too slow to answer."""
    did, busy, names = [], [], ("build", "start_backend", "settle", "boot_phone", "check_ios", "run_phones", "report", "clean_up", "end_on_signals")
    real = {name: globals()[name] for name in names}

    def note(name, result=None):
        return lambda *a, **k: (did.append(name), result)[1]

    globals().update({name: note(name) for name in names}, settle=note("settle", 99999), report=lambda *a: (did.append("report"), busy.append(a[-1]), 0)[2],
                     boot_phone=lambda phone, name, udids, *a: (did.append("boot " + phone), udids.update({phone: phone})))
    try:
        assert main(["run", "--project", "p", "--scheme", "s", "--a", "a", "--b", "b", "--out", str(folder), "--backend", "serve"]) == 0
    finally:
        globals().update(real)
    assert did == ["end_on_signals", "build", "start_backend", "settle", "boot A", "settle", "boot B", "settle",
                   "check_ios", "run_phones", "report", "clean_up"], did
    assert "99999" in busy[0], "the result has to know how busy the Mac was when the tests started"


def check_a_script_as_phone_b(folder):
    """run_phones with a stand-in for phone A's xcodebuild, then a whole walk() with everything but the script made up."""
    ok, started = {"passedTests": 1, "failedTests": 0, "skippedTests": 0}, "echo \"Test Case '-[T t]' started.\""
    signals = 'until [ -f "$OURO_PHONES_DIR/%s.%s.signal" ]; do sleep 0.1; done'
    # Each leaves a child that ignores being asked to stop, and records it.
    child = "bash -c 'trap \"\" TERM; exec sleep 300' & echo $! >> \"$OURO_PHONES_DIR/pids\"; "

    def ran(name, a, b, limit=60):
        here = folder / name
        here.mkdir(parents=True)
        env = {**os.environ, "OURO_PHONES_DIR": str(here)}
        codes = run_phones({"A": (["bash", "-c", child + a], env, here / "A.log")}, here, limit, (["bash", "-c", child + b], env, here / "B.log", here))
        for pid in (here / "pids").read_text().split():
            state = subprocess.run(["ps", "-o", "stat=", "-p", pid], capture_output=True, text=True).stdout.strip()
            assert not state or state.startswith("Z"), (name, "still running", pid)
        assert (here / "A.ended").exists() and (here / "B.ended").exists(), name
        return codes, here

    both = ran("both", f'sleep 1; touch "$OURO_PHONES_DIR/A.begun.signal"; {started}; {signals % ("B", "joined")}',
               '[ -f "$OURO_PHONES_DIR/A.begun.signal" ] || exit 9; touch "$OURO_PHONES_DIR/B.joined.signal"; pwd')
    assert both[0] == {"A": 0, "B": 0}, both
    assert Path((both[1] / "B.log").read_text().strip()).resolve() == both[1].resolve(), "its output goes to B.log, and it runs in the folder given"
    assert ran("a-fails", f"{started}; sleep 1; exit 65", "sleep 300")[0] == {"A": 65, "B": STOPPED}
    assert ran("b-fails", f"{started}; sleep 300", "exit 4")[0] == {"A": STOPPED, "B": 4}
    assert ran("no-test", "exit 0", "exit 0")[0] == {"A": 0, "B": NEVER}, "a script that never ran is no pass"
    assert ran("too-long", f"{started}; exit 0", "sleep 300", limit=3)[0] == {"A": 0, "B": None}

    said = io.StringIO()
    with contextlib.redirect_stdout(said):
        assert report({"A": 0, "B": 0}, {"A": ok}, ("a", "b"), True, ["A.1.push"], True) == 0
    assert "### One-phone walk" in said.getvalue() and "one phone and a script" in said.getvalue() and "Two-phone" not in said.getvalue(), said.getvalue()
    with contextlib.redirect_stdout(io.StringIO()):
        assert report({"A": 0, "B": 0}, {"A": ok}, ("a", "b"), True, [], True) == 1, "phone A must see a push"
        for codes in ({"A": 0, "B": 4}, {"A": 0, "B": NEVER}, {"A": STOPPED, "B": 0}, {"A": 0, "B": None}):
            assert report(codes, {"A": ok}, ("a", "b"), False, (), True) == 1, codes
        assert report({"A": 0, "B": 0}, {"A": None}, ("a", "b"), False, (), True) == 1, "phone A's test still has to run"
    (folder / "B.1.push").write_text("")
    assert pushes_seen(folder, True) == [] and pushes_seen(folder) == ["B.1.push"], "a script can't see a push"
    (folder / "B.1.push").unlink()
    assert status_words(True, True, True)[0] == "One phone, real pushes" and status_words(False, True, True)[0] == "One phone, no pushes"
    assert "Both phones" not in status_words(True, True, True)[1]

    did, posted, real, real_up = [], [], {name: globals()[name] for name in
        ("build", "settle", "boot_phone", "check_still_up", "run_phones", "read_summary", "clean_up", "post_status", "status_target", "end_on_signals")}, os.environ.get("OURO_BACKEND_ENV")
    project = folder / "app/App.xcodeproj"
    project.mkdir(parents=True)

    def phone_a(commands, *rest):
        assert list(commands) == ["A"], "one xcodebuild"
        command, env, log = commands["A"]
        return real["run_phones"]({"A": (["bash", "-c", started], env, log)}, *rest)

    globals().update(build=lambda *a: "x", settle=lambda when: (did.append("settle"), 0.0)[1], run_phones=phone_a, read_summary=lambda bundle: ok,
                     boot_phone=lambda phone, name, udids, *a: (did.append("boot " + phone), udids.update({phone: phone})),
                     check_still_up=lambda udids: did.append("up " + "".join(udids)), clean_up=lambda udids: did.append("clean " + "".join(udids)),
                     post_status=lambda *a: posted.append(a), status_target=lambda: "abc", end_on_signals=lambda: None)
    os.environ["OURO_BACKEND_ENV"] = "KEY=a-made-up-secret"
    try:
        with contextlib.redirect_stdout(io.StringIO()):
            assert main(["run", "--project", str(project), "--scheme", "s", "--a", "a", "--b-command", "pwd; env", "--out", str(folder / "out"),
                         "--status", "--boot-command", "true"]) == 0
    finally:
        globals().update(real)
        os.environ.pop("OURO_BACKEND_ENV", None)
        if real_up is not None:
            os.environ["OURO_BACKEND_ENV"] = real_up
    assert did == ["settle", "boot A", "settle", "up A", "clean A"], did
    assert posted == [("abc", False, True, True)], posted
    log = (folder / "out/B.log").read_text()
    assert Path(log.splitlines()[0]).resolve() == project.parent.resolve(), "it runs in the project's folder"
    names = dict(line.split("=", 1) for line in log.splitlines() if "=" in line)
    assert names["OURO_PHONE"] == "B" and Path(names["OURO_PHONES_DIR"]).name == "phones", names
    assert names["OURO_BACKEND_PORT"].isdigit() and names["OURO_BACKEND_PORT_2"].isdigit()
    assert "a-made-up-secret" not in log, "the backend's secrets are the backend's alone"
    for extra in ([], ["--b", "b", "--b-command", "c"]):
        try:
            with contextlib.redirect_stderr(io.StringIO()):
                parse(["run", "--project", "p", "--scheme", "s", "--a", "a", "--out", "o", *extra])
        except SystemExit as e:
            assert e.code == 2
        else:
            raise AssertionError("exactly one of --b and --b-command")


def check_simulator_logs(folder):
    for app, info in (("App.app", {"CFBundleExecutable": "Made Up"}), ("AppUITests-Runner.app", {"CFBundleExecutable": "x"})):
        (folder / "dd/Build/Products/Debug-iphonesimulator" / app).mkdir(parents=True)
        (folder / "dd/Build/Products/Debug-iphonesimulator" / app / "Info.plist").write_bytes(plistlib.dumps(info))
    assert apps_built(folder / "dd") == ["Made Up"]
    (folder / "xcrun").write_text('#!/bin/bash\necho "$@"; echo made-up-token\nif [ "$3" = stuck ]; then trap "" TERM; sleep 300 & wait; fi\n')
    (folder / "xcrun").chmod(0o755)
    path, said, began = os.environ["PATH"], io.StringIO(), time.monotonic()
    os.environ["PATH"] = f"{folder}:{path}"
    try:
        with contextlib.redirect_stdout(said):
            save_simulator_logs({"A": "ours", "B": "stuck"}, folder, 130, ["Made Up"], limit=3)
    finally:
        os.environ["PATH"] = path
    saved = folder / "private/A-simulator.log"
    assert "simctl spawn ours log show --last 3m" in saved.read_text() and 'process == "apsd"' in saved.read_text() and '"Made Up"' in saved.read_text()
    assert time.monotonic() - began < 60 and "cut off" in said.getvalue(), "a stuck simulator can't hold up the cleanup"
    assert "made-up-token" not in said.getvalue(), "the log itself is never printed"
    assert saved.stat().st_mode & 0o077 == 0 and saved.parent.stat().st_mode & 0o077 == 0, "only this user can read it"
    assert not STARTED, "nothing is left running"

    # A failed --push walk saves them before the simulators go; one that passed, or asked for no push, doesn't.
    did, names = [], ("check_push_host", "check_push_entitlement", "build", "settle", "boot_phone", "run_phones", "report", "clean_up", "save_simulator_logs",
                      "end_on_signals", "is_virtual")
    real = {name: globals()[name] for name in names}
    globals().update({name: lambda *a, **k: None for name in names}, settle=lambda when: 0.0, boot_phone=lambda phone, name, udids, *a: udids.update({phone: phone}),
                     save_simulator_logs=lambda udids, *a: did.append("save " + "".join(udids)), clean_up=lambda udids: did.append("clean"))
    try:
        for number, (push, status) in enumerate((([], 1), (["--push"], 0), (["--push"], 1))):
            globals()["report"] = lambda *a: status
            assert main(["run", "--project", "p", "--scheme", "s", "--a", "a", "--b", "b", "--out", str(folder / f"walk-{number}"), *push]) == status
    finally:
        globals().update(real)
    assert did == ["clean", "clean", "save AB", "clean"], did


def check_ports(folder):
    """Two backends at once, each on its run's own port; then a fixed port, which works until something else holds it."""
    server = f"{shlex.quote(sys.executable)} -m http.server $OURO_BACKEND_PORT --bind 127.0.0.1 --directory {shlex.quote(str(folder))}"
    url, runs = "http://127.0.0.1:$OURO_BACKEND_PORT/", []
    for number in range(2):
        # Picked once the first backend holds its port, as a second walk would: ports let go may be picked again (#508).
        runs.append(ports := free_ports())
        assert ports["OURO_BACKEND_PORT"] != ports["OURO_BACKEND_PORT_2"]
        start_backend(server, string.Template(url).safe_substitute(ports), {**os.environ, **ports}, folder / f"port-{number}.log")
    assert runs[0]["OURO_BACKEND_PORT"] != runs[1]["OURO_BACKEND_PORT"], "a second walk gets a port of its own"
    stop_all()
    fixed = free_ports()["OURO_BACKEND_PORT"]
    command, url = server.replace("$OURO_BACKEND_PORT", fixed), f"http://127.0.0.1:{fixed}/"
    start_backend(command, string.Template(url).safe_substitute(free_ports()), dict(os.environ), folder / "fixed.log")
    try:
        start_backend(command, url, dict(os.environ), folder / "fixed-2.log")
        raise AssertionError("another walk's backend must not pass for this one's")
    except Problem as e:
        assert "already answers" in str(e)
    stop_all()
    assert string.Template("$OURO_BACKEND_PORT_2 $OURO_BACKEND_PORT").safe_substitute(OURO_BACKEND_PORT="1", OURO_BACKEND_PORT_2="2") == "2 1"


def check_boot_command(folder):
    """A made-up boot command that exits as each case says. Nothing may boot a simulator but it."""
    folder.mkdir()
    fake, asked, exits = folder / "boot it", folder / "asked", folder / "exits"
    fake.write_text(f"""#!/bin/bash
echo "$# $1" >> {shlex.quote(str(asked))}
read -r code < {shlex.quote(str(exits))}; sed -i.old 1d {shlex.quote(str(exits))}
echo "the Mac said $code"; exit $code
""")
    fake.chmod(0o755)
    now, made, real, real_sim = [0.0], [], (settle, boot_phone), (sim.create, sim.boot, sim.quietly)
    clock, nap = (lambda: now[0]), (lambda s: now.__setitem__(0, now[0] + s))

    def ran(codes):
        now[0], problem = 0.0, None
        made.clear()
        asked.write_text("")
        exits.write_text("".join(f"{c}\n" for c in codes))
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                boot_one_by_one({"A": "a", "B": "b"}, {}, str(fake), folder, clock, alone=False)
        except Problem as e:
            problem = str(e)
        return asked.read_text().split("\n")[:-1], problem

    def no_other_boot(udid):
        raise AssertionError("a boot went around the boot command")

    globals().update(settle=lambda when, limit=None: None, boot_phone=lambda *a: real[1](*a, clock=clock, nap=nap))
    sim.create, sim.boot, sim.quietly = (lambda name: (made.append(name), f"{name}{len(made)}")[1]), no_other_boot, lambda *a: None
    try:
        assert ran([0, 0]) == (["1 a1", "1 b2"], None), "the UDID is its one argument"
        boots, problem = ran([75])
        assert boots == ["1 a1"] and "No test ran" in problem and "the Mac said 75" in problem, (boots, problem)
        assert ran([0, 75, 75, 0]) == (["1 a1", "1 b2", "1 b2", "1 b2"], None), "phone B is tried again, on the same simulator"
        boots, problem = ran([0] + [75] * 99)
        assert "phone B" in problem and "No test ran" in problem and now[0] <= SETTLE_LIMIT, (now, problem)
        assert ran([1, 75, 0, 0]) == (["1 a1", "1 a2", "1 a2", "1 b3"], None), "a replacement goes through it too"
        boots, problem = ran([1, 1])
        assert boots == ["1 a1", "1 a2"] and "on two simulators" in problem, (boots, problem)
    finally:
        globals().update(settle=real[0], boot_phone=real[1])
        sim.create, sim.boot, sim.quietly = real_sim
    booted = sim.simctl
    sim.simctl = lambda *a: subprocess.CompletedProcess(a, 0, json.dumps({"devices": {"iOS": [{"udid": "a", "state": "Booted"}, {"udid": "b", "state": "Shutdown"}]}}))
    try:
        check_still_up({"A": "a"})
        try:
            check_still_up({"A": "a", "B": "b"})
            raise AssertionError("xcodebuild must not boot a phone that went down")
        except Problem as e:
            assert "phone B" in str(e)
    finally:
        sim.simctl = booted


def check_settling():
    now = [0.0]
    clock, nap = (lambda: now[0]), (lambda s: now.__setitem__(0, now[0] + s))
    busy = SETTLED_LOAD_PER_CORE * (os.cpu_count() or 1)
    settle("", lambda: busy + 1 if now[0] < 60 else busy - 1, clock, nap, alone=False)
    assert now[0] == 60, "it waits, then goes on"
    try:
        settle("to boot", lambda: busy, clock, nap, alone=False)
        raise AssertionError("a Mac that stays busy must stop the walk")
    except Problem as e:
        assert "No test ran" in str(e)
    now[0] = 0.0
    settle("on a hosted runner", lambda: busy, clock, nap, alone=True)
    assert now[0] == HOSTED_SETTLE_LIMIT, "a hosted runner goes on after a while"
    assert settle("on a hosted runner", lambda: 615, clock, nap, alone=True, limit=0) == 615, "the result needs the load it went on at"
    assert "615 threads were waiting for its 3 cores" in overloaded(615, 3) and overloaded(29, 3) is None


def check_settling_on_a_hosted_runner():
    now, counts = [0.0], iter([12, 114, 26, 24, 999])
    clock, nap = (lambda: now[0]), (lambda s: now.__setitem__(0, now[0] + s))
    cores = os.cpu_count() or 1
    scaled = lambda: next(counts) * cores / 3  # as counted on 3 cores, where settled is under 30
    assert round(settle("after a lull", scaled, clock, nap, alone=True) * 3 / cores) == 24, "one low count can be a lull, so it takes two in a row"
    real = waiting, os.getloadavg, sim.alone_on_this_mac
    try:
        globals()["waiting"], os.getloadavg = lambda: 1.0, lambda: (2.0, 0, 0)
        for alone, number in ((True, 1.0), (False, 2.0)):
            sim.alone_on_this_mac = lambda: alone
            assert settle("by default", nap=nap, clock=clock) == number, "a hosted runner counts threads, and any other Mac goes by its load"
    finally:
        globals()["waiting"], os.getloadavg, sim.alone_on_this_mac = real


def check_waiting():
    """The count comes from the kernel's own sum, so it falls at once when the work ends, where the load fades."""
    now, load, threads = [2.0], [400.0], [0]

    def nap(seconds):
        for _ in range(round(seconds * 4)):
            now[0] += 0.25
            if now[0] % 5 == 0:
                load[0] = load[0] * math.exp(-5 / 60) + threads[0] * (1 - math.exp(-5 / 60))

    def count():
        return waiting(lambda: load[0], lambda: now[0], nap)

    assert count() < 1 and load[0] > 250, "an idle Mac reads as idle while its load is still in the hundreds"
    threads[0] = 200
    nap(5)
    assert 195 < count() < 205, "a busy one reads as busy"
    load[0] = 400.0
    late = waiting(lambda: load[0], lambda: now[0], lambda seconds: nap(seconds + 2.5 if seconds > 1 else seconds))
    assert 195 < late < 205, f"a late wake-up counts only the updates there were: {late}"
    threads[0], load[0] = 7, 7.0
    assert round(waiting(lambda: 7.0, lambda: now[0], nap)) == 7, "a load that never moves is the count"


def check_the_ios(folder):
    """A walk that asks for iOS 27 fails on an older one, on either phone, and says what each runs."""
    listed = {f"com.apple.CoreSimulator.SimRuntime.{name}": [{"udid": udid}] for name, udid in (("iOS-26-5", "old"), ("iOS-27-2", "new"), ("iOS-27-0", "first"), ("xrOS-27-0", "headset"))}
    real, sim.simctl = sim.simctl, lambda *a, **k: subprocess.CompletedProcess(a, 0, json.dumps({"devices": listed}), "")
    said = io.StringIO()
    try:
        with contextlib.redirect_stdout(said):
            check_ios({"A": "new", "B": "first"}, "27.0")
            check_ios({"A": "old", "B": "headset"}, None)
            for udids, why in (({"A": "old", "B": "new"}, "phone A runs iOS 26.5"), ({"A": "new", "B": "old"}, "phone B runs iOS 26.5"),
                               ({"A": "new", "B": "gone"}, "phone B runs iOS unknown"), ({"A": "new", "B": "headset"}, "phone B runs iOS unknown")):
                try:
                    check_ios(udids, "27.0")
                    raise AssertionError(why)
                except Problem as e:
                    assert why in str(e) and "No test ran" in str(e), e
            def hung(*a, **k):
                raise subprocess.TimeoutExpired(a, k["timeout"])

            for broken in (hung, lambda *a, **k: subprocess.CompletedProcess(a, 1, "", "no service")):
                sim.simctl = broken
                check_ios({"A": "new"}, None)
                try:
                    check_ios({"A": "new"}, "27.0")
                    raise AssertionError("no answer is not iOS 27")
                except Problem as e:
                    assert "phone A runs iOS unknown" in str(e), e
    finally:
        sim.simctl = real
    assert "Phone A: iOS 27.2" in said.getvalue() and said.getvalue().endswith("Phone A: iOS unknown\n" * 4), said.getvalue()
    asked, was = [], {name: globals()[name] for name in ("walk",)}
    globals()["walk"] = lambda args, secrets: asked.append(args.min_ios) or 0
    try:
        main(["run", "--project", "p", "--scheme", "s", "--a", "a", "--b", "b", "--out", str(folder), "--min-ios", "27.0"])
    finally:
        globals().update(was)
    assert asked == ["27.0"], asked


def check_quiet():
    """The jobs go on a hosted runner alone, after each boot and before the one wait, and nothing a test needs is among them."""
    for needed in ("SpringBoard", "usernotificationsd", "testmanagerd", "backboardd", "installd"):
        assert not [job for job in FIRST_BOOT_JOBS if job.lower() in (f"com.apple.{needed}".lower(), f"com.apple.mobile.{needed}".lower())], needed
    asked, up = [], set(FIRST_BOOT_JOBS) | {PUSH_DAEMON, "com.apple.SpringBoard"}
    files = {job: f"/x/{job}.plist" for job in up if job != "com.apple.PosterBoard"}

    def phone(udid, *what, limit=0, stuck=()):
        asked.append(what)
        if what[1] == "list":
            return "PID\tStatus\tLabel\n" + "".join(f"-\t0\t{job}\n" for job in up)
        gone = {what[2]} if what[1] == "remove" else {job for job, path in files.items() if path in what}
        up.difference_update(gone - set(stuck))
        return None  # as the real bootout: an error, with the jobs gone

    def said(**more):
        text = io.StringIO()
        with contextlib.redirect_stdout(text):
            quiet("A", "a", files=lambda udid: files, **more)
        return text.getvalue()

    assert "still running: none; push daemon: removed" in said(ask=phone, keep=["com.apple.chronod"]) and up == {"com.apple.SpringBoard", "com.apple.chronod"}, up
    assert [what[1] for what in asked] == ["list", "bootout", "list", "remove", "list"], "PosterBoard has no file, so it goes by name"
    up.add(PUSH_DAEMON)
    assert "push daemon: kept" in said(ask=phone, keep=[PUSH_DAEMON]) and PUSH_DAEMON in up, "an app can keep the push daemon"
    up.discard(PUSH_DAEMON)
    up.add("com.apple.homed")
    assert "still running: com.apple.homed" in said(ask=lambda *a, **k: phone(*a, stuck=["com.apple.homed"], **k)), "a job that stays is named"
    assert "nobody knows" in said(ask=lambda *a, **k: None), "no answer is not success"
    assert "push daemon: unknown" in said(ask=lambda *a, **k: None)
    assert "push daemon: not found" in said(ask=phone), "an iOS that renamed it must not read as removed"
    up.add(PUSH_DAEMON)
    assert "push daemon: still running" in said(ask=lambda *a, **k: phone(*a, stuck=[PUSH_DAEMON], **k))
    files.clear()
    assert "push daemon: removed" in said(ask=phone) and PUSH_DAEMON not in up, "without its file it goes by name"

    did, real = [], {name: globals()[name] for name in ("settle", "boot_phone", "quiet")}
    globals().update(settle=lambda when: (did.append("settle"), 0.0)[1], quiet=lambda phone, udid, keep: did.append(f"quiet {udid} {keep}"),
                     boot_phone=lambda phone, name, udids, *a: (did.append("boot " + phone), udids.update({phone: phone + "2"})))
    try:
        boot_one_by_one({"A": "a", "B": "b"}, {}, keep=["k"], alone=True)
        assert did == ["boot A", "quiet A2 ['k']", "boot B", "quiet B2 ['k']", "settle"], did
        did.clear()
        boot_one_by_one({"A": "a", "B": "b"}, {}, alone=False)
        assert did == ["settle", "boot A", "settle", "boot B", "settle"], "someone's own Mac keeps its simulators whole"
    finally:
        globals().update(real)


def check_a_second_go(folder):
    """Whole walks with made-up logs. The machine's failure earns one more go, on new phones, and nothing else does."""
    ok, bad = {"passedTests": 1, "failedTests": 0, "skippedTests": 0}, {"passedTests": 0, "failedTests": 1, "skippedTests": 0}
    # What each phone of run 51717077391 left: B's test never began, and A's gave up on it.
    machine = "encountered an error (The test runner failed to initialize for UI testing. (Underlying Error: Timed out while loading Accessibility.))"
    alone = """/x/OuroPhoneSignals.swift:70: error: -[T testA] : failed: caught error: "The other phone's test ended without posting "joined". Read its result first.\""""
    app = '/x/T.swift:9: error: -[T testA] : XCTAssertTrue failed - no pal'
    names = ("build", "boot_one_by_one", "run_phones", "read_summary", "clean_up", "end_on_signals")
    real, hosted, secret = {name: globals()[name] for name in names}, sim.alone_on_this_mac, os.environ.get("OURO_BACKEND_ENV")

    def walked(name, *goes, on_github=True):
        out, left, deleted = folder / name, list(goes), []

        def run(commands, *rest):
            go = left.pop(0)
            for phone, text in go.items():
                commands[phone][2].write_text(text or "")
            return {phone: 65 if text else 0 for phone, text in go.items()}
        globals().update(build=lambda *a: "x", boot_one_by_one=lambda names, udids, *a, **k: (udids.update(names), 0)[1], run_phones=run,
                         read_summary=lambda bundle: bad if bundle.with_suffix(".log").read_text() else ok,
                         clean_up=lambda udids: (stop_all(), deleted.append(len(udids))), end_on_signals=lambda: None)
        sim.alone_on_this_mac = lambda: on_github
        os.environ["OURO_BACKEND_ENV"] = "KEY=a-made-up-secret"
        said = io.StringIO()
        with contextlib.redirect_stdout(said):
            status = main(["run", "--project", "p", "--scheme", "s", "--a", "a", "--b", "b", "--out", str(out), "--backend", "echo ${KEY:?}; sleep 60"])
        assert deleted == [2] * (len(goes) - len(left)), "each go's phones are deleted"
        return status, len(goes) - len(left), said.getvalue(), out
    fine = {"A": None, "B": None}
    try:
        status, goes, said, out = walked("machine", {"A": alone, "B": machine}, fine)
        assert (status, goes) == (0, 2) and "Timed out while loading Accessibility" in said and "::error" not in said, said
        assert machine in (out / "first-go/B.log").read_text() and (out / "B.log").read_text() == "", "the first go's results are kept"
        assert walked("twice", {"A": alone, "B": machine}, {"A": alone, "B": machine}, fine)[:2] == (1, 2), "one more go, not more"
        for name, go in {"app": {"A": app, "B": None}, "both": {"A": app, "B": machine}, "beside": {"A": alone + "\n" + app, "B": machine},
                         "app-b": {"A": alone, "B": app}, "no-cause": {"A": alone, "B": "exited early"}}.items():
            assert walked(name, go, fine)[:2] == (1, 1), f"{name}: a failure that isn't the machine's stays red"
        assert walked("own-mac", {"A": alone, "B": machine}, fine, on_github=False)[:2] == (1, 1), "a shared Mac is not walked twice unasked"
    finally:
        globals().update(real)
        sim.alone_on_this_mac = hosted
        os.environ.pop("OURO_BACKEND_ENV", None)
        if secret is not None:
            os.environ["OURO_BACKEND_ENV"] = secret


def check_the_result_says_overloaded():
    ok = {"passedTests": 1, "failedTests": 0, "skippedTests": 0}
    for codes, busy, said, blamed in (({"A": 0, "B": 65}, overloaded(615, 3), True, True), ({"A": 0, "B": 0}, overloaded(615, 3), True, False),
                                      ({"A": 0, "B": 65}, None, False, False)):
        text = io.StringIO()
        with contextlib.redirect_stdout(text):
            status = report(codes, {"A": ok, "B": ok}, ("a", "b"), False, busy=busy)
        assert status == (1 if codes["B"] else 0), "a busy Mac changes what the result says, never whether it passed"
        assert ("**Overloaded**" in text.getvalue(), ", overloaded::" in text.getvalue()) == (said, blamed), text.getvalue()


def selftest():
    sim.alone_on_this_mac = lambda: False  # CI runs this on a hosted runner; the checks of one say so themselves
    os.environ.pop("OURO_SIM_BOOT", None)
    check_settling()
    ok = {"passedTests": 1, "failedTests": 0, "skippedTests": 0}
    assert verdict(ok) is None
    assert "never ran" in verdict(None)
    assert "no test" in verdict({"passedTests": 0, "failedTests": 0, "skippedTests": 0}), "a name that matches nothing"
    assert "skipped" in verdict({**ok, "skippedTests": 1}), "one skip fails, even beside a pass"
    assert verdict({"failedTests": 1, "testFailures": [{"failureText": "no push"}]}) == "failed: no push"
    os.environ.pop("GITHUB_STEP_SUMMARY", None)
    check_settling_on_a_hosted_runner()
    check_waiting()
    check_the_result_says_overloaded()
    with tempfile.TemporaryDirectory() as folder:
        check_the_ios(Path(folder) / "ios")
    check_quiet()
    globals()["check_ios"] = lambda *a: None  # the simulators below are made up
    globals()["quiet"] = lambda *a: None  # the walks below are made up, and CI runs this on a hosted runner
    quiet = contextlib.redirect_stdout(io.StringIO())
    with quiet:
        assert report({"A": 0, "B": 0}, {"A": ok, "B": ok}, ("a", "b"), True, ["A.1.push"]) == 0
        assert report({"A": 0, "B": 0}, {"A": ok, "B": ok}, ("a", "b"), True) == 1, "a pass that saw no push is not a push pass"
        assert report({"A": 0, "B": 0}, {"A": ok, "B": None}, ("a", "b"), True) == 1, "one phone is not a walk"
        assert report({"A": 0, "B": 65}, {"A": ok, "B": ok}, ("a", "b"), True) == 1
        assert report({"A": None, "B": 0}, {"A": ok, "B": ok}, ("a", "b"), True) == 1, "out of time"
    said = io.StringIO()
    with contextlib.redirect_stdout(said):
        report({"A": 0, "B": 0}, {"A": ok, "B": ok}, ("a", "b"), False)
        report({"A": 0, "B": 65}, {"A": ok, "B": None}, ("a", "b"), True)
    assert "not checked" in said.getvalue(), "a pass without pushes says so"
    assert "not proven" in said.getvalue() and "real, from APNs" not in said.getvalue(), "a failed walk proves no push"
    if not sim.alone_on_this_mac():
        # The real path, with every command hung: outside a hosted runner nothing it runs may reach past its own simulators.
        ran, real = [], subprocess.run

        def hung(command, *a, **k):
            ran.append(" ".join(map(str, command)))
            if "--show-sdk-version" in command:
                return subprocess.CompletedProcess(command, 0, "27.2", "")
            raise subprocess.TimeoutExpired(command, 1)
        subprocess.run = hung
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                sim.create("walk")
        except SystemExit:
            pass
        finally:
            subprocess.run = real
        assert any("list runtimes" in c for c in ran), ran
        assert not [c for c in ran if "kill" in c or c.split()[-1] in ("all", "booted")], ran
    assert "No push" in status_words(False, True)[1] and "no pushes" in status_words(False, True)[0]
    check_push_host(False, {})
    for refuse in (lambda: check_push_host(True, {}), lambda: check_push_host(False, {"GITHUB_ACTIONS": "true"}), lambda: status_target(lambda *a: " M App.swift")):
        try:
            refuse()
            raise AssertionError("a virtual machine and an edited checkout must be refused")
        except Problem:
            pass
    assert status_target(lambda *a: "" if a[0] == "status" else "abc") == "abc"
    assert backend_environment("# keys\nKEY=a=b\n\nP8=-----BEGIN\\nx") == {"KEY": "a=b", "P8": "-----BEGIN\\nx"}
    try:
        backend_environment("KEY=1\nhunter2")
        raise AssertionError("a bad line must fail")
    except Problem as e:
        assert "line 2" in str(e) and "hunter2" not in str(e), "a bad line may be a secret"
    with tempfile.TemporaryDirectory() as d:
        folder = Path(d)
        check_order(folder / "order")
        check_simulator_logs(folder / "logs")
        check_a_script_as_phone_b(folder / "script")
        check_boot_command(folder / "boot")
        check_a_second_go(folder / "second-go")
        check_a_dead_backend_stops_the_walk(folder / "dead")
        check_ports(folder)
        check_nothing_outlives_the_walk(folder)
        listing = " 7 /X/xcodebuild test -destination id=OURS\n 8 /X/simctl diagnose --udid=OURS\n 9 /X/simctl boot THEIRS\n10 vi OURS"
        assert leftovers(["OURS"], listing) == [7, 8], "only our simulators' tools"
        assert leftovers([], listing) == []
        # Phone B waits for the runner to say A ended: both ran at once, and a phone that fails frees the other.
        waits = f"until [ -f {shlex.quote(str(folder / 'A.ended'))} ]; do sleep 0.1; done; exit 3"
        env = dict(os.environ)
        codes = run_phones({"A": (["sh", "-c", "exit 1"], env, folder / "a.log"), "B": (["sh", "-c", waits], env, folder / "b.log")}, folder, 30)
        assert codes == {"A": 1, "B": 3}, codes
        slow = run_phones({"A": (["sleep", "60"], env, folder / "a.log")}, folder, 1)
        assert slow == {"A": None}, "the limit ends a hung phone"
        product = folder / "dd/Build/Products/Debug-iphonesimulator/App.app"
        product.mkdir(parents=True)
        (product / "App").write_bytes(b"\0")
        try:
            check_push_entitlement(folder / "dd")
            raise AssertionError("an app without the entitlement must fail")
        except Problem:
            pass
        (product / "App.debug.dylib").write_bytes(b"\0<key>aps-environment</key>\0")
        check_push_entitlement(folder / "dd")
        backend = start_backend("echo $SECRET; sleep 60", "", {**env, "SECRET": "s"}, folder / "backend.log")
        stop(backend)
        assert backend.poll() is not None, "the backend stops with the walk"
        (folder / "backend.log").write_text("key -----BEGIN-----\nabcdefghij\nport 8787")
        scrub(folder / "backend.log", {"P8": "-----BEGIN-----\\nabcdefghij", "PORT": "8787"})
        assert (folder / "backend.log").read_text() == "key ***\n***\nport 8787", "a secret's value never reaches the artifact"
        try:
            start_backend("exit 1", "http://127.0.0.1:9/", env, folder / "backend.log")
            raise AssertionError("a backend that dies must fail")
        except Problem:
            pass
        (folder / "old").mkdir()
        (folder / "old/A.xcresult").write_text("")
        with quiet:
            assert main(["run", "--project", "p", "--scheme", "s", "--a", "a", "--b", "b", "--out", str(folder / "old")]) == 1, "old results never pass"
    print("two-phones: selftest passed")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
