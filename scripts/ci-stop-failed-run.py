#!/usr/bin/env python3
"""CI only: a Mac job of a main run that has already failed ends here, before it builds or boots anything (#779).

    python3 -I scripts/ci-stop-failed-run.py     # GH_TOKEN, GITHUB_REPOSITORY and GITHUB_RUN_ID set; early in each Mac job
    python3 -I scripts/ci-stop-failed-run.py --watch    # the same; ci.yml's `ends` job, on Ubuntu
    python3 -I scripts/ci-stop-failed-run.py --unjudged    # the same; a suite's summary job, when shards are missing
    python3 -I scripts/ci-stop-failed-run.py --selftest

One push run goes on main at a time and only a commit whose whole run passed is released, so a run with a failed job
holds the fix back until its last job ends, for nothing. Run 52440110958 failed at 04:39Z on 2026-12-29 and then
started 19 more Mac jobs while the fix waited. From ourostack/anyhoo#1540, which does this for Anyhoo's UI shards.

A failed job is final here: a shard on a broken runner ends green and its requeue job decides (#74). A job that starts
after one fails with STOPPED's line: never a pass, so nothing is proven or released; and titled `infra`, so red-main
blames no merge for it, unless a job ran out of time (see `title`). Jobs already past this step finish. When GitHub can't
be read, the job runs.

Stopping isn't enough: each of those jobs first waits for a Mac, so run 52676112259 stood for 2 h 37 min after its failure with
nothing testing. `--watch` runs beside them on Ubuntu, which has a machine at once. When a job has failed, no other is
running and a newer main run waits, it cancels the run, which ends the jobs still queued. Jobs that are testing finish
first. With no newer run waiting nobody is held up, so the run keeps its own end, `failure`. GitHub calls a run ended here
`cancelled`: ci-rerun-broken-runner.py knows it by ENDED's line, and red-main by its failed jobs.
"""
import json
import os
import re
import subprocess
import sys
import time

STOPPED = "Not run: this main run had already failed"  # ci-rerun-broken-runner.py reads it back.
ENDED = "Ended this failed main run for the newer one waiting"  # ci-rerun-broken-runner.py reads it back.
WATCH = "End this main run once it has failed (#779)"  # The watching jobs' names in ci.yml start with this.
EVERY = 90  # seconds between two looks. The repository's workflows share one hourly allowance of GitHub's API.
UNREAD = 20  # looks in a row that GitHub didn't answer, about half an hour, before the watch gives up and lets the run be.
LONGEST = 340 * 60  # A GitHub-hosted job ends at 6 hours; a second watching job then carries on.
# A job that ran out of time is listed as cancelled. The run can't pass after any of these.
ENDED_BADLY = ("failure", "timed_out", "cancelled")


def failed_jobs(jobs, started):
    """The jobs that ended badly since `started`, when this attempt began. GitHub copies a job a rerun leaves out into the
    new attempt, so only its times tell an old failure. The watching jobs test nothing, so theirs says nothing of the run."""
    return sorted({job["name"] for job in jobs if not job["name"].startswith(WATCH) and job["conclusion"] in ENDED_BADLY and (job["completed_at"] or "") >= started})


def title(jobs, failed):
    """red-main reads a run's failed jobs, and its cancelled ones only when none failed. So when one ran out of time, this
    job's own failure is all that tells it that main is red, and it goes without the title that says nobody's merge did it."""
    hung = any(job["name"] in failed and job["conclusion"] != "failure" and job["ran"] for job in jobs)
    return "" if hung else " title=infra"


def gh(*args):
    return subprocess.run(["gh", "api", *args], check=True, capture_output=True, text=True, timeout=50).stdout


def read_run():
    """(when the run's current attempt began, its latest jobs)."""
    run = f"repos/{os.environ['GITHUB_REPOSITORY']}/actions/runs/{os.environ['GITHUB_RUN_ID']}"
    started = gh(run, "--jq", ".run_started_at").strip()
    if not started.startswith("20"):
        raise ValueError(f"no start time: {started!r}")
    out = gh("--paginate", f"{run}/jobs?filter=latest&per_page=100", "--jq",
             ".jobs[]|{name, status, conclusion, completed_at, ran: ((.runner_id // 0) != 0 and (.steps | length) > 0)}|tojson")
    return started, [json.loads(line) for line in out.splitlines() if line.strip()]


def main(read=read_run):
    try:
        started, jobs = read()
        failed = failed_jobs(jobs, started)
    except (OSError, KeyError, ValueError, subprocess.SubprocessError) as error:
        print(f"This run's jobs couldn't be read ({error}), so this job runs.")
        return 0
    if not failed:
        print(f"None of this run's {len(jobs)} jobs has failed, so this job runs.")
        return 0
    if output := os.environ.get("GITHUB_OUTPUT"):
        with open(output, "a") as out:
            out.write("stopped=true\n")
    print(f"::error{title(jobs, failed)}::{STOPPED} ({'; '.join(failed)}), so it can't be released. Main's next run tests this.")
    return 1


def unjudged(read=read_run):
    """A summary whose shards are missing: 1, with the title that blames no merge, when the run failed elsewhere and was ended.
    Otherwise 0, and the summary judges as ever: a job ran out of time, or GitHub can't be read."""
    try:
        started, jobs = read()
        failed = failed_jobs(jobs, started)
    except (OSError, KeyError, ValueError, subprocess.SubprocessError) as error:
        print(f"This run's jobs couldn't be read ({error}).")
        return 0
    if not failed or not title(jobs, failed):
        return 0
    print("::error title=infra::Not judged: this run ended before all of this ran.")
    return 1


def look(started, jobs):
    """What the watching job does now: ("wait" | "over" | "end", the jobs that ended badly)."""
    jobs = [job for job in jobs if not job["name"].startswith(WATCH)]
    failed = failed_jobs(jobs, started)
    left = [job for job in jobs if job["status"] != "completed"]
    if not left:
        return "over", failed
    return ("end" if failed and not any(job["status"] == "in_progress" for job in left) else "wait"), failed


def newer_waits():
    """Whether a newer run of the same workflow, branch and event has yet to start."""
    repo, me = f"repos/{os.environ['GITHUB_REPOSITORY']}/actions", int(os.environ["GITHUB_RUN_ID"])
    run = json.loads(gh(f"{repo}/runs/{me}", "--jq", "{workflow_id, head_branch, event}"))
    out = gh("-X", "GET", f"{repo}/workflows/{run['workflow_id']}/runs", "-f", f"branch={run['head_branch']}", "-f", f"event={run['event']}",
             "-f", "per_page=20", "--jq", ".workflow_runs[]|{id, status}|tojson")
    return any(other["id"] > me and other["status"] != "completed" for other in map(json.loads, out.splitlines()))


def cancel():
    gh("-X", "POST", f"repos/{os.environ['GITHUB_REPOSITORY']}/actions/runs/{os.environ['GITHUB_RUN_ID']}/cancel")


def watch(read=read_run, waits=newer_waits, stop=cancel, sleep=time.sleep, clock=time.monotonic):
    until, seen_over, asked, unread = clock() + LONGEST, False, False, 0

    def ended(failed):
        print(f"::notice::{ENDED}: nothing in it was testing any more. It failed in {'; '.join(failed)}.")
        # Without a job that says main is red, a run whose only failure ran out of time would read as cancelled by hand.
        if title(jobs, failed):
            return 0
        print(f"::error::{STOPPED} ({'; '.join(failed)}), so it can't be released. Main's next run tests this.")
        return 1

    while clock() < until:
        try:
            started, jobs = read()
            state, failed = look(started, jobs)
            unread = 0
            if state == "end" and waits():
                started, jobs = read()  # A queued job may have got its Mac meanwhile.
                state, failed = look(started, jobs)
                if state == "end":
                    asked = True  # GitHub may do it and its answer get lost.
                    stop()
                    return ended(failed)
            if state == "over" and asked and any(job["conclusion"] == "cancelled" and not job["ran"] for job in jobs):
                return ended(failed)
            # A job that waits for another is listed only once that one ends, so a passing run is over at the second look.
            if state == "over" and (failed or seen_over):
                print("Every other job has ended, so the run ends by itself.")
                return 0
            seen_over = state == "over"
        except (OSError, KeyError, ValueError, subprocess.SubprocessError) as error:
            unread += 1
            if unread == UNREAD:
                print(f"::warning::GitHub couldn't be asked {UNREAD} times in a row ({error}), so nothing ends this run early.")
                return 0
            print(f"GitHub couldn't be asked ({error}); looking again in {EVERY} s.", flush=True)
        sleep(20 if seen_over else EVERY)
    if output := os.environ.get("GITHUB_OUTPUT"):
        with open(output, "a") as out:
            out.write("again=true\n")
    print("The run is still going, so the next watching job carries on.")
    return 0


def mac_jobs_that_dont_ask(name, text):
    """(how many Mac jobs of a workflow ask, those that don't)."""
    asks, silent = 0, []
    for part in re.split(r"\n(?=  [A-Za-z0-9_-]+:\n)", text.split("\njobs:\n", 1)[1]):
        if not re.search(r"^    runs-on: (macos|xcode|\$\{\{ .*(inputs\.runner|'macos-))", part, re.M):
            continue
        shared = re.search(r"^    steps: \*([\w-]+)$", part, re.M)
        if shared and f"steps: &{shared.group(1)}\n" in text:
            continue  # The same steps as a job above, which is checked there.
        if "ci-stop-failed-run.py" in part or "- *halt\n" in part:
            asks += 1
        else:
            silent.append(f"{name}: {part.strip().split(':', 1)[0]}")
    return asks, silent


def selftest():
    import contextlib
    import io
    import tempfile

    began, rerun = "2026-12-29T03:50:00Z", "2026-12-29T09:00:00Z"

    def job(name, conclusion, ran=True, status=None):
        return {"name": name, "status": status or ("completed" if conclusion else "queued"), "conclusion": conclusion, "completed_at": "2026-12-29T04:39:00Z" if conclusion else None, "ran": ran}

    shard = "Gallery UI shard 2 of 4 on iPhone (free macos-26, Xcode 26)"
    assert failed_jobs([job(shard, "failure"), job("Core provenance", "success")], began) == [shard]
    assert failed_jobs([job(shard, "cancelled")], began) == [shard], "a job that ran out of time is listed as cancelled"
    assert failed_jobs([job(shard, None), job("a", "success"), job("b", "skipped")], began) == []
    assert failed_jobs([job(shard, "failure")], rerun) == [], "an earlier attempt's failure says nothing of a rerun"

    def ran(read):
        said = io.StringIO()
        with contextlib.redirect_stdout(said):
            code = main(read)
        return code, said.getvalue()

    def unread():
        raise subprocess.TimeoutExpired("gh", 50)

    with tempfile.NamedTemporaryFile("r") as output:
        kept, os.environ["GITHUB_OUTPUT"] = os.environ.get("GITHUB_OUTPUT"), output.name
        try:
            assert ran(lambda: (began, [job(shard, "success")]))[0] == 0
            assert ran(unread)[0] == 0, "GitHub unreadable: the job runs"
            assert output.read() == ""
            code, said = ran(lambda: (began, [job(shard, "failure")]))
            assert code == 1 and said.startswith(f"::error title=infra::{STOPPED}"), said
            assert output.read() == "stopped=true\n"
            hung = ran(lambda: (began, [job(shard, "cancelled"), job("stopped before this", "failure")]))[1]
            assert hung.startswith(f"::error::{STOPPED}"), "red-main must see that a job ran out of time"
            unstarted = ran(lambda: (began, [job(shard, "cancelled", ran=False)]))[1]
            assert unstarted.startswith("::error title=infra::"), "GitHub found it no machine: no merge did that"
        finally:
            os.environ.pop("GITHUB_OUTPUT")
            if kept is not None:
                os.environ["GITHUB_OUTPUT"] = kept

    quiet_cancel = [job(shard, "cancelled", ran=False), job("elsewhere", "failure")]
    with contextlib.redirect_stdout(io.StringIO()) as said:
        assert unjudged(lambda: (began, quiet_cancel)) == 1 and "title=infra" in said.getvalue()
        assert unjudged(lambda: (began, [job(shard, "cancelled"), *quiet_cancel])) == 0, "a job that ran out of time is judged as ever"
        assert unjudged(unread) == 0

    red, waiting, testing = job(shard, "failure"), job("queued for a Mac", None, ran=False), job("testing", None, status="in_progress")
    passed, me = job("passed", "success"), job(WATCH, None, status="in_progress")

    assert failed_jobs([job(WATCH, "failure"), job("a", "success")], began) == [], "a broken watching job stops nothing"

    def watched(*looks, waits=lambda: True, stop=lambda: None):
        """Runs the watch over these job lists in turn: (exit code, what it said, cancels, looks taken)."""
        left, cancels, slept, said = list(looks), [], [], io.StringIO()

        def read():
            now = left.pop(0)
            if isinstance(now, Exception):
                raise now
            return began, [me, *now]

        with contextlib.redirect_stdout(said):
            code = watch(read, waits, lambda: cancels.append(1) or stop(), slept.append, lambda: sum(slept))
        return code, said.getvalue(), len(cancels), len(looks) - len(left)

    code, said, cancels, looks = watched([passed, waiting], [red, testing, waiting], [red, waiting], [red, waiting])
    assert (code, cancels, looks) == (0, 1, 4) and ENDED in said and "::error" not in said, "it lets the test finish, then ends the run"
    answers = iter([False, True])
    assert watched([red, waiting], [red, waiting], [red, waiting], waits=lambda: next(answers))[2:] == (1, 3), "nobody is held up until a newer run waits"
    assert watched([red, waiting], [red], waits=lambda: False)[2:] == (0, 2), "a run that ends by itself keeps its own end"
    assert watched([passed], [passed, waiting], [passed], [passed])[2:] == (0, 4), "a job listed late isn't missed"
    late = subprocess.TimeoutExpired("gh", 50)
    assert watched(late, [red, waiting], [red, waiting])[2:] == (1, 3), "GitHub unreadable: it looks again"
    assert watched(*[late] * (UNREAD + 1))[2:] == (0, UNREAD), "GitHub down: the run isn't held for hours"
    assert watched([red, waiting], [red, testing], [red], [red])[2:] == (0, 3), "a job that got its Mac just then finishes"

    def lost():
        raise late

    code, said, cancels, _ = watched([red, waiting], [red, waiting], [red, job("queued for a Mac", "cancelled", ran=False)], stop=lost)
    assert (code, cancels) == (0, 1) and ENDED in said, "the cancel went through and only its answer was lost"
    assert ENDED not in watched([red, waiting], [red, waiting], [red, passed], stop=lost)[1], "GitHub refused the cancel, so the run ended by itself"
    code, said, cancels, _ = watched(*[[job(shard, "cancelled"), waiting]] * 2)
    assert (code, cancels) == (1, 1) and f"::error::{STOPPED}" in said, "red-main must see that a job ran out of time"
    with tempfile.NamedTemporaryFile("r") as output:
        kept, os.environ["GITHUB_OUTPUT"] = os.environ.get("GITHUB_OUTPUT"), output.name
        try:
            assert watched(*[[testing]] * (LONGEST // EVERY + 2))[0] == 0 and output.read() == "again=true\n", "a long run gets the second watching job"
        finally:
            os.environ.pop("GITHUB_OUTPUT")
            if kept is not None:
                os.environ["GITHUB_OUTPUT"] = kept

    # Every Mac job of ci.yml, and of the workflows it calls, asks: one left out would hold the queue for hours.
    folder = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".github", "workflows")
    with open(os.path.join(folder, "ci.yml")) as file:
        ci = file.read()
    assert ci.count(f'    name: "{WATCH}') == 2, "ci.yml's two watching jobs have another name, so each would wait for itself"
    asks, silent = mac_jobs_that_dont_ask("ci.yml", ci)
    for name in sorted(set(re.findall(r"uses: \./\.github/workflows/([\w-]+\.yml)", ci))):
        with open(os.path.join(folder, name)) as file:
            more, quiet = mac_jobs_that_dont_ask(name, file.read())
        asks, silent = asks + more, silent + quiet
    assert not silent, "Mac jobs that don't ask whether their run has failed; add the halt step: " + "; ".join(silent)
    assert asks > 10, "the workflows' Mac jobs weren't found"
    print(f"ok: ci-stop-failed-run selftest, {asks} Mac jobs ask")


if __name__ == "__main__":
    if sys.argv[1:] == ["--selftest"]:
        selftest()
    elif sys.argv[1:] == ["--watch"]:
        sys.exit(watch())
    elif sys.argv[1:] == ["--unjudged"]:
        sys.exit(unjudged())
    elif not sys.argv[1:]:
        sys.exit(main())
    else:
        sys.exit(__doc__)
