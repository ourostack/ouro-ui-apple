#!/usr/bin/env python3
"""CI only: an iPhone simulator (an iPad with OURO_SIM_FAMILY=iPad, an iPhone Duo with Duo) that boots while the build runs.

    python3 -I scripts/ci-simulator.py start <name>      # create one, start booting it, write UDID to $GITHUB_ENV
    python3 -I scripts/ci-simulator.py wait <name> [s]   # wait for $UDID to finish booting (default 300 s)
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
"Infrastructure retry". A second failure fails the step. `simctl create` has its own 90 s limit and cleanup calls 30 s,
for the same reason. `simctl list runtimes` gets 120 s: a fresh runner's CoreSimulator is slow to start, not broken. It
answered on 24 of 24 runners, most in 4 to 7 s and the slowest in 49 s (run 51282972170). Restarting it at 20 s, as this
once did, threw that start away and called the runner broken (#74, #231). One that never answers is requeued on a fresh
runner (scripts/ci-broken-runner.sh).
Worst case for `wait <name> 240`: boot 240 + cleanup 60 + list 120 + create 270 + boot 240 = 930 s, inside a
16-minute step limit; an iPad has a fourth device type to try, so 1020 s, inside 18 minutes.
"""
import json
import os
import subprocess
import sys
import tempfile
import time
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


def state_dir():
    d = Path(os.environ.get("RUNNER_TEMP") or tempfile.gettempdir()) / "ci-simulator"
    d.mkdir(parents=True, exist_ok=True)
    return d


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
        print(f"::warning::simctl {' '.join(args)} hung past 30 s; going on with a fresh device.")


def alone_on_this_mac(environ=os.environ):
    """Whether this is a GitHub-hosted runner, which one job has to itself. A self-hosted runner's Mac is shared."""
    return environ.get("GITHUB_ACTIONS") == "true" and environ.get("RUNNER_ENVIRONMENT") == "github-hosted"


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


def main(argv):
    if argv == ["--selftest"]:
        return selftest()
    if len(argv) >= 2 and argv[0] == "start":
        udid = create(argv[1])
        export(udid)
        boot(udid)
        return 0
    if len(argv) >= 2 and argv[0] == "wait":
        name, limit = argv[1], int(argv[2]) if len(argv) > 2 else 300
        udid = os.environ["UDID"]
        code = wait_boot(udid, limit)
        if code == 0:
            print(f"{udid} booted")
            return 0
        tail = (state_dir() / f"{udid}.log").read_text(errors="replace")[-2000:]
        print(f"::warning title=Infrastructure retry::Simulator {udid}: {describe(code, limit)}. Deleting it and booting a fresh one (spoonjoy-apple#218).")
        print(tail)
        quietly("shutdown", udid)
        quietly("delete", udid)
        udid = create(name)
        export(udid)
        boot(udid)
        code = wait_boot(udid, limit)
        if code == 0:
            print(f"{udid} booted")
            return 0
        print((state_dir() / f"{udid}.log").read_text(errors="replace")[-2000:])
        print(f"::error title=Simulator did not boot::A fresh simulator also failed: {describe(code, limit)}. No app code ran.")
        return 1
    print(__doc__, file=sys.stderr)
    return 2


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
    print("ci-simulator: selftest passed")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
