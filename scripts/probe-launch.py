"""Probe only, never merged (#502): which removed job makes every app launch wait 10 s?"""
import glob, importlib.util, os, re, subprocess, sys, time
spec = importlib.util.spec_from_file_location("s", "scripts/ci-simulator.py"); s = importlib.util.module_from_spec(spec); spec.loader.exec_module(s)
udid, xct = os.environ["UDID"], glob.glob(os.getcwd() + "/.build/gallery/Build/Products/*.xctestrun")[0]
APP, TEST = "bot.ouro.hx.gallery", "OuroHXGalleryUITests/KeptPlaceTests/testThePageStaysWhereItWasScrolledWhenTheLayoutIsSwapped"
t0 = time.time()
def say(*a): print(f"PROBE {time.time()-t0:6.0f}s", *a, flush=True)
def launch(label):
    r = subprocess.run(["xcodebuild", "test-without-building", "-xctestrun", xct, "-destination", f"id={udid}", f"-only-testing:{TEST}"], capture_output=True, text=True).stdout
    L = [(float(a), b) for a, b in re.findall(r"t =\s+([\d.]+)s (.*)", r)]
    took, since = [], None
    for at, what in L:
        if what.strip().startswith("Launch " + APP): since = at
        elif since is not None and "Setting up automation session" in what: took.append(round(at - since, 1)); since = None
    if not took: print("   NO LAUNCH SEEN", r[-1500:])
    a = time.time(); subprocess.run(["xcrun", "simctl", "launch", "--terminate-running-process", udid, APP], capture_output=True)
    subprocess.run(["xcrun", "simctl", "terminate", udid, APP], capture_output=True)
    say(f"{label}: XCUITest launch {took} s, simctl launch {time.time()-a:.1f} s, load {os.getloadavg()[0]:.0f}")
    return max(took or [0]) > 8
def loglines():
    out = s.ask(udid, "log", "show", "--last", "40s", "--style", "compact", "--predicate", 'process IN {"SpringBoard","testmanagerd","runningboardd","OuroHXGallery"} AND (eventMessage CONTAINS[c] "timed out" OR eventMessage CONTAINS[c] "timeout" OR eventMessage CONTAINS[c] "invalidat" OR eventMessage CONTAINS[c] "lookup")') or ""
    for l in out.splitlines()[:60]: print("   LOG", l[:260])
files = s.job_files(udid)
def listed(): return {l.split("\t")[-1] for l in (s.ask(udid, "launchctl", "list") or "").splitlines()}
def remove(jobs):
    p = [files[j] for j in jobs if j in files]
    if p: s.ask(udid, "launchctl", "bootout", "system", *p)
    for j in set(jobs) & listed(): s.ask(udid, "launchctl", "remove", j, limit=30)
def back(jobs):
    p = [files[j] for j in jobs if j in files]
    if p: s.ask(udid, "launchctl", "bootstrap", "system", *p)
launch("warm-up"); launch("every job")
wanted = [j for j in [s.PUSH_DAEMON, *s.FIRST_BOOT_JOBS] if j in listed()]
say(len(wanted), "jobs")
guilty = []
suspects = ["com.apple." + j for j in "gamed intelligenceplatformd modelmanagerd newsd familycircled findmy.findmylocated".split()]
remove([j for j in wanted if j not in suspects])
if launch("only the six suspects left running"): say("one of the other 52 is guilty"); loglines()
for j in suspects:
    remove([j])
    if launch(f"  also without {j}"):
        guilty.append(j); say("GUILTY", j); loglines(); back([j])
        if launch(f"  {j} put back"): say("putting it back did not help")
say("guilty:", guilty, "still running:", sorted(set(wanted) & listed()))
for n in range(3): launch(f"final {n}, all removed but the guilty")
remove(guilty); launch("the guilty removed again")
