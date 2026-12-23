#!/usr/bin/env python3
"""Runs one journey on two iPhone simulators at once: phone A runs one UI test while phone B runs another, against one backend.

    python3 -I scripts/two-phones.py run --project App.xcodeproj --scheme App \\
        --a AppUITests/TwoPhones/testInviter --b AppUITests/TwoPhones/testJoiner --out .build/two-phones \\
        [--backend 'npm run dev -- --port $OURO_BACKEND_PORT' --backend-url 'http://127.0.0.1:$OURO_BACKEND_PORT/health'] [--push] [--status] [--build-argument NAME=value ...]
    python3 -I scripts/two-phones.py --selftest

It builds the tests once, then boots one simulator at a time, each once the Mac has settled. A Mac that stays busy stops
the walk, except a GitHub-hosted runner, where the walk is all there is to wait for. It starts the backend and waits for it
to answer, then runs both tests together. Each run reads its phone (OURO_PHONE, A or B) and the folder they share
(OURO_PHONES_DIR) through OuroPhone (OuroHXTesting).

It passes only when both tests ran and passed. A test that failed, was skipped or never ran fails the walk, and so does a
name that matches no test: `xcodebuild` alone calls the last two a success. In --out it leaves, for each phone, the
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

Variables named OURO_BACKEND_ENV hold secrets for the backend: lines of NAME=value that only the backend command gets.
The build and the tests never see them.
"""
import argparse
import importlib.util
import json
import os
import re
import shlex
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
# A second simulator booting beside the first took over 300 s in 2 of 3 hosted walks, and booted when given another go.
BOOT_LIMIT = 600
BACKEND_LIMIT = 120
SETTLE_LIMIT = 900
SETTLED_LOAD_PER_CORE = 10
# A hosted runner has 3 cores and nothing else to do, so its load falls once a new simulator's first-boot work is done.
HOSTED_SETTLE_LIMIT = 300
HOSTED_SETTLED_LOAD_PER_CORE = 2
SIGN_LOCALLY = ["CODE_SIGN_IDENTITY=-", "CODE_SIGN_STYLE=Manual", "DEVELOPMENT_TEAM=", "PROVISIONING_PROFILE_SPECIFIER="]


class Problem(Exception):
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


def launch(command, log, env=None):
    """Starts a command in a process group of its own, and remembers it, so `stop_all` can end it and its children."""
    HELD["starting"] = True
    try:
        process = subprocess.Popen(command, env=env, stdout=open(log, "wb"), stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL,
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


def boot_phones(names, udids):
    """Fills `udids` as it goes, so the caller can delete whichever phones exist when this stops halfway."""
    for phone, name in names.items():
        udids[phone] = sim.create(name)
        sim.boot(udids[phone])


def settle(when, load=lambda: os.getloadavg()[0], clock=time.monotonic, nap=time.sleep, alone=None):
    """Waits until the Mac's 1-minute load is low enough to add to. Going on regardless slows every session on it, and the
    test runners then time out before any test runs. On a hosted runner nobody else is slowed, so it goes on after a while."""
    alone = sim.alone_on_this_mac() if alone is None else alone
    per_core, limit = (HOSTED_SETTLED_LOAD_PER_CORE, HOSTED_SETTLE_LIMIT) if alone else (SETTLED_LOAD_PER_CORE, SETTLE_LIMIT)
    most, start, first = per_core * (os.cpu_count() or 1), clock(), load()
    now = first
    while now >= most and clock() - start < limit:
        nap(5)
        now = load()
    print(f"Load {when}: {first:.0f}, then {now:.0f} after {clock() - start:.0f} s (settled is under {most})", flush=True)
    if now >= most and not alone:
        raise Problem(f"this Mac is too busy {when}: its 1-minute load is {now:.0f}, and stayed at {most} or more for "
                      f"{limit} s. No test ran. Try again when it is quiet")


def boot_one_by_one(names, udids):
    settle("to boot a simulator")
    for phone in PHONES:
        boot_phones({phone: names[phone]}, udids)
        wait_phones(udids, names, (phone,))
        settle(f"after booting phone {phone}")


def wait_phones(udids, names, phones=PHONES):
    """Both booted. One that hung is replaced once, as ci-simulator does (spoonjoy-apple#218)."""
    for phone in phones:
        code = sim.wait_boot(udids[phone], BOOT_LIMIT)
        if code == 0:
            continue
        print(f"::warning title=Infrastructure retry::Phone {phone}: {sim.describe(code, BOOT_LIMIT)}. Booting a fresh one.", flush=True)
        sim.quietly("shutdown", udids[phone])
        sim.quietly("delete", udids[phone])
        udids[phone] = sim.create(names[phone])
        sim.boot(udids[phone])
        code = sim.wait_boot(udids[phone], BOOT_LIMIT)
        if code != 0:
            raise Problem(f"phone {phone} did not boot, on two simulators: {sim.describe(code, BOOT_LIMIT)}. No app code ran.")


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


def pushes_seen(folder):
    """The pushes OuroPhone.waitForPush found, one file each: what proves a push came, rather than that one was asked for."""
    return sorted(p.name for p in folder.glob("*.push"))


def status_words(push, passed):
    context = "Two phones, real pushes" if push else "Two phones, no pushes"
    if not passed:
        return context, "The walk failed"
    return context, "Both phones passed, and a real push arrived" if push else "Both phones passed. No push was checked"


def post_status(commit, push, passed):
    context, description = status_words(push, passed)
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
        if process.poll() is not None or time.monotonic() > end:
            stop(process)
            raise Problem(f"the backend did not answer {url} within {BACKEND_LIMIT} s; see {log}")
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


def run_phones(commands, folder, limit, clock=time.monotonic, nap=time.sleep):
    """Runs both phones' commands at once. `<phone>.ended` tells the other phone not to wait for a signal that can't come."""
    running = {}
    for phone, (command, env, log) in commands.items():
        running[phone] = launch(command, log, env)
    end, codes = clock() + limit, {}
    while running:
        for phone, process in list(running.items()):
            if process.poll() is None and clock() > end:
                stop(process)
                codes[phone] = None
            elif process.poll() is not None:
                codes[phone] = process.returncode
                stop(process)
            else:
                continue
            (folder / f"{phone}.ended").write_text("")
            del running[phone]
        nap(0.5)
    return codes


def walk(args):
    out = Path(args.out).resolve()
    if out.exists() and any(out.iterdir()):
        raise Problem(f"{out} already has files in it: give --out a new folder, so old results can't pass for new ones")
    if args.push:
        check_push_host(is_virtual(), os.environ)
    commit = status_target() if args.status else None
    folder = out / "phones"
    (folder / "shots").mkdir(parents=True)
    # The backend's secrets go to the backend alone, so they leave this process's own environment first.
    secrets = backend_environment(os.environ.pop("OURO_BACKEND_ENV", ""))
    derived = Path(args.derived_data).resolve() if args.derived_data else out / "build"
    names = {phone: f"two-phones-{phone}-{os.getpid()}" for phone in PHONES}
    udids = {}
    end_on_signals()
    try:
        xctestrun = build(args, out, derived)
        if args.push:
            check_push_entitlement(derived)
        boot_one_by_one(names, udids)
        ports = free_ports()
        if args.backend:
            start_backend(args.backend, string.Template(args.backend_url).safe_substitute(ports), {**os.environ, **secrets, **ports}, out / "backend.log")
        commands = {}
        for phone, test in zip(PHONES, (args.a, args.b)):
            env = {**os.environ, "TEST_RUNNER_OURO_PHONE": phone, "TEST_RUNNER_OURO_PHONES_DIR": str(folder),
                   "TEST_RUNNER_OURO_PHONES_PUSH": "1" if args.push else "0", **{f"TEST_RUNNER_{name}": port for name, port in ports.items()}}
            for pair in args.test_environment:
                name, _, value = pair.partition("=")
                env[f"TEST_RUNNER_{name}"] = value
            commands[phone] = (["xcodebuild", "test-without-building", "-xctestrun", str(xctestrun), "-destination", f"id={udids[phone]}",
                                # A busy Mac lists its simulators late, and xcodebuild otherwise gives up on one that is booted.
                                "-destination-timeout", "300", f"-only-testing:{test}", "-parallel-testing-enabled", "NO", "-derivedDataPath", str(out / f"derived-{phone}"),
                                "-resultBundlePath", str(out / f"{phone}.xcresult")], env, out / f"{phone}.log")
        codes = run_phones(commands, folder, args.limit)
        status = report(codes, {phone: read_summary(out / f"{phone}.xcresult") for phone in PHONES}, (args.a, args.b), args.push, pushes_seen(folder))
        if commit:
            post_status(commit, args.push, status == 0)
        return status
    finally:
        clean_up(list(udids.values()))
        scrub(out / "backend.log", secrets)


def report(codes, summaries, tests, push, seen=()):
    """0 when both phones passed. Says how each did, in the log and the job's summary."""
    status, lines = 0, []
    for phone, test in zip(PHONES, tests):
        problem = verdict(summaries[phone])
        if codes.get(phone) is None:
            problem = "ran out of time" + (f"; it {problem}" if problem else "")
        elif codes[phone] != 0 and not problem:
            problem = f"passed, but xcodebuild exited {codes[phone]}"
        if problem:
            status = 1
            print(f"::error title=Two-phone walk::Phone {phone} ({test}) {problem}".replace("\n", " "))
        lines.append(f"- Phone {phone}, `{test}`: {problem or 'passed'}")
    if push and status == 0 and not seen:
        status = 1
        print("::error title=Two-phone walk::Neither phone saw a push, so the push steps were skipped")
    if push:
        lines.append(f"- Pushes: {len(seen)} real, from APNs" if status == 0 else "- Pushes: **not proven**, since the walk failed")
    else:
        lines.append("- Pushes: **not checked**. They need a physical Mac: run this walk there with `--push`")
        print("::warning title=Two-phone walk::No push was checked: this walk ran without --push, which needs a physical Mac")
    text = "\n".join(["### Two-phone walk", "", *lines, ""])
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
    p.add_argument("--b", required=True, help="phone B's test: Target/Class/test")
    p.add_argument("--out", required=True)
    p.add_argument("--derived-data", default="")
    p.add_argument("--backend", default="")
    p.add_argument("--backend-url", default="")
    p.add_argument("--push", action="store_true", help="wait for real pushes; a physical Mac only")
    p.add_argument("--status", action="store_true", help="put the result on the commit, on GitHub")
    p.add_argument("--build-argument", action="append", default=[])
    p.add_argument("--test-environment", action="append", default=[], metavar="NAME=value")
    p.add_argument("--limit", type=int, default=1500, help="seconds both tests have, from their start")
    return p.parse_args(argv)


def main(argv):
    if argv == ["--selftest"]:
        return selftest()
    try:
        return walk(parse(argv))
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
walk.boot_phones = lambda names, udids: udids.update(A="udid-a", B="udid-b")
walk.wait_phones = lambda *a: None
walk.settle = lambda when: None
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


def check_ports(folder):
    """Two backends at once, each on its run's own port; then a fixed port, which works until something else holds it."""
    server = f"{shlex.quote(sys.executable)} -m http.server $OURO_BACKEND_PORT --bind 127.0.0.1 --directory {shlex.quote(str(folder))}"
    url, runs = "http://127.0.0.1:$OURO_BACKEND_PORT/", [free_ports(), free_ports()]
    for number, ports in enumerate(runs):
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


def check_one_phone_at_a_time():
    did, now, real = [], [0.0], (boot_phones, wait_phones, settle)
    globals().update(boot_phones=lambda names, udids: did.append("boot " + "".join(names)),
                     wait_phones=lambda udids, names, phones: did.append("wait " + "".join(phones)), settle=lambda when: did.append("settle"))
    try:
        boot_one_by_one({"A": "a", "B": "b"}, {})
    finally:
        globals().update(zip(("boot_phones", "wait_phones", "settle"), real))
    assert did == ["settle", "boot A", "wait A", "settle", "boot B", "wait B", "settle"], did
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


def selftest():
    check_one_phone_at_a_time()
    ok = {"passedTests": 1, "failedTests": 0, "skippedTests": 0}
    assert verdict(ok) is None
    assert "never ran" in verdict(None)
    assert "no test" in verdict({"passedTests": 0, "failedTests": 0, "skippedTests": 0}), "a name that matches nothing"
    assert "skipped" in verdict({**ok, "skippedTests": 1}), "one skip fails, even beside a pass"
    assert verdict({"failedTests": 1, "testFailures": [{"failureText": "no push"}]}) == "failed: no push"
    os.environ.pop("GITHUB_STEP_SUMMARY", None)
    quiet = sim.contextlib.redirect_stdout(sim.io.StringIO())
    with quiet:
        assert report({"A": 0, "B": 0}, {"A": ok, "B": ok}, ("a", "b"), True, ["A.1.push"]) == 0
        assert report({"A": 0, "B": 0}, {"A": ok, "B": ok}, ("a", "b"), True) == 1, "a pass that saw no push is not a push pass"
        assert report({"A": 0, "B": 0}, {"A": ok, "B": None}, ("a", "b"), True) == 1, "one phone is not a walk"
        assert report({"A": 0, "B": 65}, {"A": ok, "B": ok}, ("a", "b"), True) == 1
        assert report({"A": None, "B": 0}, {"A": ok, "B": ok}, ("a", "b"), True) == 1, "out of time"
    said = sim.io.StringIO()
    with sim.contextlib.redirect_stdout(said):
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
            with sim.contextlib.redirect_stdout(sim.io.StringIO()):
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
