"""PROBE: does killing a simulator's launchd_sim and its children stop the whole phone, mid-boot and booted?"""
import importlib.util, os, subprocess, sys, time
spec = importlib.util.spec_from_file_location("sim", "scripts/ci-simulator.py"); sim = importlib.util.module_from_spec(spec); spec.loader.exec_module(sim)
def tree(udid):
    ps = sim.processes(); roots = {p for p, _, w in ps if "launchd_sim" in w and udid in w}
    return roots, [w for p, q, w in ps if p in roots or q in roots]
def inside():  # every process that runs from a simulator runtime, whoever its parent is
    return [(p, q, w[:150]) for p, q, w in sim.processes() if "simruntime" in w or "launchd_sim" in w]
real = sim.quietly
for when in ("mid-boot", "booted"):
    udid = sim.create("leftover"); sim.boot(udid)
    if when == "booted": print("bootstatus", sim.wait_boot(udid, 600))
    else: time.sleep(45)
    roots, kids = tree(udid)
    print(f"== {when}: {len(roots)} launchd_sim, {len(kids)} in its tree, {len(inside())} from the runtime")
    sim.quietly = lambda *a: print("pretending simctl", *a, "hung")
    t = time.time(); sim.end(udid); print(f"end took {time.time()-t:.1f} s"); sim.quietly = real
    time.sleep(10); print(f"after: {len(tree(udid)[1])} in its tree, from the runtime: {inside()[:12]}")
    print("simctl says", [l.strip() for l in sim.simctl("list", "devices").stdout.splitlines() if udid in l])
udid = sim.create("fresh"); sim.boot(udid); t = time.time(); print("a fresh phone: bootstatus", sim.wait_boot(udid, 600), f"in {time.time()-t:.0f} s")
t = time.time(); sim.end(udid); print(f"the usual end took {time.time()-t:.1f} s; from the runtime: {len(inside())}")
