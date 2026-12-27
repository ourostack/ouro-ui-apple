"""Which way keeps a new simulator's first-day jobs from running (#560)? Prints times and what launchd still lists."""
import importlib.util, os, subprocess, sys, time
from pathlib import Path
spec = importlib.util.spec_from_file_location("c", "scripts/ci-simulator.py"); c = importlib.util.module_from_spec(spec); spec.loader.exec_module(c)
want = [c.PUSH_DAEMON, *c.FIRST_BOOT_JOBS]
device, begun = sys.argv[1], time.monotonic()
def say(*a): print(f"[{time.monotonic() - begun:6.0f}s load {os.getloadavg()[0]:.0f}]", *a, flush=True)
def sh(*a, limit=400):
    t = time.monotonic()
    try: r = subprocess.run(a, capture_output=True, text=True, timeout=limit, stdin=subprocess.DEVNULL); out, code = r.stdout + r.stderr, r.returncode
    except subprocess.TimeoutExpired: out, code = "", "TIMED OUT"
    return out.strip(), code, time.monotonic() - t
def new(name):
    runtime = sorted((r for r in __import__("json").loads(sh("xcrun", "simctl", "list", "runtimes", "-j")[0])["runtimes"] if r["isAvailable"] and r["platform"] == "iOS"), key=lambda r: [int(x) for x in r["version"].split(".")])[-1]
    udid, code, _ = sh("xcrun", "simctl", "create", name, device, runtime["identifier"]); say("made", name, runtime["version"], udid, code); return udid
def boot(u, *extra):
    out, code, t = sh("xcrun", "simctl", "boot", u, *extra); _, code2, t2 = sh("xcrun", "simctl", "bootstatus", u, "-b"); say(f"boot {code}/{code2} in {t + t2:.0f} s", out[:200])
def listed(u, what):
    out, code, t = sh("xcrun", "simctl", "spawn", u, "launchctl", "list", limit=150)
    rows = {l.split("\t")[-1]: l.split("\t")[0] for l in out.splitlines() if "\t" in l}; there = [j for j in want if j in rows]
    say(f"{what}: listed {len(there)} of {len(want)}, with a process {sum(rows[j] != '-' for j in there)}; launchd answered {code} in {t:.0f} s"); return there
def off(u): _, code, t = sh("xcrun", "simctl", "shutdown", u); say(f"shutdown {code} in {t:.0f} s")

a = new("disable-then-restart"); boot(a); listed(a, "fresh")
_, code, t = sh("xcrun", "simctl", "spawn", a, "/bin/sh", "-c", "true"); say("a shell in the simulator:", code)
t0, bad = time.monotonic(), []
for j in want:
    out, code, t = sh("xcrun", "simctl", "spawn", a, "launchctl", "disable", f"system/{j}", limit=60)
    if code != 0: bad.append((j, code, out[:120]))
say(f"disable: {len(want) - len(bad)} of {len(want)} accepted in {time.monotonic() - t0:.0f} s", bad[:3])
out, code, _ = sh("xcrun", "simctl", "spawn", a, "launchctl", "print-disabled", "system"); say("print-disabled", code, out.count("disabled") , out[:400])
data = Path.home() / "Library/Developer/CoreSimulator/Devices" / a
for p in data.rglob("*disabled*"): say("file", p.relative_to(data), p.stat().st_size, p.read_text(errors="replace")[:300] if p.is_file() else "")
off(a); boot(a); listed(a, "after a restart"); time.sleep(30); listed(a, "30 s later"); off(a)

b = new("disabledJob"); boot(b, *[f"--disabledJob={j}" for j in want]); listed(b, "booted with --disabledJob"); off(b)

d = new("bootout-in-tens"); boot(d); files = c.job_files(d); have = [j for j in want if j in files]; say("jobs with a file", len(have))
for i in range(0, len(have), 10):
    part = have[i:i + 10]; out, code, t = sh("xcrun", "simctl", "spawn", d, "launchctl", "bootout", "system", *[files[j] for j in part], limit=120); say(f"bootout {i}..{i + len(part)}: {code} in {t:.0f} s", part[0], "to", part[-1])
listed(d, "after bootout in tens"); off(d)
