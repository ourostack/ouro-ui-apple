#!/usr/bin/env python3
"""CI only: an iPhone simulator (an iPad with OURO_SIM_FAMILY=iPad, an iPhone Duo with Duo) that boots while the build runs.

    python3 -I scripts/ci-simulator.py start <name> [--no-first-boot-jobs]   # create one, start booting it, write UDID to $GITHUB_ENV
    python3 -I scripts/ci-simulator.py wait <name> [s] [--no-first-boot-jobs]   # wait for $UDID to finish booting (default 300 s)
    python3 -I scripts/ci-simulator.py quiet <udid> [--no-first-boot-jobs]   # for a simulator another script booted: its jobs go, as after `wait`
    python3 -I scripts/ci-simulator.py finish <name>   # with OURO_RECORD_SIMULATOR=1: observed shutdown of this job's created devices, never delete or kill
    python3 -I scripts/ci-simulator.py --selftest

OURO_SIM_DEVICE names the phone itself ("iPhone SE (3rd generation)"), or several to try in order, separated by |
(feel-phones.yml runs an app on the whole lineup this way).

`start` picks the newest iOS runtime the image already has (never one it would download) that is no newer than the
selected Xcode's simulator SDK (an iPhone on iOS 27.2 beside Xcode 27.1 hung booting twice, spoonjoy-apple#218), creates the first iPhone
it can on it, and boots it in a detached process that runs `simctl bootstatus -b` and records its exit code. It
returns at once, so `xcodebuild build-for-testing` runs while the simulator boots.

`wait` waits for that record with its own limit. A boot that fails, aborts inside CoreSimulator or hangs past the
limit (spoonjoy-apple#218: create hung 6 min; bootstatus exited 134 and 142) is the machine, not the app: it deletes
that device, creates a fresh one, boots it with the same limit and writes the new UDID, as a warning titled
"Infrastructure retry". Where shutdown and delete hang too, it kills that device's processes first. A second failure fails the step. `simctl create` has its own 90 s limit and cleanup calls 30 s,
for the same reason. `simctl list runtimes` gets 120 s: a fresh runner's CoreSimulator is slow to start, not broken. It
answered on 24 of 24 runners, most in 4 to 7 s and the slowest in 49 s (run 51282972170). Restarting it at 20 s, as this
once did, threw that start away and called the runner broken (#74, #231). One that never answers is requeued on a fresh
runner (scripts/ci-broken-runner.sh).
On a GitHub-hosted runner `wait` then removes the push daemon, which can only fail there, and with --no-first-boot-jobs
everything a new iPhone does on its first day (FIRST_BOOT_JOBS). They overload the runner's 3 cores until the simulator
leaves a test's launch, key press or screenshot unanswered for 30 s, and the shard fails (#502). Three gallery tests took
194 to 227 s with every job, 108 to 217 s without the push daemon and 128 to 134 s without any of them, at half the load
(runs 51828604566 and 51828677185, three each). An app's launch took 12 to 43 s with every job and 1 to 2 s without them
(run 51868749067, two runners). Removing them all took 11 to 101 s there. An app's Duo tour and its phones' Feel tests
lose them too, except those it names in OURO_KEEP_JOBS (the workflows' keep-jobs), for its widgets or for Siri. With only
the push daemon gone, the whole Mac froze 2 to 7 times in each of six gallery Duo jobs, for up to 71 s; without the rest it
didn't freeze (runs 52056107560 and 52056142695). Poopalz's Feel tests on a Duo read the screen in 28 and 53 s at the
slowest with them, 1.3 and 2.0 s without (run 52054770835, #560).
With --no-first-boot-jobs on `start` too, those jobs never start: `start` writes them, before the first boot, into the file
where launchd keeps what `launchctl disable` turned off. An iPhone 17 on iOS 26.5 then listed 0 of the 59 and an iPhone Duo on
iOS 27.2 none of the 57 in its file, and both booted (run 52133623187, #560). `wait` still looks, and removes any that is there.
Worst case for `wait <name> 240`: boot 240 + cleanup 60 + list 120 + create 270 + boot 240 = 930 s, and an
iPad has a fourth device type to try, so 1020 s. Removing the jobs has taken 360 s at most (scripts/two-phones.py
uses it too), so the step limit is 24 minutes.
"""
import contextlib
import io
import json
import os
import plistlib
import signal
import subprocess
import sys
import tempfile
import time
import uuid
from pathlib import Path

DEVICES = ["iPhone 17 Pro", "iPhone 16 Pro", "iPhone 16"]
# The gallery's iPad lane (main): the largest iPad, where a layout that doesn't fill the screen shows.
IPAD_DEVICES = ["iPad Pro 13-inch (M5)", "iPad Pro 13-inch (M4)", "iPad Air 13-inch (M3)", "iPad Air 13-inch (M2)"]
# FoldPostureTests: the iPhone Duo comes only with the iOS 27.1 runtimes, so only beside Xcode 27.1 or later.
DUO_DEVICES = ["iPhone Duo"]
FAMILIES = {"iPhone": DEVICES, "iPad": IPAD_DEVICES, "Duo": DUO_DEVICES}


def devices(family=None):
    """The device types to try, in order: OURO_SIM_DEVICE's, separated by |, or OURO_SIM_FAMILY's (iPhone when unset)."""
    named = [d.strip() for d in os.environ.get("OURO_SIM_DEVICE", "").split("|") if d.strip()]
    if family is None and named:
        return named
    family = family if family is not None else os.environ.get("OURO_SIM_FAMILY", "iPhone")
    if family not in FAMILIES:
        raise SystemExit(f"ci-simulator: OURO_SIM_FAMILY={family!r}. Fix: iPhone, iPad or Duo.")
    return FAMILIES[family]
CREATE_LIMIT = 90
LIST_LIMIT = 120
# On a virtual machine the push daemon can't get the certificate it needs, so it retries without a pause. Without it a
# simulator logged about 13,000 lines a minute instead of 130,000 (run 51303712133). No push can arrive there either way.
PUSH_DAEMON = "com.apple.apsd"
# What a new iPhone does on its first day: index, analyse, sync and draw widgets. No walk or shard here looks at any of it. Never put a job
# here that a test needs. gamed is Game Center's: without it XCTest waits 10 s at every app launch (run 51868749067).
# assistantd is Siri's, and the system keyboard asks for it: turned off before the first boot, a page with the keyboard up stops
# answering (run 52203566659, two Macs).
NEEDED = {"com.apple." + job for job in "SpringBoard usernotificationsd testmanagerd backboardd mobile.installd gamed assistantd".split()}
FIRST_BOOT_JOBS = ["com.apple." + job for job in """PosterBoard chronod knowledgeconstructiond amsengagementd mediaanalysisd
    mediaanalysisd.service photoanalysisd searchd corespotlightservice spotlightknowledged spotlightknowledged.updater hybridsearchd
    suggestd siriactionsd siriknowledged contacts.postersyncd assetsd.nebulad cloudphotod managedassetsd homed weatherd triald
    icloudmailagent ScreenTimeAgent intelligenceplatformd modelmanagerd newsd familycircled findmy.findmylocated remindd
    fitcore ap.adprivacyd financed SafariBookmarksSyncAgent FamilyControlsAgent email.maild navd intelligencetasksd parsecd
    ClipServices.clipserviced GameController.gamecontrollerd jetpackassetd nanotimekitcompaniond videosubscriptionsd siriinferenced
    Safari.passwordbreachd ap.promotedcontentd modelcatalogd wcd sirittsd imautomatichistorydeletionagent avatarsd fileindexerd
    Safari.SafeBrowsing.Service geoanalyticsd generativeexperiencesd voicebankingd""".split()]


def state_dir():
    d = Path(os.environ.get("RUNNER_TEMP") or tempfile.gettempdir()) / "ci-simulator"
    d.mkdir(parents=True, exist_ok=True)
    return d


def owner():
    fields = ("GITHUB_REPOSITORY", "GITHUB_RUN_ID", "GITHUB_RUN_ATTEMPT", "GITHUB_JOB", "GITHUB_SHA")
    context = {field: os.environ.get(field, "") for field in fields}
    if not alone_on_this_mac() or not all(context.values()):
        raise ValueError("Owned simulator recording requires a complete GitHub-hosted job identity.")
    return context


def ownership_path(name):
    if not name or any(character not in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_" for character in name):
        raise ValueError("The owned simulator name is invalid.")
    return state_dir() / f"{name}.owned.json"


def owned(name):
    path = ownership_path(name)
    record = json.loads(path.read_text())
    if record.get("context") != owner() or record.get("name") != name:
        raise ValueError("The simulator ownership record belongs to another job.")
    created = record.get("created")
    if not isinstance(created, list) or not created:
        raise ValueError("The simulator ownership record has no actual creation.")
    if any(not isinstance(item, dict) or not isinstance(item.get("udid"), str) for item in created):
        raise ValueError("The simulator creation record is malformed.")
    if not isinstance(record.get("shutdown"), list) or not isinstance(record.get("errors"), list):
        raise ValueError("The simulator lifecycle record is malformed.")
    identifiers = [str(uuid.UUID(item["udid"])) for item in created]
    if len(set(identifiers)) != len(identifiers):
        raise ValueError("The simulator ownership record repeats a device.")
    return path, record


def record_created(name, udid, device, runtime):
    path = ownership_path(name)
    if path.exists():
        _, record = owned(name)
    else:
        record = {"context": owner(), "name": name, "created": [], "shutdown": [], "errors": []}
    identifier = str(uuid.UUID(udid))
    if any(item["udid"] == identifier for item in record["created"]):
        raise ValueError("The simulator creation repeats an already owned device.")
    record["created"].append({"udid": identifier, "device": device, "runtime": runtime})
    path.write_text(json.dumps(record) + "\n")


def owned_name(udid):
    owner()
    identifier = str(uuid.UUID(udid))
    matches = []
    for path in state_dir().glob("*.owned.json"):
        name = path.name.removesuffix(".owned.json")
        _, record = owned(name)
        if any(item["udid"] == identifier for item in record["created"]):
            matches.append(name)
    if len(matches) != 1:
        raise ValueError("The simulator has no unique creation by this job.")
    return matches[0]


def shutdown_owned(name, udid):
    path, record = owned(name)
    identifier = str(uuid.UUID(udid))
    if not any(item["udid"] == identifier for item in record["created"]):
        raise ValueError("This job did not create the simulator to shut down.")

    def device():
        result = simctl("list", "devices", "-j", timeout=30)
        if result.returncode:
            raise ValueError(f"Cannot observe the owned simulator: {result.stderr.strip()}")
        data = json.loads(result.stdout)
        groups = data.get("devices")
        if not isinstance(groups, dict) or any(not isinstance(group, list) for group in groups.values()):
            raise ValueError("The simulator service returned a malformed device list.")
        if any(not isinstance(item, dict) for group in groups.values() for item in group):
            raise ValueError("The simulator service returned a malformed device.")
        matches = [item for group in groups.values() for item in group if isinstance(item.get("udid"), str) and item["udid"].lower() == identifier]
        if len(matches) != 1 or not isinstance(matches[0].get("state"), str):
            raise ValueError("The created simulator is missing or its state is invalid.")
        return matches[0]

    before = device()
    observation = {"udid": identifier, "before": before}
    record["shutdown"].append(observation)
    path.write_text(json.dumps(record) + "\n")
    failure = None
    if before["state"] != "Shutdown":
        result = simctl("shutdown", identifier, timeout=30)
        if result.returncode:
            failure = f"Owned simulator shutdown failed: {result.stderr.strip()}"
            observation["error"] = failure
            path.write_text(json.dumps(record) + "\n")
    after = device()
    observation["after"] = after
    path.write_text(json.dumps(record) + "\n")
    if failure:
        raise ValueError(failure)
    if after["state"] != "Shutdown":
        raise ValueError("The owned simulator did not reach Shutdown.")
    return record


def finish(name):
    path, record = owned(name)
    current = os.environ.get("UDID")
    if current and str(uuid.UUID(current)) != record["created"][-1]["udid"]:
        raise ValueError("The current simulator contradicts this job's creation record.")
    failed = bool(record["errors"])
    for item in record["created"]:
        try:
            shutdown_owned(name, item["udid"])
        except (OSError, ValueError, KeyError, TypeError, subprocess.TimeoutExpired) as error:
            failed = True
            _, current = owned(name)
            current["errors"].append({"udid": item["udid"], "error": str(error)})
            path.write_text(json.dumps(current) + "\n")
            print(f"::error::Owned simulator shutdown failed: {error}", file=sys.stderr)
    print(path.read_text(), end="")
    return int(failed)


def version(v):
    return [int(p) for p in v.split(".")]


def newest_ios_runtime(runtimes, sdk, family=None):
    """The newest available iOS runtime at or below the SDK that lists one of `devices(family)`, as its path: the
    xcode-27 image has two iOS 27.2 runtimes, one of them for the iPhone Duo only."""
    top = version(sdk)[:2]
    ios = [r for r in runtimes if r.get("platform") == "iOS" and r.get("isAvailable") and version(r["version"])[:2] <= top]
    ios = [r for r in ios if any(d["name"] in devices(family) for d in r["supportedDeviceTypes"])]
    if not ios:
        raise SystemExit(f"ci-simulator: the image has no available iOS runtime at or below the iOS {sdk} SDK")
    return max(ios, key=lambda r: version(r["version"]))["bundlePath"]


def simctl(*args, timeout=60):
    return subprocess.run(["xcrun", "simctl", *args], capture_output=True, text=True, timeout=timeout)


def quietly(*args):
    """A cleanup call on a device that may itself be hung: a timeout or failure is only a warning."""
    try:
        simctl(*args, timeout=30)
    except subprocess.TimeoutExpired:
        print(f"::warning::simctl {' '.join(args)} hung past 30 s.")


def processes():
    """Every process on this Mac, as (pid, its parent's pid, command line)."""
    out = subprocess.run(["ps", "-Awwxo", "pid=,ppid=,command="], capture_output=True, text=True, timeout=30).stdout
    return [(int(pid), int(parent), what) for pid, parent, what in (line.split(None, 2) for line in out.splitlines() if len(line.split(None, 2)) == 3)]


def end(udid, ps=processes, kill=os.kill, nap=time.sleep):
    """Shut the device down and delete it. Where those hang the phone is still running, and beside the fresh one it leaves
    the runner's 3 cores too busy to answer a test (run 52054770835, #560). So kill its launchd_sim, which every process of
    a simulator is a child of, and those children. One that survives fails the step."""
    if os.environ.get("OURO_RECORD_SIMULATOR") == "1":
        shutdown_owned(owned_name(udid), udid)
        return
    quietly("shutdown", udid)
    quietly("delete", udid)

    def left():
        running = ps()
        roots = {pid for pid, _, what in running if "launchd_sim" in what and udid in what}
        return [pid for pid, parent, _ in running if pid in roots or parent in roots]

    if not alone_on_this_mac():
        return
    for _ in range(10):
        still = left()
        if not still:
            return
        print(f"::warning::{udid} still runs {len(still)} processes; killing them.")
        for pid in still:
            with contextlib.suppress(ProcessLookupError):
                kill(pid, signal.SIGKILL)
        nap(3)
    raise SystemExit(f"::error title=Simulator could not be stopped::{udid} is still running, so a fresh one would share this Mac with it. No app code ran.")


def alone_on_this_mac(environ=os.environ):
    """Whether this is a GitHub-hosted runner, which one job has to itself. A self-hosted runner's Mac is shared."""
    return environ.get("GITHUB_ACTIONS") == "true" and environ.get("RUNNER_ENVIRONMENT") == "github-hosted"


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
        root = simctl("getenv", udid, "IPHONE_SIMULATOR_ROOT").stdout.strip()
    except subprocess.TimeoutExpired:
        root = ""
    for kind in ("LaunchDaemons", "LaunchAgents") if root else ():
        for path in sorted(Path(root, "System/Library", kind).glob("*.plist")):
            try:
                files[plistlib.loads(path.read_bytes()).get("Label")] = str(path)
            except Exception:
                continue  # one unreadable file is one job left running
    return files


def off_file(udid):
    """Where a simulator's launchd keeps the jobs `launchctl disable` turned off. It reads it at every boot."""
    return Path(f"/private/var/tmp/com.apple.CoreSimulator.SimDevice.{udid}/disabled.plist")


def never_start(udid, jobs, file=off_file):
    """Before its first boot, on a hosted runner only: these jobs never start on this simulator. A simulator that ignores the
    file starts them as before, and `quiet` removes them."""
    if jobs and alone_on_this_mac():
        file(udid).parent.mkdir(parents=True, exist_ok=True)
        file(udid).write_bytes(plistlib.dumps({job: True for job in jobs}))


def unwanted(first_boot_jobs_too):
    keep = os.environ.get("OURO_KEEP_JOBS", "").split()
    return [job for job in [PUSH_DAEMON, *(FIRST_BOOT_JOBS if first_boot_jobs_too else [])] if job not in keep]


def quiet(label, udid, wanted, ask=ask, files=job_files, clock=time.monotonic, off=off_file):
    """Removes background jobs from a new simulator. For a hosted runner only: nobody else uses that Mac, and it is thrown away.
    `simctl boot --disabledJob` is accepted and does nothing. One bootout takes every job with a file at once, where removing
    them one by one takes seconds each. Its exit code says nothing (113 with every job gone), so launchd's own list decides.
    A job that stays costs time, not the run."""
    start = clock()
    never = set(plistlib.loads(off(udid).read_bytes())) if off(udid).exists() else set()

    def running():
        listed = ask(udid, "launchctl", "list")
        return None if listed is None else {line.split("\t")[-1] for line in listed.splitlines()} & set(wanted)

    before = left = running()
    there = [job for job in wanted if (job not in never if before is None else job in before)]
    known = files(udid) if there else {}
    paths = [known[job] for job in there if job in known]
    if paths:
        ask(udid, "launchctl", "bootout", "system", *paths)
        left = running()
    for job in sorted(left if left is not None else [job for job in there if job not in known]):
        if clock() - start > 300:
            break  # a machine this slow keeps the rest
        ask(udid, "launchctl", "remove", job, limit=30)
    left = running() if there and (left is None or left) else left
    said = "launchd gave no list, so nobody knows which jobs run" if left is None else f"still running: {', '.join(sorted(left)) or 'none'}"
    if PUSH_DAEMON not in wanted:
        daemon = "kept"
    elif left is None or before is None:
        daemon = "unknown, since launchd gave no list"
    else:
        daemon = "still running" if PUSH_DAEMON in left else "removed" if PUSH_DAEMON in before else "never started" if PUSH_DAEMON in never else "not found, so not removed"
    print(f"{label}: removed background jobs in {clock() - start:.0f} s; {said}; push daemon: {daemon}", flush=True)


def list_runtimes(run=simctl):
    try:
        out = run("list", "runtimes", "-j", timeout=LIST_LIMIT)
        if out.returncode == 0:
            return json.loads(out.stdout)["runtimes"]
        why = f"exited {out.returncode}: {out.stderr.strip()[-300:]}"
    except subprocess.TimeoutExpired:
        why = f"hung past {LIST_LIMIT} s"
    except (ValueError, KeyError, TypeError):
        why = "answered with output that isn't a runtime list"
    raise SystemExit(f"::error title=Simulator could not start::simctl list runtimes {why}. "
                     f"This machine's simulator service is not answering; no app code ran (#74).")


def create(name):
    if os.environ.get("OURO_RECORD_SIMULATOR") == "1":
        owner()
        path = ownership_path(name)
        if path.exists():
            owned(name)
    sdk = subprocess.run(["xcrun", "--sdk", "iphonesimulator", "--show-sdk-version"], capture_output=True, text=True,
                         check=True, timeout=60).stdout.strip()
    runtime = newest_ios_runtime(list_runtimes(), sdk)
    for device in devices():
        try:
            out = simctl("create", name, device, runtime, timeout=CREATE_LIMIT)
        except subprocess.TimeoutExpired:
            print(f"::warning title=Infrastructure retry::simctl create {device} on {runtime} hung past {CREATE_LIMIT} s; trying the next device type.")
            continue
        if out.returncode == 0 and out.stdout.strip():
            udid = out.stdout.strip()
            if os.environ.get("OURO_RECORD_SIMULATOR") == "1":
                record_created(name, udid, device, runtime)
            print(f"Using {device} on {runtime}: {udid}")
            return udid
    raise SystemExit(f"ci-simulator: could not create any of {devices()} on {runtime}")


def boot(udid):
    d = state_dir()
    log = open(d / f"{udid}.log", "ab")
    status = d / f"{udid}.status"
    # Detached, so it outlives this step: the build step runs while it boots.
    subprocess.Popen(
        ["sh", "-c", 'xcrun simctl boot "$1" || true; xcrun simctl bootstatus "$1" -b; echo $? > "$2"', "boot", udid, str(status)],
        stdout=log, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, start_new_session=True)


def wait_boot(udid, limit, clock=time.monotonic, nap=time.sleep):
    """The boot's exit code, or None if it has not finished within the limit."""
    status = state_dir() / f"{udid}.status"
    end = clock() + limit
    while clock() < end:
        if status.exists() and status.read_text().strip():
            return int(status.read_text().strip())
        nap(2)
    return None


def export(udid):
    env = os.environ.get("GITHUB_ENV")
    if env:
        with open(env, "a") as f:
            f.write(f"UDID={udid}\n")


def describe(code, limit):
    return f"no boot within {limit} s" if code is None else f"bootstatus exited {code}"


def booted(udid, first_boot_jobs_too):
    if os.environ.get("OURO_RECORD_SIMULATOR") == "1":
        owned_name(udid)
    print(f"{udid} booted", flush=True)
    if alone_on_this_mac():
        quiet(udid, udid, unwanted(first_boot_jobs_too))
    return 0


def main(argv):
    if argv == ["--selftest"]:
        return selftest()
    if len(argv) == 2 and argv[0] == "finish":
        return finish(argv[1])
    if len(argv) >= 2 and argv[0] == "start":
        udid = create(argv[1])
        export(udid)
        if argv[-1] == "--no-first-boot-jobs":
            never_start(udid, unwanted(True))
        boot(udid)
        return 0
    if len(argv) >= 2 and argv[0] == "wait":
        all_jobs = argv[-1] == "--no-first-boot-jobs"
        argv = argv[:-1] if all_jobs else argv
        name, limit = argv[1], int(argv[2]) if len(argv) > 2 else 300
        udid = os.environ["UDID"]
        if os.environ.get("OURO_RECORD_SIMULATOR") == "1":
            _, record = owned(name)
            if str(uuid.UUID(udid)) != record["created"][-1]["udid"]:
                raise ValueError("The current simulator contradicts this job's latest creation.")
        code = wait_boot(udid, limit)
        if code == 0:
            return booted(udid, all_jobs)
        tail = (state_dir() / f"{udid}.log").read_text(errors="replace")[-2000:]
        action = "Stopping" if os.environ.get("OURO_RECORD_SIMULATOR") == "1" else "Deleting"
        print(f"::warning title=Infrastructure retry::Simulator {udid}: {describe(code, limit)}. {action} it and booting a fresh one (spoonjoy-apple#218).")
        print(tail)
        end(udid)
        udid = create(name)
        export(udid)
        if all_jobs:
            never_start(udid, unwanted(True))
        boot(udid)
        code = wait_boot(udid, limit)
        if code == 0:
            return booted(udid, all_jobs)
        print((state_dir() / f"{udid}.log").read_text(errors="replace")[-2000:])
        print(f"::error title=Simulator did not boot::A fresh simulator also failed: {describe(code, limit)}. No app code ran.")
        return 1
    if len(argv) >= 2 and argv[0] == "quiet":
        return booted(argv[1], argv[-1] == "--no-first-boot-jobs")
    print(__doc__, file=sys.stderr)
    return 2


def check_quiet():
    """Every job asked for goes, one that stays is named, and `wait` removes the push daemon on a hosted runner alone."""
    assert not NEEDED & set(FIRST_BOOT_JOBS), f"tests need {sorted(NEEDED & set(FIRST_BOOT_JOBS))}"
    asked, up = [], set(FIRST_BOOT_JOBS) | {PUSH_DAEMON, "com.apple.SpringBoard"}
    files = {job: f"/x/{job}.plist" for job in up if job != "com.apple.PosterBoard"}

    def phone(udid, *what, limit=0, stuck=()):
        asked.append(what)
        if what[1] == "list":
            return "PID\tStatus\tLabel\n" + "".join(f"-\t0\t{job}\n" for job in up)
        gone = {what[2]} if what[1] == "remove" else {job for job, path in files.items() if path in what}
        up.difference_update(gone - set(stuck))
        return None  # as the real bootout: an error, with the jobs gone

    off = Path(tempfile.mkdtemp()) / "phone" / "disabled.plist"

    def said(keep=(), **more):
        text = io.StringIO()
        with contextlib.redirect_stdout(text):
            quiet("A", "a", [job for job in [PUSH_DAEMON, *FIRST_BOOT_JOBS] if job not in keep], files=lambda udid: files, off=lambda udid: off, **more)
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
    # One whose jobs never started is only looked at, and one that ignored the file loses them as before.
    hosted, globals()["alone_on_this_mac"] = alone_on_this_mac, lambda: False
    try:
        never_start("a", [PUSH_DAEMON], lambda udid: off)
        assert not off.exists(), "someone's own Mac keeps its simulators whole"
        globals()["alone_on_this_mac"] = lambda: True
        never_start("a", [PUSH_DAEMON, *FIRST_BOOT_JOBS], lambda udid: off)
    finally:
        globals()["alone_on_this_mac"] = hosted
    up.discard(PUSH_DAEMON), up.discard("com.apple.homed"), asked.clear()
    up.discard("com.apple.chronod")
    assert "still running: none; push daemon: never started" in said(ask=phone) and [what[1] for what in asked] == ["list"], asked
    asked.clear()
    assert "nobody knows" in said(ask=lambda *a, **k: asked.append(a[2])) and asked == ["list"], "a phone too slow to list them isn't asked 59 times more"
    up.update([PUSH_DAEMON, "com.apple.homed"])
    assert "still running: none; push daemon: removed" in said(ask=phone) and up == {"com.apple.SpringBoard"}, up
    off.unlink()
    up.add(PUSH_DAEMON)
    files.clear()
    assert "push daemon: removed" in said(ask=phone) and PUSH_DAEMON not in up, "without its file it goes by name"

    was, did = {name: globals()[name] for name in ("quiet", "alone_on_this_mac", "wait_boot")}, []
    os.environ["UDID"] = "a"
    try:
        for alone in (True, False):
            globals().update(quiet=lambda label, udid, wanted: did.append((udid, wanted)), alone_on_this_mac=lambda: alone, wait_boot=lambda *a: 0)
            with contextlib.redirect_stdout(io.StringIO()):
                assert main(["wait", "any"]) == main(["wait", "any", "240", "--no-first-boot-jobs"]) == main(["quiet", "b"]) == 0
            assert did == [("a", [PUSH_DAEMON]), ("a", [PUSH_DAEMON, *FIRST_BOOT_JOBS]), ("b", [PUSH_DAEMON])], "someone's own Mac keeps its simulators whole"
        did.clear()
        with contextlib.redirect_stdout(io.StringIO()):
            globals().update(alone_on_this_mac=lambda: True)
            main(["quiet", "b", "--no-first-boot-jobs"])
        assert did == [("b", [PUSH_DAEMON, *FIRST_BOOT_JOBS])], "a rebooted phone loses them again"
        did.clear()
        os.environ["OURO_KEEP_JOBS"] = "com.apple.chronod\n"
        globals().update(alone_on_this_mac=lambda: True)
        with contextlib.redirect_stdout(io.StringIO()):
            main(["wait", "any", "240", "--no-first-boot-jobs"])
        assert did == [("a", [PUSH_DAEMON, *(job for job in FIRST_BOOT_JOBS if job != "com.apple.chronod")])], "an app keeps the job it names"
    finally:
        globals().update(was)
        del os.environ["UDID"]
        os.environ.pop("OURO_KEEP_JOBS", None)


def check_end():
    """A phone that outlives its cleanup is killed with its children, another phone's processes are not, and one that survives fails."""
    was = {name: globals()[name] for name in ("quietly", "alone_on_this_mac")}
    globals().update(quietly=lambda *a: None, alone_on_this_mac=lambda: True)
    up = {1: (0, "launchd"), 10: (1, "launchd_sim /x/OLD/data"), 11: (10, "SpringBoard"), 20: (1, "launchd_sim /x/NEW/data"), 21: (20, "SpringBoard")}
    ps = lambda: [(pid, *what) for pid, what in up.items()]
    try:
        with contextlib.redirect_stdout(io.StringIO()):
            end("OLD", ps, lambda pid, how: up.pop(pid), lambda s: None)
            assert set(up) == {1, 20, 21}, up
            try:
                end("NEW", ps, lambda pid, how: None, lambda s: None)
                raise AssertionError("a phone that can't be killed must fail")
            except SystemExit as e:
                assert "NEW is still running" in str(e)
            globals()["alone_on_this_mac"] = lambda: False
            end("NEW", ps, lambda pid, how: up.pop(pid), lambda s: None)
            assert 21 in up, "on someone's own Mac nothing is killed"
    finally:
        globals().update(was)


def selftest():
    # The shard running this names its own family (iPad, Duo); the phone cases below need the default.
    os.environ.pop("OURO_SIM_FAMILY", None)
    phone = [{"name": "iPhone 17 Pro"}]
    runtimes = [
        {"platform": "iOS", "isAvailable": True, "version": "26.2", "bundlePath": "iOS-26-2", "supportedDeviceTypes": phone},
        {"platform": "iOS", "isAvailable": True, "version": "26.10", "bundlePath": "iOS-26-10", "supportedDeviceTypes": phone},
        {"platform": "iOS", "isAvailable": False, "version": "27.0", "bundlePath": "iOS-27-0", "supportedDeviceTypes": phone},
        {"platform": "watchOS", "isAvailable": True, "version": "30.0", "bundlePath": "watchOS-30", "supportedDeviceTypes": []},
    ]
    assert devices("iPhone") == DEVICES and devices("iPad") == IPAD_DEVICES and devices("Duo") == DUO_DEVICES, "the family picks the device types"
    os.environ["OURO_SIM_DEVICE"] = "iPhone 18 Pro Max | iPhone 17 Pro Max"
    assert devices() == ["iPhone 18 Pro Max", "iPhone 17 Pro Max"] and devices("Duo") == DUO_DEVICES, "a named phone comes first"
    del os.environ["OURO_SIM_DEVICE"]
    assert devices() == DEVICES, "no named phone and no family, the iPhones"
    os.environ["OURO_SIM_FAMILY"] = "iPad"
    assert devices() == IPAD_DEVICES, "no named phone, the family's"
    del os.environ["OURO_SIM_FAMILY"]
    try:
        devices("ipad")
        raise AssertionError("an unknown family must fail")
    except SystemExit:
        pass
    assert newest_ios_runtime(runtimes, "26.10") == "iOS-26-10", "numeric, available, iOS only"
    assert newest_ios_runtime(runtimes, "26.2") == "iOS-26-2", "never newer than the SDK"
    assert newest_ios_runtime(runtimes, "26.10.1") == "iOS-26-10", "patch versions don't matter"
    duo = [{"platform": "iOS", "isAvailable": True, "version": "27.1", "bundlePath": "iOS-27-1", "supportedDeviceTypes": phone},
           {"platform": "iOS", "isAvailable": True, "version": "27.1", "bundlePath": "iOS-27-1-Duo", "supportedDeviceTypes": [{"name": "iPhone Duo"}]}]
    assert newest_ios_runtime(duo, "27.1", "Duo") == "iOS-27-1-Duo", "the Duo needs a runtime that lists it"
    assert newest_ios_runtime(duo, "27.1") == newest_ios_runtime(duo[::-1], "27.1") == "iOS-27-1", "an iPhone never gets the Duo's"
    os.environ["OURO_SIM_DEVICE"] = "iPhone Duo"
    assert newest_ios_runtime(duo, "27.1") == "iOS-27-1-Duo", "a phone asked for by name gets a runtime that lists it (poopalz run 51321932003)"
    del os.environ["OURO_SIM_DEVICE"]
    try:
        newest_ios_runtime(runtimes[2:], "30.0")
        raise AssertionError("no runtime must fail")
    except SystemExit:
        pass
    os.environ["RUNNER_TEMP"] = tempfile.mkdtemp()
    now = [0.0]
    clock, nap = (lambda: now[0]), (lambda s: now.__setitem__(0, now[0] + s))
    assert wait_boot("hung", 10, clock, nap) is None, "a hang times out"
    (state_dir() / "ok.status").write_text("0\n")
    assert wait_boot("ok", 10, clock, nap) == 0
    (state_dir() / "abort.status").write_text("134\n")
    assert wait_boot("abort", 10, clock, nap) == 134
    assert describe(None, 300) == "no boot within 300 s" and describe(142, 300) == "bootstatus exited 142"
    ok = subprocess.CompletedProcess([], 0, json.dumps({"runtimes": runtimes}), "")
    assert list_runtimes(lambda *a, timeout: ok) == runtimes

    def hung(*args, timeout):
        raise subprocess.TimeoutExpired(args, timeout)
    for answer, why in ((hung, "hung past"), (lambda *a, timeout: subprocess.CompletedProcess([], 0, "", ""), "isn't a runtime list"),
                        (lambda *a, timeout: subprocess.CompletedProcess([], 1, "", "service gone"), "service gone")):
        try:
            list_runtimes(answer)
            raise AssertionError(f"{why}: must fail")
        except SystemExit as e:
            assert why in str(e) and "no app code ran (#74)" in str(e), e
    check_quiet()
    check_end()
    print("ci-simulator: selftest passed")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
