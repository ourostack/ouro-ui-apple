"""Throwaway: which of the jobs turned off before the first boot does the keyboard need?"""
import importlib.util, os, subprocess, sys, time
spec = importlib.util.spec_from_file_location("sim", "scripts/ci-simulator.py")
sim = importlib.util.module_from_spec(spec); spec.loader.exec_module(sim)
ALL = [sim.PUSH_DAEMON, *sim.FIRST_BOOT_JOBS]
CLASS = "OuroFeelFixtureUITests/FeelCatchesTests/"
CHAT, WALK = "testAChatReadsWellWithTheKeyboardUp", "testTheKeyboardIsNotWalked"
BEGAN, LIMIT = time.monotonic(), 285 * 60
runs, seen = 0, {}

def say(text):
    print(f"[find-job {(time.monotonic() - BEGAN) / 60:.0f} min] {text}", flush=True)
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as f: f.write(text + "\n\n")

def short(jobs): return " ".join(j.removeprefix("com.apple.") for j in jobs) or "none"

def works(keep, tests=(CHAT,)):
    """Whether every test passes on a new simulator that keeps these jobs. None when no simulator booted."""
    global runs
    key = (frozenset(keep), tests)
    if key in seen: return seen[key]
    if time.monotonic() - BEGAN > LIMIT: raise SystemExit("out of time")
    os.environ["OURO_KEEP_JOBS"] = " ".join(keep)
    for _ in range(3):
        runs += 1
        udid = sim.create(f"find-{runs}")
        sim.never_start(udid, sim.unwanted(True)); sim.boot(udid)
        if sim.wait_boot(udid, 420) == 0: break
        say("no boot, trying another simulator"); sim.end(udid)
    else: raise SystemExit("no simulator booted in three goes")
    sim.booted(udid, True)
    log, t = f".build/find/{runs}.log", time.monotonic()
    with open(log, "w") as f:
        try:
            subprocess.run(["xcodebuild", "test-without-building", "-xctestrun", os.environ["XCTESTRUN"], "-destination", f"id={udid}",
                            *[f"-only-testing:{CLASS}{x}" for x in tests]], stdout=f, stderr=subprocess.STDOUT, timeout=420 * len(tests))
            end = ""
        except subprocess.TimeoutExpired: end = " (stopped: too long)"
    text = open(log).read()
    ok = all(f"{x}]' passed" in text for x in tests)
    why = "" if ok else " | ".join(sorted({l.split(" : ")[-1][:120] for l in text.splitlines() if ": error: -[" in l}))
    say(f"run {runs}: {len(keep)} jobs kept [{short(keep)}], {len(tests)} test(s): {'PASSED' if ok else 'FAILED'} in {time.monotonic() - t:.0f} s{end} {why}")
    sim.end(udid)
    seen[key] = ok
    return ok

def smallest(jobs):
    """ddmin: a smallest set of kept jobs that passes, given that all of `jobs` do."""
    n = 2
    while len(jobs) > 1:
        size = -(-len(jobs) // n)
        parts = [jobs[i:i + size] for i in range(0, len(jobs), size)]
        hit = next((p for p in parts if works(p)), None)
        if hit: jobs, n = hit, 2; continue
        if len(parts) > 2:
            hit = next((r for p in parts if works(r := [j for j in jobs if j not in p])), None)
            if hit: jobs, n = hit, max(n - 1, 2); continue
        if n >= len(jobs): break
        n = min(len(jobs), 2 * n)
    return jobs

os.makedirs(".build/find", exist_ok=True)
order = ALL if sys.argv[1] == "forward" else ALL[::-1]
if works([]): raise SystemExit("It passes with every job off, so this can't tell them apart on this Mac")
first = [j for j in order if j in ("com.apple.siriinferenced", "com.apple.assistantd")]
if works(first): found = smallest(first)
elif works(order): found = smallest([j for j in order])
else: raise SystemExit("It fails with every job kept too, so the jobs aren't the cause")
say(f"FOUND: {short(found)}")
for _ in range(2): works.__globals__["seen"].clear(); works(found, (CHAT, WALK))
