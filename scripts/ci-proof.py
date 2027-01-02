#!/usr/bin/env python3
"""Finds the Mac suites whose exact inputs already passed in CI, so .github/workflows/ci.yml doesn't test them again (#609).

    python3 -I scripts/ci-proof.py plan      prints ci.yml's `paths` outputs: which suites run, and each suite's key. A run by hand
                                             names the parts it wants in ONLY, or gets what its branch changes
    python3 -I scripts/ci-proof.py passed    prints the suites that ran and passed in this run, from ci.yml's `needs`
    python3 -I scripts/ci-proof.py inputs <suite>   lists the files a suite's key is made from
    python3 -I scripts/ci-proof.py selftest

A suite's key is a hash of every file it can read and of its own jobs in ci.yml. A passing suite leaves an artifact named
proof-<suite>-<key>. A later run with the same key skips that suite and links the run that passed. A skipped suite leaves no
new proof, so nothing goes more than MAX_HOURS without a real test, and a new runner image is met within that time.

Every tracked file is an input unless it is named below, or is a package target the suite doesn't link, read from Package.swift
and the suite's project.yml. So a new file counts until someone says it doesn't. Code inside `#if os(macOS)` is left out of a
file that counts, because no simulator's build compiles it. If GitHub can't answer, the suite runs.
"""
import datetime
import fnmatch
import functools
import hashlib
import json
import os
import re
import subprocess
import sys

MAX_HOURS = 24
WORKFLOW = ".github/workflows/ci.yml"
EVENTS = ("push", "workflow_dispatch", "pull_request")
# Each suite's shards, which ci.yml's matrices read. A run by hand of a branch that changes only this list doesn't test the new
# split: name the suite in `only`. A run on main does test it.
SHARDS = {"gallery-iPhone": ["1", "2", "3", "4"], "gallery-iPad": ["1", "2", "3", "4"], "feel": ["1", "2", "3", "ipad"]}
# The package's own jobs, which a run by hand can also name.
PACKAGE = ["swift", "api", "readme"]
# What a run by hand leaves to main unless it's named: from 24 to 27 December the iPad's only failures on a branch that the iPhone
# didn't share were one test that also fails by itself on main's iPhone, the hitch probe only reported then, and no two-phone walk failed.
LEFT_TO_MAIN = {"gallery-iPad": "the iPad", "motion": "the hitch probe", "phones": "the two-phone walk", "xray": "the X-ray"}
# What core's vendored journeys and claims are read by, so a pull request that changes them waits for it (#876). Core updates merge by
# themselves, and on 29 December one whose journey this shard fails turned main red. scripts/ui-shards.py puts the test in this shard.
JOURNEY_TEST, JOURNEY_SHARD = "testTheListJourneyIsReadAfterEveryStep", "1"
JOURNEYS, CLAIMS = "Sources/OuroHXTesting/Resources/Journeys/", "Sources/OuroHXTesting/Resources/components.claims.json"
WALK = ("scripts/two-phones.py", ".github/workflows/two-phones.yml", "Examples/OuroTwoPhonesFixture/", "Sources/OuroHXTesting/OuroPhone")

# The suite's project.yml, the package targets its jobs build beside it, its jobs in ci.yml, and the workflow it calls.
GALLERY = {"project": "Examples/OuroHXGallery/project.yml", "targets": [],
           # The sheet's drag case, which its UI tests do on an iPhone.
           "also": ["Tests/OuroHXTests/BehaviourReplay.swift", "Tests/OuroHXTests/Specs/sheet.spec.json"],
           "jobs": ["gallery-build", "gallery-shard", "gallery-requeue-plan", "gallery-requeue", "gallery-ui"], "workflows": []}
SUITES = {
    "gallery-iPhone": GALLERY,
    "gallery-iPad": GALLERY,
    "motion": {**GALLERY, "jobs": ["gallery-motion"]},
    "duo": {**GALLERY, "also": ["Examples/WebFoldHook/"], "targets": ["ouro-devicehub"], "jobs": ["gallery-duo"], "workflows": ["duo-tour.yml"]},
    "feel": {"project": "Examples/OuroFeelFixture/project.yml", "targets": [],
             "jobs": ["feel-build", "feel-shard", "feel-requeue-plan", "feel-requeue", "feel-fixture"], "workflows": []},
    "phones": {"project": "Examples/OuroTwoPhonesFixture/project.yml", "targets": [], "jobs": ["two-phones"],
               "workflows": ["two-phones.yml"]},
    "xray": {"project": "Templates/XrayProbe/project.yml", "also": ["Examples/OuroAXXrayFixture/"], "targets": ["ouro-ax-xray"],
             "jobs": ["xray"], "workflows": [], "mac": True,  # It tests a Mac app too, so it reads the Mac's code.
             "unused": ["scripts/ui-shards.py", "scripts/two-phones.py", "scripts/ci-requeue-plan.py", "scripts/gallery-captures.sh",
                        "scripts/ouro-feel-cold.sh"]},
    # Its app, its tests and its scripts all come from the newest release, as for an app on it (#616). So of this commit it reads only
    # the workflow, and a new release is a new key.
    "feel-phones": {"reads": [".github/workflows/feel-phones.yml"], "release": True, "jobs": ["feel-phones"], "workflows": ["feel-phones.yml"]},
}

# No suite reads these: words, the package's own unit tests (the `swift` job runs them on every push), and scripts that only
# test other scripts, release, or report. A suite's own folder is an input whatever this says.
NOT_INPUTS = ["*.md", "docs/*", "Tests/*", ".agents/*", ".github/ISSUE_TEMPLATE/*", "core-provenance.json", "upstream-sources.lock.json", "LICENSE",
              ".gitignore", "scripts/test-*", "scripts/feel-*", "scripts/next-release.py", "scripts/release-gate.sh",
              "scripts/last-finished-main.sh", "scripts/check-*", "scripts/api-break.sh", "scripts/docc.sh", "scripts/readme-app.sh",
              "scripts/ios27-claims.sh", "scripts/tested-packages.sh", "scripts/voiceover-pass/*", "scripts/ci-proof.py",
              "scripts/copilot-branch-ci.py", "scripts/swift-test.sh"]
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
    if "reads" in of:
        yield from (path for path in files if path in of["reads"])
        return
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


def newest_release():
    """The newest vX.Y.Z tag. The `paths` job checks out with fetch-depth: 0, which brings the tags."""
    for tag in git("tag", "--list", "v*", "--sort=-v:refname").split():
        if re.fullmatch(r"v\d+\.\d+\.\d+", tag):
            return tag
    raise SystemExit("There is no release tag. Fix: check out with fetch-depth: 0.")


def reads(suite, ref, files):
    """The files of <ref> that a suite's key is made from."""
    project = SUITES[suite].get("project")
    return sorted(inputs(suite, files, git("show", f"{ref}:Package.swift"), git("show", f"{ref}:{project}") if project else ""))


def without_mac(text):
    """Swift text without what stands in its `#if os(macOS)` and `#elseif os(macOS)` branches, and that part. What this can't
    follow stays in the first."""
    kept, mac, stack, quoted = [], [], [], False
    for line in text.splitlines():
        directive = re.match(r"\s*#(if|elseif|else|endif)\b\s*(.*?)\s*(?://.*)?$", line)
        # A directive in a string or a block comment is words.
        if "/*" in line or "*/" in line or directive and quoted:
            return text, ""
        if line.count('"""') % 2:
            quoted = not quoted
        word = directive and directive[1]
        if word == "if":
            stack.append(directive[2] == "os(macOS)")
        elif word and not stack:
            return text, ""
        elif word in ("elseif", "else"):
            stack[-1] = directive[2] == "os(macOS)" and word == "elseif"
        elif word == "endif":
            stack.pop()
        # A branch's own directive is read by every build, unless it stands inside another branch for the Mac.
        (mac if any(stack[:-1] if word in ("if", "elseif", "else") else stack) else kept).append(line)
    return (text, "") if stack or quoted else ("\n".join(kept), "\n".join(mac))


@functools.lru_cache(maxsize=None)
def halves(blob):
    """The hashes of what a simulator's build and only a Mac's build read of a Swift file, or None when that's the whole file."""
    try:
        kept, mac = without_mac(git("cat-file", "blob", blob))
    except (subprocess.CalledProcessError, UnicodeDecodeError):
        return None
    return tuple(hashlib.sha256(part.encode()).hexdigest() for part in (kept, mac)) if mac else None


def on_the_mac(suite, package):
    """The package's targets a suite builds for the Mac it runs on: its own tools, and what runs during a build."""
    if SUITES[suite].get("mac"):
        return linked_names(package)
    tools = [re.search(r'name:\s*"([^"]+)"', call).group(1) for call in calls(re.sub(r"(?m)^\s*//.*$", "", package), "plugin")]
    return linked(package, tools + SUITES[suite].get("targets", []))


def split(suite, ref, files):
    """What a suite's key is made from, as {path: its mode and hash}, and the parts of those files that only a Mac's build reads."""
    whole = on_the_mac(suite, git("show", f"{ref}:Package.swift"))
    own, mac = {}, {}
    for path in reads(suite, ref, files):
        swift = path.startswith("Sources/") and path.endswith(".swift") and path.split("/")[1] not in whole
        parts = halves(files[path].split()[-1]) if swift else None
        own[path] = f"{files[path].split()[0]} {parts[0]}" if parts else files[path]
        if parts:
            mac[path] = parts[1]
    return own, mac


def key(suite, ref, files=None, release=None):
    files = files or tree(ref)
    ci = jobs(git("show", f"{ref}:{WORKFLOW}"))
    parts = [suite, json.dumps(SHARDS.get(suite)), ci[""], ci["proof"], *(ci[name] for name in SUITES[suite]["jobs"])]
    parts += [f"{path} {about}" for path, about in split(suite, ref, files)[0].items()]
    if SUITES[suite].get("release"):
        parts.append(release or f"{newest_release()} {git('rev-parse', newest_release() + '^{commit}').strip()}")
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


def named(only):
    """What a run by hand asks for, as {part: its shards}, or None for a run that names nothing."""
    parts = {}
    if "everything" in only.split():
        return None
    for word in only.split():
        shard = re.fullmatch(r"(?:gallery-([1-4])-(iPhone|iPad)|feel-([1-3]|ipad))", word)
        if word == "gallery":
            parts.update({suite: SHARDS[suite] for suite in ("gallery-iPhone", "gallery-iPad")})
        elif word in SUITES or word in PACKAGE:
            parts[word] = SHARDS.get(word, [])
        elif shard:
            suite, number = (f"gallery-{shard[2]}", shard[1]) if shard[1] else ("feel", shard[3])
            parts[suite] = sorted({*parts.get(suite, []), number})
        else:
            raise SystemExit(f"There is no part \"{word}\". Name any of: everything, {', '.join(PACKAGE)}, gallery, {', '.join(SUITES)}, "
                             "or one shard, such as gallery-2-iPhone, feel-3 or feel-ipad.")
    return parts or None


def vendored(changed, before, after):
    """Which of core's files a change alters by more than a version number: "journeys", "claims". <before> and <after> give a file's
    text, or None where there is none."""
    words = lambda text: None if text is None else re.sub(r"\bv?\d+\.\d+\.\d+\b", "", text)
    moved = [path for path in changed if path.startswith(JOURNEYS) or path == CLAIMS]
    return {"claims" if path == CLAIMS else "journeys" for path in moved if words(before(path)) != words(after(path))}


def plan(event, fresh, keys, base, find, only="", changed=(), core=()):
    """For each suite, (its shards, or whether it runs, and why). <fresh> says why it must test again, if it must. <base> holds the
    keys before the change of a pull request or a branch, <changed> its files, and <find> looks a proof up. <only> is what a run by
    hand names: a named part always tests, and `everything` is every part that hasn't passed. <core> is what `vendored` found."""
    out, parts = {}, named(only)
    by_hand = event == "workflow_dispatch" and not only.split()
    for suite, own in keys.items():
        whole = SHARDS.get(suite, True)
        if parts is not None:
            out[suite] = (parts[suite] or True, "asked for") if suite in parts else (False, "not asked for")
        elif event == "pull_request" and suite == "gallery-iPhone" and "journeys" in core:
            out[suite] = ([JOURNEY_SHARD], f"this change alters core's journeys, which {JOURNEY_TEST} reads")
        elif event == "pull_request" and suite != "xray":
            out[suite] = (False, "runs on main, not on a pull request")
        elif suite in base and own == base[suite]:
            out[suite] = (False, "this change doesn't touch what it reads")
        elif by_hand and suite in LEFT_TO_MAIN and not (suite == "phones" and any(path.startswith(WALK) for path in changed)):
            out[suite] = (False, f"main tests {LEFT_TO_MAIN[suite]} after the merge; name {suite} to run it here")
        elif fresh:
            out[suite] = (whole, fresh)
        else:
            try:
                link = find(f"proof-{suite}-{own}")
            except (OSError, ValueError, KeyError, subprocess.SubprocessError) as problem:
                out[suite] = (whole, f"couldn't look for an earlier pass ({problem})")
                continue
            out[suite] = (False, f"the same inputs passed in {link}") if link else (whole, f"no pass of these inputs in the last {MAX_HOURS} hours")
    return out


def check_breaks(planned, breaks):
    """A run that breaks or slows a shard proves the requeue, so it must run that shard."""
    runs = {f"gallery-{shard}-{device}" for device in ("iPhone", "iPad") for shard in planned[f"gallery-{device}"][0] or []}
    runs |= {f"feel-{shard}" for shard in planned["feel"][0] or []}
    missing = sorted(set(breaks.split()) - runs)
    if missing:
        raise SystemExit(f"This run was asked to break or slow {', '.join(missing)}, which it doesn't run. Fix: name it in `only` too, or leave `only` empty.")


def outputs(planned, keys, only="", event="", core=()):
    gallery = [{"shard": shard, "device": device} for device in ("iPhone", "iPad") for shard in planned[f"gallery-{device}"][0] or []]
    feel = [{"shard": shard} for shard in planned["feel"][0] or []]
    lines = [f"gallery={json.dumps(bool(gallery))}", f"gallery-shards={json.dumps(gallery)}", f"feel={json.dumps(bool(feel))}", f"feel-shards={json.dumps(feel)}"]
    lines += [f"{suite}={json.dumps(bool(planned[suite][0]))}" for suite in ("motion", "duo", "phones", "xray", "feel-phones")]
    parts = named(only)
    # On a pull request the package's tests run only when core's journeys or claims changed, which they read.
    lines += [f"{part}={json.dumps(bool(core) if part == 'swift' and event == 'pull_request' else parts is None or part in parts)}" for part in PACKAGE]
    # Only a suite that runs whole can leave a proof.
    whole = [suite for suite, (does, _) in planned.items() if does and does == SHARDS.get(suite, True)]
    return lines + [f"keys={json.dumps({suite: keys[suite] for suite in whole})}"]


def passed(needs, keys):
    """The suites that ran whole, which are those in <keys>, and passed. A gate also passes when its suite was skipped, so its build must have run."""
    gallery, feel = ["gallery-build", "gallery-shard", "gallery-ui"], ["feel-build", "feel-shard", "feel-fixture"]
    ran = {"gallery-iPhone": gallery, "gallery-iPad": gallery, "feel": feel, "motion": ["gallery-motion"], "duo": ["gallery-duo"], "phones": ["two-phones"], "xray": ["xray"],
           "feel-phones": ["feel-phones"]}
    done = [suite for suite in keys if all(needs[name]["result"] == "success" for name in ran[suite])]
    # The hitch probe's job can pass with a transition over the limit, so it says itself whether every test did.
    if (needs["gallery-motion"].get("outputs") or {}).get("passed") != "true":
        done = [suite for suite in done if suite != "motion"]
    return {suite: f"proof-{suite}-{keys[suite]}" for suite in done}


def selftest():
    files = tree("HEAD")
    read = {suite: set(reads(suite, "HEAD", files)) for suite in SUITES}
    has = lambda suite, start: any(path.startswith(start) for path in read[suite])
    # What each suite links, by hand, so a mistake in reading Package.swift fails here.
    for suite, yes, no in [
        ("gallery-iPhone", ["Sources/OuroHX/", "Sources/OuroHXTesting/", "Sources/OuroDeviceHub/", "Sources/OuroFeel/", "Sources/OuroFeelCore/",
                            "Sources/OuroIdeas/", "Sources/OuroReins/", "Sources/OuroAX/", "Sources/OuroA2UI/",
                            "Examples/OuroHXGallery/", "Package.swift", "scripts/ui-shards.py", "scripts/ci-simulator.py",
                            "Tests/OuroHXTests/BehaviourReplay.swift", "Tests/OuroHXTests/Specs/sheet.spec.json"],
         ["Sources/OuroIdeasService/", "Sources/OuroAXTesting/", "Examples/OuroFeelFixture/", "Examples/WebFoldHook/", "docs/", "Tests/OuroHXTests/Replay", "Tests/OuroFeelTests/", ".github/workflows/"]),
        ("duo", ["Sources/ouro-devicehub/", ".github/workflows/duo-tour.yml", "Sources/OuroHX/", "Examples/WebFoldHook/"], ["Sources/OuroAXTesting/", "upstream-sources.lock.json"]),
        ("feel", ["Sources/OuroHX/", "Sources/OuroFeel/", "Sources/OuroFeelCore/", "Sources/OuroFeelRecorder/", "Examples/OuroFeelFixture/"],
         ["Sources/OuroHXTesting/", "Examples/OuroHXGallery/"]),
        ("phones", ["Sources/OuroHXTesting/", "Sources/OuroHX/", "Examples/OuroTwoPhonesFixture/", "scripts/two-phones.py",
                    ".github/workflows/two-phones.yml"], ["Sources/OuroFeel/"]),
        ("xray", ["Sources/OuroAX/", "Sources/OuroAXTesting/", "Sources/OuroAXSkillsLint/", "Sources/OuroAXTestingProbe/", "Sources/ouro-ax-xray/",
                  "Templates/XrayProbe/", "Examples/OuroAXXrayFixture/", "scripts/xray-probe.sh", ".github/actions/"], ["Sources/OuroHX/", "Sources/OuroFeel/"]),
        ("feel-phones", [".github/workflows/feel-phones.yml"], ["Sources/", "Examples/", "scripts/", "Package.swift"]),
    ]:
        for start in yes:
            assert has(suite, start), f"{suite} should read {start}"
        for start in no:
            assert not has(suite, start), f"{suite} shouldn't read {start}"
    # A script any CI script or a suite's job runs is an input, unless NOT_INPUTS names it for a reason above.
    ci = jobs(git("show", f"HEAD:{WORKFLOW}"))
    for suite, of in SUITES.items():
        if "reads" in of:
            continue  # Its scripts are the newest release's, which its key names.
        text = "\n".join([ci[name] for name in of["jobs"]] + [git("show", f"HEAD:.github/workflows/{name}") for name in of["workflows"]])
        for script in set(re.findall(r"scripts/[\w./-]+\.(?:py|sh|mjs)", text)):
            assert script in read[suite], f"{suite} runs {script}, which its key leaves out"
        assert reads(suite, "HEAD", {"tools/unheard-of.txt": ""}) == ["tools/unheard-of.txt"], "a new file counts"
    # So does its list of shards: a branch that drops one can't prove the whole suite.
    for suite, shards in list(SHARDS.items()):
        whole = key(suite, "HEAD")
        SHARDS[suite] = shards[:-1]
        assert key(suite, "HEAD") != whole, f"{suite}'s shards aren't in its key"
        SHARDS[suite] = shards
    # A changed byte changes the key; a changed document doesn't.
    before = key("gallery-iPad", "HEAD")
    assert before == key("gallery-iPad", "HEAD") != key("gallery-iPhone", "HEAD")
    for path, moves in [("Sources/OuroHX/Tokens/OuroTokens.swift", True), ("Examples/OuroHXGallery/project.yml", True), ("README.md", False),
                        (next(p for p in files if p.startswith("Sources/OuroIdeasService/")), False)]:
        assert (key("gallery-iPad", "HEAD", {**files, path: "100644 blob changed"}) != before) == moves, path

    # What only a Mac compiles isn't an input of a suite on a simulator (ourostack/ouro-ui-apple#971 held six phones' jobs for it).
    swift = "import SwiftUI\n#if os(macOS) // menus\n#if DEBUG\nlet a = 1\n#else\nlet b = 2\n#endif\n#else\nlet c = 3\n#endif\nlet d = 4"
    assert without_mac(swift) == ("import SwiftUI\n#if os(macOS) // menus\n#else\nlet c = 3\n#endif\nlet d = 4", "#if DEBUG\nlet a = 1\n#else\nlet b = 2\n#endif")
    assert without_mac("#if os(iOS)\nx\n#elseif os(macOS)\ny\n#else\nz\n#endif") == ("#if os(iOS)\nx\n#elseif os(macOS)\n#else\nz\n#endif", "y")
    for whole in ("#if !os(macOS)\nx\n#else\ny\n#endif", "#if os(iOS) || os(macOS)\nx\n#endif", "#if os(macOS) && DEBUG\nx\n#endif", "#if os(macOS)\nx", "#endif\n#if os(macOS)\nx\n#endif",
                  'let s = """\n#if os(macOS)\nx\n#endif\n"""', "/*\n#if os(macOS)\n*/\nx\n#endif"):
        assert without_mac(whole) == (whole, ""), whole
    path = "Sources/OuroHX/Components/OuroSelect.swift"
    text = git("show", f"HEAD:{path}")
    block = re.search(r"(?m)^#if os\(macOS\)\n", text)
    assert block, f"{path} has no code for the Mac alone any more: name another file here"
    def with_text(new):
        blob = subprocess.run(["git", "hash-object", "-w", "--stdin"], input=new, check=True, capture_output=True, text=True).stdout.strip()
        return {**files, path: f"100644 blob {blob}"}
    for_mac, for_all = with_text(text[:block.end()] + "// changed\n" + text[block.end():]), with_text("// changed\n" + text)
    for suite in ("gallery-iPhone", "motion", "duo", "feel", "phones"):
        assert key(suite, "HEAD", for_mac) == key(suite, "HEAD") != key(suite, "HEAD", for_all), suite
    assert split("gallery-iPhone", "HEAD", for_mac)[1] != split("gallery-iPhone", "HEAD", files)[1] == split("gallery-iPhone", "HEAD", for_all)[1]
    package = git("show", "HEAD:Package.swift")
    assert "OuroDeviceHub" in on_the_mac("duo", package) and "OuroAXSkillsLint" in on_the_mac("gallery-iPhone", package)
    assert "OuroHX" not in on_the_mac("duo", package) and "OuroAX" in on_the_mac("xray", package)

    # A new release is a new key for the suite that runs its scripts, and for no other. Made-up ones: this job's checkout has no tags.
    assert key("feel-phones", "HEAD", release="v2.0.0 a") != key("feel-phones", "HEAD", release="v2.0.0 b")
    assert key("feel", "HEAD", release="v2.0.0 a") == key("feel", "HEAD", release="v2.0.0 b")
    assert re.search(r"tooling-ref: \$\{\{ needs\.paths\.outputs\.release \}\}", ci["feel-phones"]), "feel-phones runs the release its key names"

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
    old = {suite: "old" for suite in SUITES}
    assert runs("pull_request", "", keys, keys, none) == set()
    assert runs("pull_request", "", keys, {**keys, "xray": "old"}, none) == runs("pull_request", "", keys, {**keys, "xray": None}, none) == {"xray"}
    # Core's journeys and claims (#876): more than a version number waits for the tests that read them, and a version alone doesn't.
    texts = {"old": {JOURNEYS + "list.web.json": '{"version": "1.0.0", "x": 16}', CLAIMS: '{"version": "0.11.1", "id": "a"}'}}
    texts["version"] = {path: text.replace("1.0.0", "1.1.0").replace("0.11.1", "0.12.0") for path, text in texts["old"].items()}
    texts["journey"] = {**texts["version"], JOURNEYS + "list.web.json": '{"version": "1.0.0", "x": 18}'}
    texts["claim"] = {**texts["version"], CLAIMS: '{"version": "0.12.0", "id": "b"}'}
    texts["new"] = {**texts["old"], JOURNEYS + "chat.journey.json": "{}"}
    found = lambda name: vendored([*texts["new"], "README.md"], texts["old"].get, texts[name].get)
    assert [found(name) for name in ("version", "journey", "claim", "new")] == [set(), {"journeys"}, {"claims"}, {"journeys"}]
    core_pr = lambda core: dict(line.split("=", 1) for line in outputs(plan("pull_request", "", keys, old, some, core=core), keys, "", "pull_request", core))
    waits = core_pr({"journeys"})
    assert json.loads(waits["gallery-shards"]) == [{"shard": JOURNEY_SHARD, "device": "iPhone"}] and waits["gallery"] == waits["swift"] == "true"
    assert waits["keys"] == "{}", "one shard proves nothing for the suite"
    assert [core_pr({"claims"})[part] for part in ("gallery", "swift")] == ["false", "true"]
    assert [core_pr(set())[part] for part in ("gallery", "swift")] == ["false", "false"]
    args = subprocess.run([sys.executable, "-I", os.path.join(os.path.dirname(os.path.abspath(__file__)), "ui-shards.py"), "gallery", "args", JOURNEY_SHARD], check=True, capture_output=True, text=True).stdout
    assert JOURNEY_TEST in args, f"shard {JOURNEY_SHARD} no longer runs {JOURNEY_TEST}: change JOURNEY_SHARD"
    # The pull request's required checks wait for these jobs only while the jobs may run there.
    assert "pull_request" not in ci["swift"].split("steps:")[0], "the swift job must run on a pull request that changes core's files"
    # By hand: what the change touches, less what main tests after the merge.
    assert runs("workflow_dispatch", "", keys, old, none) == {"gallery-iPhone", "duo", "feel", "feel-phones"}
    assert runs("workflow_dispatch", "", keys, {**keys, "feel": "old"}, none) == {"feel"}
    assert runs("workflow_dispatch", "", keys, old, some) == set()
    assert runs("workflow_dispatch", "", keys, old, none, "", ["scripts/two-phones.py"]) == {"gallery-iPhone", "duo", "feel", "feel-phones", "phones"}
    assert runs("workflow_dispatch", "", keys, {}, none, "everything") == everything
    assert runs("workflow_dispatch", "", keys, keys, some, "duo swift") == {"duo"}, "a named part tests again"
    lines = lambda *args: dict(line.split("=", 1) for line in outputs(plan(*args), keys, args[5] if len(args) > 5 else ""))
    one = lines("workflow_dispatch", "", keys, keys, none, "gallery-2-iPhone feel-ipad")
    assert one["gallery-shards"] == '[{"shard": "2", "device": "iPhone"}]' and one["feel-shards"] == '[{"shard": "ipad"}]'
    assert one["keys"] == "{}", "part of a suite proves nothing"
    assert [one[part] for part in PACKAGE] == ["false"] * 3
    push = lines("push", "", keys, {}, lambda name: None if "iPad" in name else "link")
    assert len(json.loads(push["gallery-shards"])) == 4 and json.loads(push["keys"]) == {"gallery-iPad": "k"} and push["swift"] == "true"
    # The shards here are the ones scripts/ui-shards.py splits the tests into.
    shards = subprocess.run([sys.executable, "-I", os.path.join(os.path.dirname(os.path.abspath(__file__)), "ui-shards.py"), "check"], check=True, capture_output=True, text=True).stdout
    for suite, count in (("gallery", 4), ("feel", 3)):
        assert re.search(rf"{suite}.*\b{count} shards", shards), f"{suite} no longer has {count} shards: change SHARDS"
    feel = plan("workflow_dispatch", "", keys, keys, none, "feel")
    check_breaks(feel, "feel-3 feel-ipad")
    for refused in (lambda: named("gallry"), lambda: check_breaks(feel, "gallery-3-iPhone")):
        try:
            refused()
        except SystemExit:
            continue
        raise AssertionError("a misspelt part, or a broken shard that doesn't run, was let through")

    names = ["gallery-build", "gallery-shard", "gallery-ui", "gallery-motion", "gallery-duo", "two-phones", "feel-build", "feel-shard", "feel-fixture", "xray", "feel-phones"]
    needs = {name: {"result": "success", "outputs": {"passed": "true"}} for name in names}
    assert "motion" not in passed({**needs, "gallery-motion": {"result": "success", "outputs": {}}}, keys)
    assert set(passed(needs, keys)) == everything
    assert set(passed(needs, {"gallery-iPad": "k"})) == {"gallery-iPad"}
    for name in names:
        for result in ("failure", "cancelled", "skipped"):
            assert len(passed({**needs, name: {"result": result}}, keys)) < len(everything), (name, result)
    print("ci-proof: the self-test passed")


def main(args):
    if args == ["selftest"]:
        selftest()
    elif args[:1] == ["inputs"] and len(args) == 2 and args[1] in SUITES:
        print("\n".join(reads(args[1], "HEAD", tree("HEAD"))))
    elif args == ["plan"]:
        event = os.environ["GITHUB_EVENT_NAME"]
        keys = {suite: key(suite, "HEAD") for suite in SUITES}
        only = os.environ.get("ONLY", "") if event == "workflow_dispatch" else ""
        # A pull request is checked out as its merge into main, so its first parent is main without the change.
        before = {"pull_request": lambda: "HEAD^1", "workflow_dispatch": lambda: git("merge-base", "origin/main", "HEAD").strip()}.get(event)
        base, changed = {}, []
        if event == "workflow_dispatch" and not only.split() and before() == git("rev-parse", "HEAD").strip():
            only = "everything"  # A commit already on main changes nothing, so a run of it by hand is a run of main.
        if before and not only.split():
            base = {suite: base_key(suite, before()) for suite in SUITES}
            changed = git("-c", "core.quotePath=false", "diff", "--no-renames", "--name-only", before(), "HEAD").splitlines()
        def text(ref):
            tracked = tree(ref)
            return lambda path: git("show", f"{ref}:{path}") if path in tracked else None
        core = vendored(changed, text(before()), text("HEAD")) if event == "pull_request" else set()
        now = datetime.datetime.now(datetime.timezone.utc)
        fresh = "a rerun tests again" if os.environ.get("GITHUB_RUN_ATTEMPT", "1") != "1" else os.environ.get("FRESH", "")
        # The gallery's build for the Mac comes with its iPhone suite. A change to what only the Mac reads can skip that one.
        mac = lambda ref: split("gallery-iPhone", ref, tree(ref))[1]
        planned = plan(event, fresh, keys, base, lambda name: proof(name, now), only, changed, core)
        check_breaks(planned, os.environ.get("BREAKS", ""))
        with open(os.environ.get("GITHUB_STEP_SUMMARY") or os.devnull, "a") as summary:
            summary.write("### Mac suites\n\n| Suite | Runs | Why |\n| --- | --- | --- |\n")
            for suite, (does, why) in planned.items():
                summary.write(f"| {suite} | {'no' if not does else 'yes' if does is True else ', '.join(does)} | {why} |\n")
                print(f"{suite}: {'runs' if does else 'skipped'}, {why}", file=sys.stderr)
        mac_gallery = bool(event == "workflow_dispatch" and not planned["gallery-iPhone"][0] and mac(before()) != mac("HEAD"))
        print("\n".join(outputs(planned, keys, only, event, core) + [f"release={newest_release()}", f"mac-gallery={json.dumps(mac_gallery)}"]))
    elif args == ["passed"]:
        found = passed(json.loads(os.environ["NEEDS"]), json.loads(os.environ["KEYS"]))
        print("\n".join(f"{suite}={name}" for suite, name in found.items()))
    else:
        raise SystemExit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
