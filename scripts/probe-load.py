"""Probe only, never merged: every 2 s, what the Mac and its simulator are doing."""
import re, subprocess, sys, time
def out(*a): return subprocess.run(a, capture_output=True, text=True).stdout
def cpu():
    r = {}
    for l in out("ps", "-Axo", "pid=,time=,comm=").splitlines():
        m = re.match(r"\s*(\d+)\s+(?:(\d+)-)?(?:(\d+):)?(\d+):([\d.]+)\s+(.*)", l)
        if m: r[m[1]] = (int(m[2] or 0)*86400 + int(m[3] or 0)*3600 + int(m[4])*60 + float(m[5]), m[6])
    return r
def vm():
    s = out("vm_stat"); g = lambda k: int(re.search(k + r':\s+(\d+)', s)[1])
    return g('"?Pageins"?'), g("Swapins"), g("Swapouts"), g("Compressions"), g("Pages free")
sim = lambda c: "/CoreSimulator/" in c or "simruntime" in c.lower()
old, ov, ot = cpu(), vm(), time.time()
print("utc sim% rest% simprocs newsim load pageins/s swapin/s swapout/s compress/s freeMB | busiest", flush=True)
while True:
    time.sleep(2)
    new, nv, nt = cpu(), vm(), time.time(); d = nt - ot
    use = sorted(((t - old.get(p, (0, ""))[0], c) for p, (t, c) in new.items()), reverse=True)
    s = sum(u for u, c in use if sim(c)); r = sum(u for u, c in use) - s
    fresh = sum(1 for p, (t, c) in new.items() if p not in old and sim(c))
    print(time.strftime("%H:%M:%S", time.gmtime()), round(s/d*100), round(r/d*100), sum(1 for t, c in new.values() if sim(c)), fresh,
          out("sysctl", "-n", "vm.loadavg").split()[1], *[round((nv[i]-ov[i])/d) for i in range(4)], nv[4]*16//1024, "|",
          " ".join(f"{c.rsplit('/',1)[-1][:22]}:{round(u/d*100)}" for u, c in use[:5]), flush=True)
    old, ov, ot = new, nv, nt
