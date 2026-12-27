#!/usr/bin/env python3
"""Decides Ouro UI for Apple's next release, for .github/workflows/release.yml.

    python3 -I scripts/next-release.py decide             prints the decision as JSON (needs gh, and a clone with tags)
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
OWN = re.compile(r"^scripts/(test-|next-release\.py$|release-gate\.sh$|last-finished-main\.sh$|ios27-claims\.sh$|check-provenance\.py$)")
# How long merged work may wait before an issue says so. A judgment: main's run and the claims take 2 to 6 hours when Macs are short.
OVERDUE_HOURS = 12
INSTALL_LINES = ["README.md", "docs/ouro-feel/README.md"]


def git(*args):
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout


# A public declaration in a Swift file's diff.
PUBLIC = re.compile(r"^[+-]\s*((?:@\S+\s+)*(?:public|open)\s+(?!import\b|extension\b).*)", re.M)


def adds_api(diff):
    """Whether a diff of Swift files declares something public that it doesn't also take away, as a moved line does."""
    lines = [(match[0][0], match[1].strip()) for match in PUBLIC.finditer(diff)]
    return bool({text for sign, text in lines if sign == "+"} - {text for sign, text in lines if sign == "-"})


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


def decide(newest, main, green, now):
    """`green` is the commits whose CI run on main passed. `release` has a commit to release; `none` has not."""
    waiting = commits(newest, main)
    ready = next((sha for sha in git("rev-list", "--first-parent", f"{newest}..{main}").split() if sha in green), None)
    # A commit with nothing new for apps may still be the newest proof of one that has.
    if ready and shipped(newest, ready):
        return {"action": "release", "newest": newest, "sha": ready, "overdue": 0}
    hours = (now - int(git("show", "-s", "--format=%ct", waiting[-1]))) / 3600 if waiting else 0
    return {"action": "none", "newest": newest, "sha": "", "overdue": int(hours) if hours >= OVERDUE_HOURS else 0}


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
        print(json.dumps(decide(newest, "origin/main", green, time.time())))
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
