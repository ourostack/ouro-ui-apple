import subprocess, sys, pathlib
# Runs each release's own scripts/ci-ui-infra.sh over real failed results.
base = pathlib.Path(sys.argv[1])
for run in sorted(p for p in base.iterdir() if p.is_dir()):
    logs = [p for p in run.rglob("*.log")]
    for b in run.rglob("*.xcresult"):
        near = [l for l in logs if l.parent == b.parent] or logs
        for l in near:
            for v in ["v1.21.1", "v1.21.2"]:
                r = subprocess.run(["sh", f"kit-{v}/scripts/ci-ui-infra.sh", str(l), str(b)], capture_output=True, text=True)
                print("SEE| lost", run.name, b.name, l.name, v, "exit", r.returncode, r.stdout.strip()[:300], r.stderr.strip()[:200])
