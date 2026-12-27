import subprocess, sys, pathlib, json
# Runs each release's own scripts/ci-ui-infra.sh over real failed results, with their failures written as Poopalz's job writes them.
base = pathlib.Path(sys.argv[1])
for run in sorted(p for p in base.iterdir() if p.is_dir()):
    b = run.with_suffix(".xcresult"); run.rename(b)
    s = json.loads(subprocess.run(["xcrun", "xcresulttool", "get", "test-results", "summary", "--path", str(b)], capture_output=True, text=True).stdout)
    fails = s.get("testFailures", [])
    log = pathlib.Path(run.name + ".txt")
    log.write_text("".join(f"{f['targetName']}: error: -[{f['testIdentifierString']}] : {f['failureText']}\n" for f in fails))
    print("SEE| failures", run.name, log.read_text()[:900])
    for v in ["v1.21.1", "v1.21.2"]:
        r = subprocess.run(["sh", f"kit-{v}/scripts/ci-ui-infra.sh", str(log), str(b)], capture_output=True, text=True)
        print("SEE| lost", run.name, v, "exit", r.returncode, r.stdout.strip()[:300], r.stderr.strip()[:200])
