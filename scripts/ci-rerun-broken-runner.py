#!/usr/bin/env python3
"""CI only: rerun a CI or accessibility pass run's failed jobs once when every failure was a runner's: its simulator service was broken (#74), or GitHub lost it (#57).

    python3 -I scripts/ci-rerun-broken-runner.py <run id>     # GH_TOKEN and GH_REPO set; called by rerun-broken-runner.yml
    python3 -I scripts/ci-rerun-broken-runner.py --selftest

When `simctl list runtimes` never answers, `ci-simulator.py` fails the job with "no app code ran (#74)". On 2026-11-15
that happened four times in one morning, and each one waited for a person to rerun the job. A runner that GitHub loses
runs no step that could say so: GitHub fails the job with its own annotation.

This reruns the failed jobs on fresh runners, once (the run's first attempt only), and only when every failed job
either carries that line or fails because one that did failed (the required checks in SUMMARIES, and Mac jobs that never ran, #779).
Another failure, cancellation or timeout blocks the rerun (#357). Jobs that never got a Mac because ci-stop-failed-run.py ended
the run for a newer one don't: they run again with the rest (#779).

Since #74's requeue, a gallery or Ouro Feel shard on a broken runner doesn't fail: it ends at once and its requeue job
runs it on a fresh runner within the same run (scripts/ci-broken-runner.sh, scripts/ci-requeue-plan.py). This is the
next layer: a requeued shard that lands on a second broken runner fails with the line above, and so do the X-ray lanes.
"""
import json
import re
import subprocess
import sys

# ci-simulator.py's own lines, ci-broken-runner.sh's for a requeued shard on a second bad runner, and GitHub's for a runner it lost.
MARK = re.compile(r"no app code ran \(#74\)|A fresh simulator also failed: .*No app code ran|not the app; rerun it on a fresh runner \(#74\)|The hosted runner lost communication with the server")
# A Mac job that never ran because the run had already failed (ci-stop-failed-run.py): the rerun runs it with the rest.
STOPPED = re.compile(r"Not run: this main run had already failed \(")
# That script's line when it ended the run, in the annotations of the job that did.
ENDED = re.compile(r"Ended this failed main run for the newer one waiting")
WATCH = "End this main run once it has failed (#779)"
# Required checks that fail only because a job they wait for failed.
SUMMARIES = {"Gallery UI tests, the component claims (free macos-26, Xcode 26)", "Ouro Feel catches every genre's bug (free macos-26, Xcode 26)", "Core provenance"}


def decide(failed):
    """`failed`: [(job name, log text)]. Returns (rerun?, reason)."""
    if not failed:
        return False, "no failed jobs"
    broken = [name for name, log in failed if MARK.search(log)]
    other = [name for name, log in failed if not MARK.search(log) and not STOPPED.search(log) and name not in SUMMARIES and not name.startswith(WATCH)]
    if not broken:
        return False, "no job failed on a broken or lost runner"
    if other:
        return False, "other jobs failed too, so the run is left for a person: " + "; ".join(other)
    return True, "a broken or lost runner stopped: " + "; ".join(broken)


def gh(*args):
    return subprocess.run(["gh", *args], check=True, capture_output=True, text=True).stdout


def evidence(repo, job_id):
    """The job's annotations, then its log. Annotations exist as soon as the job ends; a log GitHub hasn't stored yet
    reads as empty, which once read a broken runner as no broken runner at all (#201)."""
    text = []
    for path in (f"{repo}/check-runs/{job_id}/annotations", f"{repo}/actions/jobs/{job_id}/logs"):
        try:
            got = gh("api", path, *(["--jq", ".[].message"] if path.endswith("annotations") else []))
        except subprocess.CalledProcessError:
            continue
        text.append(got)
        if MARK.search(got) or STOPPED.search(got):
            break
    return "\n".join(text)


def main(run_id):
    repo = "repos/{owner}/{repo}"
    jobs = json.loads(gh("api", "--paginate", f"{repo}/actions/runs/{run_id}/attempts/1/jobs", "--jq", "[.jobs[]|{id, name, conclusion, runner_id}]"))
    ended = any(ENDED.search(evidence(repo, job["id"])) for job in jobs if job["name"].startswith(WATCH) and job["conclusion"] != "skipped")
    # GitHub's rerun-failed-jobs can also restart cancelled jobs (#357).
    interrupted = [f"{job['name']} ({job['conclusion']})" for job in jobs
                   if job["conclusion"] in ("cancelled", "timed_out") and not (ended and not job["runner_id"])]
    if interrupted:
        print("Not rerunning: " + "; ".join(interrupted))
        return
    failed = []
    for job in jobs:
        if job["conclusion"] != "failure":
            continue
        failed.append((job["name"], evidence(repo, job["id"])))
    rerun, why = decide(failed)
    print(("Rerunning the failed jobs: " if rerun else "Not rerunning: ") + why)
    if rerun:
        gh("api", "-X", "POST", f"{repo}/actions/runs/{run_id}/rerun-failed-jobs")


def selftest():
    from contextlib import redirect_stdout
    from io import StringIO
    from unittest.mock import patch

    hung = "##[error]simctl list runtimes hung past 30 s, 3 times, with CoreSimulator restarted between. This runner's simulator service is broken; no app code ran (#74)."
    shard = "Gallery UI shard 4 of 4 on iPhone (free macos-26, Xcode 26)"
    summary = "Gallery UI tests, the component claims (free macos-26, Xcode 26)"
    assert decide([(shard, hung), (summary, "")])[0], "a broken runner and its summary are rerun"
    assert decide([("Ouro Feel shard 1 of 3 (free macos-26, Xcode 26)", hung)])[0], "a Feel shard too"
    slow = "##[error]Ouro Feel shard 2: FeelCatchesTests/testX ran 535 s, 26 times its measured 20.6 s: the runner is too slow, on the fresh runner this shard was requeued on too. The runner failed, not the app; rerun it on a fresh runner (#74)."
    assert decide([("Ouro Feel shard 2 of 3, requeued on a fresh runner (free macos-26, Xcode 26)", slow)])[0], "a second slow runner too"
    printed = subprocess.run(["sh", "scripts/ci-broken-runner.sh", "Gallery on an iPhone Duo: The Mac stalled"], env={"OURO_REQUEUED": "never", "PATH": "/usr/bin:/bin"}, capture_output=True, text=True)
    assert printed.returncode == 1 and decide([("gallery-duo", printed.stdout)])[0], "a job with no requeue job, on a stalled Mac (#425)"
    # GitHub prints a step's script in its log, so the line must come from a script file, never the workflow's own text.
    assert not MARK.search(open(".github/workflows/duo-tour.yml").read()), "every Duo failure would read as the runner's"
    unbooted = "##[error]A fresh simulator also failed: it did not boot within 240 s. No app code ran."
    assert "A fresh simulator also failed: " in open("scripts/ci-simulator.py").read()
    assert decide([("The release's claims / Component claims on iOS 27 (Xcode 27.2)", unbooted)])[0], "two simulators that never booted"
    lost = "The hosted runner lost communication with the server. Anything in your workflow that terminates the runner process can cause this error."
    assert decide([(shard, lost), (summary, "")])[0], "a runner GitHub lost (#57)"
    assert decide([("lockfiles / public", lost), ("Core provenance", "")])[0], "the lockfile check's lost runner, which Core provenance fails for"
    assert not decide([("Core provenance", "")])[0], "Core provenance's own failure is left"
    assert not decide([(shard, hung), ("Gallery Release build, and its hitch probe (main, report only except the press and the swipe)", "error")])[0], "a failed Release build is a real failure (#270)"
    assert not decide([(shard, hung), ("Gallery UI shard 2 of 4 on iPhone (free macos-26, Xcode 26)", "error: -[G testA] : failed")])[0], "a real failure beside it is left"
    assert not decide([(shard, "error: -[G testA] : failed"), (summary, "")])[0], "a real failure alone is left"
    halted = f"Not run: this main run had already failed ({shard}), so it can't be released. Main's next run tests this."
    feel = "Ouro Feel shard 1 of 3 (free macos-26, Xcode 26)"
    assert decide([(shard, hung), (feel, halted), (summary, "")])[0], "jobs a broken runner's failure stopped run again with it (#779)"
    assert not decide([(shard, "error: -[G testA] : failed"), (feel, halted)])[0], "jobs a real failure stopped are left"
    assert not decide([(summary, "")])[0], "a summary alone is left"
    assert decide([(shard, hung), (WATCH, "")])[0], "the watching job tests nothing"
    assert not decide([])[0]

    # #357: the run-wide retry included a cancelled X-ray alongside the broken iPad runner.
    ipad = "Gallery UI shard 3 of 4 on iPad, requeued on a fresh runner (free macos-26, Xcode 26)"
    xray = "X-ray the fixture app (iOS 27.0 simulator, Xcode 27.0)"

    def attempt(name, conclusion, ran=True, ended=False):
        jobs = [{"id": 1, "name": ipad, "conclusion": "failure"},
                {"id": 2, "name": summary, "conclusion": "failure"},
                {"id": 3, "name": "Public API against the last release (free macos-26)", "conclusion": "skipped"},
                {"id": 4, "name": name, "conclusion": conclusion, "runner_id": 7 if ran else 0},
                {"id": 99, "name": WATCH, "conclusion": "success", "runner_id": 8}]
        for job in jobs:
            job.setdefault("runner_id", 7)
        jobs.extend({"id": i, "name": f"Passing job {i}", "conclusion": "success", "runner_id": 7} for i in range(5, 35))
        posts = []

        def client(*args):
            if args[1] == "--paginate":
                assert args[2].endswith("/runs/123/attempts/1/jobs")
                return json.dumps(jobs)
            if args[1] == "-X":
                posts.append(args[2:])
                return ""
            if ended and args[1].endswith("/check-runs/99/annotations"):
                return "Ended this failed main run for the newer one waiting: nothing in it was testing any more."
            return hung if args[1].endswith("/check-runs/1/annotations") else ""

        with patch.object(sys.modules[__name__], "gh", client), redirect_stdout(StringIO()) as output:
            main("123")
        return posts, output.getvalue()

    for conclusion in ("cancelled", "timed_out"):
        posts, reason = attempt(xray, conclusion)
        assert not posts and xray in reason and conclusion in reason, (posts, reason)
    assert not attempt(xray, "cancelled", ran=False)[0], "a run somebody cancelled is left"
    assert not attempt(xray, "cancelled", ended=True)[0], "a job cut off while it ran is left"
    assert attempt(xray, "cancelled", ran=False, ended=True)[0], "a job that never got a Mac before the run was ended runs again (#779)"
    posts, reason = attempt(xray, "success")
    assert posts == [("POST", "repos/{owner}/{repo}/actions/runs/123/rerun-failed-jobs")], reason
    print("ok: ci-rerun-broken-runner selftest")


if __name__ == "__main__":
    if sys.argv[1:] == ["--selftest"]:
        selftest()
    elif len(sys.argv) == 2:
        main(sys.argv[1])
    else:
        sys.exit(__doc__)
