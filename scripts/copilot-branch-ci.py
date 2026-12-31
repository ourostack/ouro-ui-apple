#!/usr/bin/env python3
"""Dispatch ci.yml once when a human with write access marks a cloud PR ready (#746).

Runs from the default branch, never imports or executes the PR's code. Changed
files and earlier runs come from GitHub; ci-proof supplies the suite input rules.
"""
import importlib.util
import json
import os
from pathlib import Path
import subprocess
from urllib.parse import quote

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("ci_proof", ROOT / "scripts/ci-proof.py")
proof = importlib.util.module_from_spec(spec)
spec.loader.exec_module(proof)


def gh(path, body=None):
    args = ["gh", "api", path]
    if body is not None:
        args += ["--method", "POST", "--input", "-"]
    done = subprocess.run(args, input=json.dumps(body) if body is not None else None,
                          check=True, capture_output=True, text=True, timeout=30)
    return json.loads(done.stdout) if done.stdout.strip() else None


def pages(path, get, field=None):
    for page in range(1, 31):
        result = get(f"{path}{'&' if '?' in path else '?'}per_page=100&page={page}")
        rows = result[field] if field else result
        yield from rows
        if len(rows) < 100:
            return
    raise RuntimeError("GitHub's file/run listing is incomplete; no CI was started.")


def eligible(pr, repo, sha):
    return (pr["state"] == "open" and not pr["draft"]
            and pr["head"]["repo"] is not None
            and pr["head"]["repo"]["full_name"] == repo
            and pr["head"]["ref"].startswith("copilot/")
            and pr["head"]["sha"] == sha
            and pr["base"]["repo"]["full_name"] == repo
            and pr["base"]["ref"] == "main")


def tested(paths):
    # Package tests are not simulator-suite inputs, but the by-hand run builds
    # and tests them too. Renamed/deleted inputs must count just like additions.
    package_inputs = {"Package.swift", "Package.resolved", "README.md",
                      ".github/workflows/ci.yml", "scripts/api-break.sh",
                      "scripts/docc.sh", "scripts/readme-app.sh", "scripts/new-app.sh",
                      "scripts/starter-app.sh", "scripts/tested-packages.sh"}
    if any(path in package_inputs or path.startswith(("Sources/", "Tests/", "Plugins/", "Templates/App/"))
           for path in paths):
        return True
    package = (ROOT / "Package.swift").read_text()
    for suite, config in proof.SUITES.items():
        project = (ROOT / config["project"]).read_text() if "project" in config else ""
        if any(proof.inputs(suite, paths, package, project)):
            return True
    return False


def start(event, repo, get=gh, dispatch=gh):
    if event.get("action") != "ready_for_review" or event["sender"]["type"] != "User":
        return "No CI started: not a human's ready-for-review event."
    sha = event["pull_request"]["head"]["sha"]
    if event["repository"]["full_name"] != repo or not eligible(event["pull_request"], repo, sha):
        return "No CI started: not a ready, same-repository cloud branch targeting main."
    api = f"repos/{repo}"
    permission = get(f"{api}/collaborators/{quote(event['sender']['login'], safe='')}/permission")
    if permission["permission"] not in ("admin", "maintain", "write"):
        return "No CI started: marking it ready requires a person with write access."
    number = event["pull_request"]["number"]
    pr = get(f"{api}/pulls/{number}")
    if not eligible(pr, repo, sha):
        return "No CI started: the pull request changed or is no longer ready."
    files = list(pages(f"{api}/pulls/{number}/files", get))
    if len(files) != pr["changed_files"]:
        raise RuntimeError("GitHub's changed-file listing is incomplete; no CI was started.")
    paths = {path for file in files for path in (file["filename"], file.get("previous_filename")) if path}
    if not tested(paths):
        return "No CI started: no input tested by the branch run changed."
    runs = pages(f"{api}/actions/workflows/ci.yml/runs?head_sha={sha}", get, "workflow_runs")
    for run in runs:
        # pull_request runs are Linux-only, so they cannot replace branch CI.
        # Any dispatch counts, even a partial, failed, cancelled or queued run.
        if (run["head_sha"] == sha and (run.get("head_repository") or {}).get("full_name") == repo
                and (run["event"] == "workflow_dispatch"
                     or (run["event"] == "push" and run["head_branch"] == "main"))):
            return f"No CI started: this commit already has CI at {run['html_url']}."
    if not eligible(get(f"{api}/pulls/{number}"), repo, sha):
        return "No CI started: the pull request changed while its inputs/runs were checked."
    # Do not retry an uncertain write. Dispatch uses a branch ref; a concurrent
    # push can advance it after the final read, and CI then tests that newer head.
    dispatch(f"{api}/actions/workflows/ci.yml/dispatches",
             {"ref": pr["head"]["ref"], "inputs": {}})
    return "Started ci.yml on the cloud branch; read its CI checks before enabling auto-merge."


if __name__ == "__main__":
    with open(os.environ["GITHUB_EVENT_PATH"]) as file:
        event = json.load(file)
    print(start(event, os.environ["GITHUB_REPOSITORY"]))
