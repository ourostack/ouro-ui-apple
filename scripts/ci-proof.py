#!/usr/bin/env python3
"""Finds the Mac suites whose exact inputs already passed in CI, so .github/workflows/ci.yml doesn't test them again (#609).

    python3 -I scripts/ci-proof.py plan      prints ci.yml's `paths` outputs: which suites run, and each suite's key
    python3 -I scripts/ci-proof.py passed    prints the suites that ran and passed in this run, from ci.yml's `needs`
    python3 -I scripts/ci-proof.py inputs <suite>   lists the files a suite's key is made from
    python3 -I scripts/ci-proof.py selftest

A suite's key is a hash of every file it can read and of its own jobs in ci.yml. A passing suite leaves an artifact named
proof-<suite>-<key>. A later run with the same key skips that suite and links the run that passed. A skipped suite leaves no
new proof, so nothing goes more than MAX_HOURS without a real test, and a new runner image is met within that time.

Every tracked file is an input unless it is named below, or is a package target the suite doesn't link, read from Package.swift
and the suite's project.yml. So a new file counts until someone says it doesn't. If GitHub can't answer, the suite runs.
"""
import datetime
import fnmatch
import hashlib
import json
import os
import re
import subprocess
import sys

MAX_HOURS = 24
WORKFLOW = ".github/workflows/ci.yml"
EVENTS = ("push", "workflow_dispatch", "pull_request")

# The suite's project.yml, the package targets its jobs build beside it, its jobs in ci.yml, and the workflow it calls.
GALLERY = {"project": "Examples/OuroHXGallery/project.yml", "targets": [],
           "jobs": ["gallery-build", "gallery-shard", "gallery-requeue-plan", "gallery-requeue", "gallery-ui"], "workflows": []}
SUITES = {
    "gallery-iPhone": GALLERY,
    "gallery-iPad": GALLERY,
    "motion": {**GALLERY, "jobs": ["gallery-motion"]},
    "duo": {**GALLERY, "targets": ["ouro-devicehub"], "jobs": ["gallery-duo"], "workflows": ["duo-tour.yml"]},
    "feel": {"project": "Examples/OuroFeelFixture/project.yml", "targets": [],
             "jobs": ["feel-build", "feel-shard", "feel-requeue-plan", "feel-requeue", "feel-fixture"], "workflows": []},
    "phones": {"project": "Examples/OuroTwoPhonesFixture/project.yml", "targets": [], "jobs": ["two-phones"],
               "workflows": ["two-phones.yml"]},
    "xray": {"project": "Templates/XrayProbe/project.yml", "also": ["Examples/OuroAXXrayFixture/"], "targets": ["ouro-ax-xray"],
             "jobs": ["xray"], "workflows": [],
             "unused": ["scripts/ui-shards.py", "scripts/two-phones.py", "scripts/ci-requeue-plan.py", "scripts/gallery-captures.sh",
                        "scripts/ouro-feel-cold.sh"]},
}

# No suite reads these: words, the package's own unit tests (the `swift` job runs them on every push), and scripts that only
# test other scripts, release, or report. A suite's own folder is an input whatever this says.
NOT_INPUTS = ["*.md", "docs/*", "Tests/*", ".agents/*", ".github/ISSUE_TEMPLATE/*", "core-provenance.json", "LICENSE",
              ".gitignore", "scripts/test-*", "scripts/feel-*", "scripts/next-release.py", "scripts/release-gate.sh",
              "scripts/last-finished-main.sh", "scripts/check-*", "scripts/api-break.sh", "scripts/docc.sh", "scripts/readme-app.sh",
              "scripts/ios27-claims.sh", "scripts/tested-packages.sh", "scripts/voiceover-pass/*", "scripts/ci-proof.py"]
# Folders with one suite's files each, so the others don't read them.
APPS = ["Examples/*", "Templates/*"]


def git(*args):
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout


def calls(text, kind):
    """The text of every `.kind(...)` in Package.swift, to its closing bracket."""
    for match in re.finditer(r"\.%s\(" % kind, text):
        depth, end = 1, match.end()
        while depth:
            depth += {"(": 1, ")": -1}.get(text[end], 0)
            end += 1
        yield text[match.end():end - 1]


def linked(package, names):
    """The targets that <names>, products or targets, are built from. Any target named in another's declaration counts."""
    package = re.sub(r"(?m)^\s*//.*$", "", package)
    declared = {}
    for kind in ("target", "executableTarget", "testTarget", "plugin", "library", "executable"):
        for call in calls(package, kind):
            words = re.findall(r'"([^"]+)"', call)
            declared.setdefault(words[0], set()).update(words)
    todo, seen = list(names), set()
    while todo:
        name = todo.pop()
        if name in seen:
            continue
        if name not in declared:
            raise SystemExit(f"Package.swift declares no {name}. Fix: scripts/ci-proof.py, or the project.yml that names it.")
        seen.add(name)
        todo += [word for word in declared[name] if word in declared]
    return seen


def jobs(text):
    """ci.yml's jobs by name, and what stands above them, without comments."""
    head, body = text.split("\njobs:\n", 1)
    parts = re.split(r"(?m)^  ([\w-]+):\n", body)
    strip = lambda part: "\n".join(line for line in part.splitlines() if line.strip() and not line.strip().startswith("#"))
    return {"": strip(head.split("\npermissions:", 1)[-1]), **{name: strip(part) for name, part in zip(parts[1::2], parts[2::2])}}


def inputs(suite, files, package, project):
    """The files among <files> a suite can read."""
    of = SUITES[suite]
    own = [os.path.dirname(of["project"]) + "/", *of.get("also", [])]
    targets = linked(package, re.findall(r"(?m)^\s*(?:- )?product:\s*(\S+)", project) + of["targets"])
    unlinked = linked_names(package) - targets
    for path in files:
        if path in of.get("unused", []):
            continue
        if path.startswith(tuple(own)):
            yield path
        elif path.startswith(".github/workflows/"):
            if os.path.basename(path) in of["workflows"]:
                yield path
        elif path.startswith("Sources/"):
            if path.split("/")[1] not in unlinked:
                yield path
        elif not any(fnmatch.fnmatchcase(path, pattern) for pattern in NOT_INPUTS + APPS):
            yield path


def linked_names(package):
    package = re.sub(r"(?m)^\s*//.*$", "", package)
    return {re.search(r'name:\s*"([^"]+)"', call).group(1)
            for kind in ("target", "executableTarget") for call in calls(package, kind)}


def tree(ref):
    """Every file of a commit, with its mode and content hash."""
    rows = (row.split("\t", 1) for row in git("ls-tree", "-r", "-z", ref).split("\0") if row)
    return {path: about for about, path in rows}


def key(suite, ref, files=None):
    files = files or tree(ref)
    show = lambda path: git("show", f"{ref}:{path}")
    ci = jobs(show(WORKFLOW))
    parts = [suite, ci[""], ci["proof"], *(ci[name] for name in SUITES[suite]["jobs"])]
    parts += [f"{path} {files[path]}" for path in sorted(inputs(suite, files, show("Package.swift"), show(SUITES[suite]["project"])))]
    return hashlib.sha256("\0".join(parts).encode()).hexdigest()[:32]


def base_key(suite, ref, find=key):
    """A suite's key before a change, or None, which matches no key, when that commit lacks the suite's job or its project."""
    try:
        return find(suite, ref)
    except (KeyError, SystemExit, subprocess.CalledProcessError):
        return None


def gh(path):
    # A quarter of a minute each, so looking every suite up fits in the job's 5 minutes even when GitHub answers nothing.
    done = subprocess.run(["gh", "api", path], capture_output=True, text=True, timeout=15)
    if done.returncode:
        raise OSError(done.stderr.strip())
    return json.loads(done.stdout)


def proof(name, now, get=gh):
    """The link to the run that left the artifact <name> while it's fresh, or None. Only this workflow in this repository counts:
    a fork's pull request can upload an artifact of any name."""
    repo = os.environ["GITHUB_REPOSITORY"]
    for artifact in get(f"repos/{repo}/actions/artifacts?name={name}&per_page=20")["artifacts"]:
        run = artifact.get("workflow_run") or {}
        if artifact["name"] != name or artifact["expired"] or not run.get("id"):
            continue
        run = get(f"repos/{repo}/actions/runs/{run['id']}")
        # The run's own age, not the artifact's: rerunning a run's failed jobs uploads its earlier passes again.
        if now - datetime.datetime.fromisoformat(run["created_at"].replace("Z", "+00:00")) > datetime.timedelta(hours=MAX_HOURS):
            continue
        if run["path"].split("@")[0] == WORKFLOW and run["event"] in EVENTS and (run.get("head_repository") or {}).get("full_name") == repo:
            return run["html_url"]
    return None


def plan(event, fresh, keys, base, find):
    """For each suite, (runs, why). <fresh> says why it must test again, if it must. <base> holds the keys before a pull request's change, and <find> looks a proof up."""
    out = {}
    for suite, own in keys.items():
        if event == "pull_request" and suite != "xray":
            out[suite] = (False, "runs on main, not on a pull request")
        elif event == "workflow_dispatch" and suite == "xray":
            out[suite] = (False, "runs on main and on a pull request that changes it")
        elif event == "pull_request" and own == base[suite]:
            out[suite] = (False, "this change doesn't touch what it reads")
        elif fresh:
            out[suite] = (True, fresh)
        else:
            try:
                link = find(f"proof-{suite}-{own}")
            except (OSError, ValueError, KeyError, subprocess.SubprocessError) as problem:
                out[suite] = (True, f"couldn't look for an earlier pass ({problem})")
                continue
            out[suite] = (False, f"the same inputs passed in {link}") if link else (True, f"no pass of these inputs in the last {MAX_HOURS} hours")
    return out


def outputs(planned, keys):
    devices = [device for device in ("iPhone", "iPad") if planned[f"gallery-{device}"][0]]
    lines = [f"gallery={str(bool(devices)).lower()}", f"devices={json.dumps(devices)}"]
    lines += [f"{suite}={str(planned[suite][0]).lower()}" for suite in ("motion", "duo", "feel", "phones", "xray")]
    return lines + [f"keys={json.dumps(keys)}"]


def passed(needs, planned_devices, keys):
    """The suites whose jobs ran and passed. A gate also passes when its suite was skipped, so its build must have run."""
    ok = lambda *names: all(needs[name]["result"] == "success" for name in names)
    done = [f"gallery-{device}" for device in planned_devices if ok("gallery-build", "gallery-shard", "gallery-ui")]
    # The hitch probe only reports, so its job passes whatever it found; it says itself whether the tests did.
    done += ["motion"] if ok("gallery-motion") and (needs["gallery-motion"].get("outputs") or {}).get("passed") == "true" else []
    done += [suite for suite, names in (("duo", ["gallery-duo"]), ("phones", ["two-phones"]),
                                        ("feel", ["feel-build", "feel-shard", "feel-fixture"]), ("xray", ["xray"])) if ok(*names)]
    return {suite: f"proof-{suite}-{keys[suite]}" for suite in done}


def selftest():
    files, package = tree("HEAD"), git("show", "HEAD:Package.swift")
    reads = {suite: set(inputs(suite, files, package, git("show", f"HEAD:{SUITES[suite]['project']}"))) for suite in SUITES}
    has = lambda suite, start: any(path.startswith(start) for path in reads[suite])
    # What each suite links, by hand, so a mistake in reading Package.swift fails here.
    for suite, yes, no in [
        ("gallery-iPhone", ["Sources/OuroHX/", "Sources/OuroHXTesting/", "Sources/OuroDeviceHub/", "Sources/OuroFeel/", "Sources/OuroFeelCore/",
                            "Examples/OuroHXGallery/", "Package.swift", "scripts/ui-shards.py", "scripts/ci-simulator.py"],
         ["Sources/OuroAX/", "Sources/OuroReins/", "Examples/OuroFeelFixture/", "docs/", "Tests/", ".github/workflows/"]),
        ("duo", ["Sources/ouro-devicehub/", ".github/workflows/duo-tour.yml", "Sources/OuroHX/"], ["Sources/OuroAX/"]),
        ("feel", ["Sources/OuroHX/", "Sources/OuroFeel/", "Sources/OuroFeelCore/", "Sources/OuroFeelRecorder/", "Examples/OuroFeelFixture/"],
         ["Sources/OuroHXTesting/", "Examples/OuroHXGallery/"]),
        ("phones", ["Sources/OuroHXTesting/", "Sources/OuroHX/", "Examples/OuroTwoPhonesFixture/", "scripts/two-phones.py",
                    ".github/workflows/two-phones.yml"], ["Sources/OuroFeel/"]),
        ("xray", ["Sources/OuroAX/", "Sources/OuroAXTesting/", "Sources/OuroAXSkillsLint/", "Sources/OuroAXTestingProbe/", "Sources/ouro-ax-xray/",
                  "Templates/XrayProbe/", "Examples/OuroAXXrayFixture/", "scripts/xray-probe.sh", ".github/actions/"], ["Sources/OuroHX/", "Sources/OuroFeel/"]),
    ]:
        for start in yes:
            assert has(suite, start), f"{suite} should read {start}"
        for start in no:
            assert not has(suite, start), f"{suite} shouldn't read {start}"
    # A script any CI script or a suite's job runs is an input, unless NOT_INPUTS names it for a reason above.
    ci = jobs(git("show", f"HEAD:{WORKFLOW}"))
    for suite, of in SUITES.items():
        text = "\n".join([ci[name] for name in of["jobs"]] + [git("show", f"HEAD:.github/workflows/{name}") for name in of["workflows"]])
        for script in set(re.findall(r"scripts/[\w./-]+\.(?:py|sh|mjs)", text)):
            assert script in reads[suite], f"{suite} runs {script}, which its key leaves out"
        assert "tools/unheard-of.txt" in set(inputs(suite, {"tools/unheard-of.txt": ""}, package, git("show", f"HEAD:{of['project']}"))), "a new file counts"
    # A changed byte changes the key; a changed document doesn't.
    before = key("gallery-iPad", "HEAD")
    assert before == key("gallery-iPad", "HEAD") != key("gallery-iPhone", "HEAD")
    for path, moves in [("Sources/OuroHX/Tokens/OuroTokens.swift", True), ("Examples/OuroHXGallery/project.yml", True), ("README.md", False),
                        ("Sources/OuroReins/" + next(p for p in files if p.startswith("Sources/OuroReins/")).split("/", 2)[2], False)]:
        assert (key("gallery-iPad", "HEAD", {**files, path: "100644 blob changed"}) != before) == moves, path

    def lacking(problem):
        def find(suite, ref):
            raise problem
        return find
    for problem in (KeyError("proof"), SystemExit("no such target"), subprocess.CalledProcessError(128, "git show")):
        assert base_key("xray", "HEAD", lacking(problem)) is None
    assert base_key("xray", "HEAD") == key("xray", "HEAD")

    os.environ["GITHUB_REPOSITORY"] = "o/r"
    now = datetime.datetime(2026, 12, 27, 12, tzinfo=datetime.timezone.utc)
    good = {"created_at": "2026-12-27T00:00:00Z", "path": WORKFLOW, "event": "push", "head_repository": {"full_name": "o/r"}, "html_url": "link"}

    def answer(expired=False, **run):
        return lambda path: {**good, **run} if "/runs/" in path else {"artifacts": [
            {"name": "proof-x", "created_at": "2026-12-27T11:00:00Z", "expired": expired, "workflow_run": {"id": 1}}]}
    assert proof("proof-x", now, answer()) == "link"
    assert proof("proof-x", now, lambda path: {"artifacts": []}) is None
    for bad in (answer(created_at="2026-12-26T11:59:00Z"), answer(expired=True), answer(path=".github/workflows/probe.yml"),
                answer(event="workflow_run"), answer(head_repository={"full_name": "fork/r"}), answer(head_repository=None)):
        assert proof("proof-x", now, bad) is None

    keys = {suite: "k" for suite in SUITES}
    none, some = (lambda name: None), (lambda name: "link")

    def broken(name):
        raise OSError("HTTP 502")
    runs = lambda *args: {suite for suite, (does, _) in plan(*args).items() if does}
    everything = set(SUITES)
    assert runs("push", "", keys, {}, none) == runs("push", "", keys, {}, broken) == runs("push", "a rerun", keys, {}, some) == everything
    assert runs("push", "", keys, {}, some) == set()
    assert runs("push", "", keys, {}, lambda name: None if "iPad" in name else "link") == {"gallery-iPad"}
    assert runs("workflow_dispatch", "", keys, {}, none) == everything - {"xray"}
    assert runs("pull_request", "", keys, keys, none) == set()
    assert runs("pull_request", "", keys, {**keys, "xray": "old"}, none) == runs("pull_request", "", keys, {**keys, "xray": None}, none) == {"xray"}
    assert 'devices=["iPad"]' in outputs(plan("push", "", keys, {}, lambda name: None if "iPad" in name else "link"), keys)

    names = ["gallery-build", "gallery-shard", "gallery-ui", "gallery-motion", "gallery-duo", "two-phones", "feel-build", "feel-shard", "feel-fixture", "xray"]
    needs = {name: {"result": "success", "outputs": {"passed": "true"}} for name in names}
    assert "motion" not in passed({**needs, "gallery-motion": {"result": "success", "outputs": {}}}, ["iPhone", "iPad"], keys)
    assert set(passed(needs, ["iPhone", "iPad"], keys)) == everything
    assert "gallery-iPhone" not in passed(needs, ["iPad"], keys)
    for name in names:
        for result in ("failure", "cancelled", "skipped"):
            assert len(passed({**needs, name: {"result": result}}, ["iPhone", "iPad"], keys)) < len(everything), (name, result)
    print("ci-proof: the self-test passed")


def main(args):
    if args == ["selftest"]:
        selftest()
    elif args[:1] == ["inputs"] and len(args) == 2 and args[1] in SUITES:
        print("\n".join(sorted(inputs(args[1], tree("HEAD"), git("show", "HEAD:Package.swift"), git("show", f"HEAD:{SUITES[args[1]]['project']}")))))
    elif args == ["plan"]:
        event = os.environ["GITHUB_EVENT_NAME"]
        keys = {suite: key(suite, "HEAD") for suite in SUITES}
        # A pull request is checked out as its merge into main, so its first parent is main without the change.
        base = {suite: base_key(suite, "HEAD^1") for suite in SUITES} if event == "pull_request" else {}
        now = datetime.datetime.now(datetime.timezone.utc)
        fresh = "a rerun tests again" if os.environ.get("GITHUB_RUN_ATTEMPT", "1") != "1" else os.environ.get("FRESH", "")
        planned = plan(event, fresh, keys, base, lambda name: proof(name, now))
        with open(os.environ.get("GITHUB_STEP_SUMMARY") or os.devnull, "a") as summary:
            summary.write("### Mac suites\n\n| Suite | Runs | Why |\n| --- | --- | --- |\n")
            for suite, (does, why) in planned.items():
                summary.write(f"| {suite} | {'yes' if does else 'no'} | {why} |\n")
                print(f"{suite}: {'runs' if does else 'skipped'}, {why}", file=sys.stderr)
        print("\n".join(outputs(planned, keys)))
    elif args == ["passed"]:
        found = passed(json.loads(os.environ["NEEDS"]), json.loads(os.environ["DEVICES"]), json.loads(os.environ["KEYS"]))
        print("\n".join(f"{suite}={name}" for suite, name in found.items()))
    else:
        raise SystemExit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
