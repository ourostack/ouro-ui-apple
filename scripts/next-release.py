#!/usr/bin/env python3
"""Decides Ouro UI for Apple's next release, for .github/workflows/release.yml.

    python3 -I scripts/next-release.py decide             prints the decision as JSON (needs gh, and a clone with tags)
    python3 -I scripts/next-release.py ships <sha>        prints whether a release of <sha> would give apps something new
    python3 -I scripts/next-release.py version <tag> <sha>  prints the version that releases <sha> after <tag>
    python3 -I scripts/next-release.py notes <tag> <sha>  prints what changed in <sha> since <tag>, for the release notes
    python3 -I scripts/next-release.py readme <version>   moves the install lines to <version>

It releases the newest commit on main whose own CI run passed, however much has merged since: a push never cancels a run that
has started, so nobody holds a merge for a release. A change to the README, a test or an example alone releases nothing.
The version follows the README's rule: public API that is new since the last release makes it a minor release, a pull request titled
`Breaking:` a major one, and anything else a patch.
"""
import json
import os
import re
import subprocess
import sys
import time

# What an app gets from a release: the package, and the workflows it calls at the release's tag with the scripts they run.
SHIPPED = ["Package.swift", "Sources", "Plugins", "Templates", "scripts", ".github/actions", ".github/workflows/duo-tour.yml",
           ".github/workflows/feel-phones.yml", ".github/workflows/two-phones.yml", ".github/workflows/xray-app.yml"]
# Scripts only this repository runs.
OWN = re.compile(r"^scripts/(test-|next-release\.py$|release-gate\.sh$|last-finished-main\.sh$|ios27-claims\.sh$|check-provenance\.py$|check-claims\.py$|ci-proof\.py$)")
# How long merged work may wait before an issue says so. A judgment: main's run and the claims take 2 to 6 hours when Macs are short.
OVERDUE_HOURS = 12
# How often the claims may fail on one commit before only a start by hand tries it again: they hold a scarce Mac for up to 95 minutes.
TRIES = 2
CLAIMS_STATUS = "iOS 27 claims"
CLAIMS_JOB = "Component claims on iOS 27 (Xcode 27.2)"  # ios27-claims.yml's job. GitHub puts the calling job's name before it.
INSTALL_LINES = ["README.md", "docs/ouro-feel/README.md"]


def git(*args):
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout


# A public declaration, or an enum's case, in a Swift file's diff. A case doesn't say whether its enum is public.
PUBLIC = re.compile(r"^([+-])\s*((?:@\S+\s+)*(?:public|open)\s+(?!import\b|extension\b).*|(?:indirect\s+)?case\s+(?!let\b|var\b|is\b)[a-z_`].*)", re.M)


def declaration(line):
    """A declaration without its value or body, or None for a switch's case."""
    if re.match(r"(indirect\s+)?case\s", line):
        return None if ":" in re.sub(r"\(.*\)", "", line) else line.strip()
    return re.split(r"\s*\{|\s=\s", line)[0].strip()


def adds_api(diff):
    """Whether a diff of Swift files declares something apps can use that it doesn't also take away, as a moved line does."""
    lines = [(sign, declaration(line)) for sign, line in PUBLIC.findall(diff)]
    return bool({text for sign, text in lines if sign == "+" and text} - {text for sign, text in lines if sign == "-"})


def next_version(newest, titles, diff):
    """The version after <newest>, from the titles of the commits it releases and the diff of their Swift files."""
    major, minor, patch = (int(n) for n in newest.lstrip("v").split("."))
    if any(title.startswith("Breaking:") for title in titles):
        return f"{major + 1}.0.0"
    return f"{major}.{minor + 1}.0" if adds_api(diff) else f"{major}.{minor}.{patch + 1}"


def shipped(since, until):
    """The files apps get that differ between two commits."""
    names = git("-c", "core.quotePath=false", "diff", "--no-renames", "--name-only", since, until, "--", *SHIPPED).splitlines()
    return [name for name in names if not OWN.match(name)]


def commits(since, until):
    """The commits of main in <until> and not in <since>, newest first, whose own change reaches apps."""
    return [sha for sha in git("rev-list", "--first-parent", f"{since}..{until}").split() if shipped(f"{sha}^", sha)]


def unpublished(newest, tags):
    """A version tag newer than the newest release: someone is releasing it by hand, or left it behind."""
    number = lambda tag: tuple(int(n) for n in tag[1:].split("."))
    later = [tag for tag in tags if re.fullmatch(r"v\d+\.\d+\.\d+", tag) and number(tag) > number(newest)]
    return max(later, key=number, default=None)


def decide(newest, main, green, now, tags=(), failures=lambda sha: 0):
    """`green` is the commits whose CI run on main passed, `failures` how often the claims failed on one. `release` has a commit
    to release; `none` has not. `waiting` says what merged work waits for, and `why` repeats it once that has taken too long."""
    waiting = commits(newest, main)
    ready = next((sha for sha in git("rev-list", "--first-parent", f"{newest}..{main}").split() if sha in green), None)
    tag = unpublished(newest, tags)
    # A commit with nothing new for apps may still be the newest proof of one that has.
    if tag:
        why = f"the tag {tag} has no release. Publish it, or delete the tag"
    elif not ready or not shipped(newest, ready):
        why = "no commit with it has passed CI on main. A failure is a bug to fix. If somebody cancelled a run that hadn't failed, start it again with `gh run rerun <run id>`"
    elif failures(ready) >= TRIES:
        why = f"the claims failed {TRIES} times on {ready}, the newest commit that passed CI. Fix the claim on main. If the Mac or the network failed, `gh workflow run release.yml` tries that commit again"
    else:
        return {"action": "release", "newest": newest, "sha": ready, "overdue": 0, "why": ""}
    waits = bool(waiting and shipped(newest, main))
    hours = (now - int(git("show", "-s", "--format=%ct", waiting[-1]))) / 3600 if waits else 0
    late = hours >= OVERDUE_HOURS
    return {"action": "none", "newest": newest, "sha": "", "overdue": int(hours) if late else 0, "why": why if late else "", "waiting": why if waits else ""}


def claims_run(run, jobs):
    """The CI run whose claims a release can use: <run> when its claims passed, or None. `jobs` has a name, a tab and a conclusion each."""
    ended = dict(line.rsplit("\t", 1) for line in jobs.splitlines())
    return run if run and any(name.endswith(CLAIMS_JOB) and conclusion == "success" for name, conclusion in ended.items()) else None


def notes(newest, sha):
    return "".join("- " + git("show", "-s", "--format=%s", commit) for commit in commits(newest, sha))


def install_line(text, version):
    """Every install line's version replaced; text with none fails, so a reworded README can't go stale unseen."""
    out, count = re.subn(r'(ourostack/ouro-ui-apple(?:\.git)?", exact: ")\d+\.\d+\.\d+(")', rf"\g<1>{version}\g<2>", text)
    if not count:
        raise SystemExit('No line installs ouro-ui-apple with `exact: "X.Y.Z"`. Fix: scripts/next-release.py, install_line.')
    return out


def gh(path, query):
    return subprocess.run(["gh", "api", f"repos/{os.environ['GITHUB_REPOSITORY']}/{path}", "--jq", query], check=True, capture_output=True, text=True).stdout


def main(args):
    if args == ["decide"]:
        newest = gh("releases/latest", ".tag_name").strip()
        green = set(gh("actions/workflows/ci.yml/runs?branch=main&event=push&status=success&per_page=100", ".workflow_runs[].head_sha").split())
        by_hand = os.environ.get("GITHUB_EVENT_NAME") == "workflow_dispatch"

        def failures(sha):
            states = gh(f"commits/{sha}/statuses?per_page=100", f'.[] | select(.context == "{CLAIMS_STATUS}") | .state').split()
            return 0 if by_hand else states.count("failure")

        found = decide(newest, "origin/main", green, time.time(), git("tag", "--list").split(), failures)
        if found["action"] == "release":
            run = gh(f"actions/workflows/ci.yml/runs?head_sha={found['sha']}&branch=main&event=push&status=success", ".workflow_runs[0].id // empty").strip()
            jobs = gh(f"actions/runs/{run}/jobs?per_page=100", '.jobs[] | "\\(.name)\\t\\(.conclusion)"') if run else ""
            found["claims"] = claims_run(run, jobs)
        print(json.dumps(found))
    elif len(args) == 2 and args[0] == "ships":
        print("true" if shipped(gh("releases/latest", ".tag_name").strip(), args[1]) else "false")
    elif len(args) == 3 and args[0] == "version":
        titles = [git("show", "-s", "--format=%s", sha) for sha in commits(args[1], args[2])]
        print(next_version(args[1], titles, git("diff", "--unified=0", args[1], args[2], "--", "Sources/*.swift")))
    elif len(args) == 3 and args[0] == "notes":
        print(notes(args[1], args[2]), end="")
    elif len(args) == 2 and args[0] == "readme":
        for path in INSTALL_LINES:
            with open(path, encoding="utf-8") as file:
                text = install_line(file.read(), args[1])
            with open(path, "w", encoding="utf-8") as file:
                file.write(text)
    else:
        raise SystemExit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
