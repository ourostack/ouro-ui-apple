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


import shutil
MARK = "com.apple.voicebankingd"
sim = Path.home() / "Library/Developer/CoreSimulator"
a = new("where"); boot(a)
stamp = Path(os.environ["RUNNER_TEMP"]) / "stamp"; stamp.write_text("")
for j in want: sh("xcrun", "simctl", "spawn", a, "launchctl", "disable", f"system/{j}", limit=60)
say("disabled all")
def holds(*roots):
    out, _, _ = sh("sudo", "find", *roots, "-xdev", "-type", "f", "-newer", str(stamp), "-size", "-2000k", "-exec", "grep", "-la", MARK, "{}", "+", limit=300)
    return [l for l in out.splitlines() if l.startswith("/")]
found = holds(str(sim), "/private/var/db", "/private/var/folders", "/private/var/run", "/private/var/tmp", "/private/tmp", str(Path.home() / "Library/Caches"), "/Library/Developer")
say("files naming a disabled job", found)
off(a); after = holds(str(sim), "/private/var/db", "/private/var/folders", "/private/var/run", "/private/var/tmp", "/private/tmp", "/Library/Developer"); say("and once it is shut down", after)
for f in dict.fromkeys(found + after):
    out, code, _ = sh("sudo", "plutil", "-p", f); print(f, code, out[:300], flush=True); print(sh("ls", "-la", f)[0], flush=True)
mine = [f for f in dict.fromkeys(after + found) if a in f and Path(f).exists() and f.endswith(".plist")]
b = new("seeded")
for f in mine:
    to = Path(f.replace(a, b)); to.parent.mkdir(parents=True, exist_ok=True); shutil.copy2(f, to); say("copied to", to)
boot(b); there = listed(b, "first boot, seeded"); time.sleep(60); listed(b, "60 s later"); print(there[:9], flush=True)
off(b); boot(b); listed(b, "seeded, restarted"); off(b)
