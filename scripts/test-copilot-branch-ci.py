#!/usr/bin/env python3
"""Offline regression tests for automatic branch CI (#746); makes no API calls."""
import copy
import importlib.util
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("branch_ci", ROOT / "scripts/copilot-branch-ci.py")
ci = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ci)

REPO = "ourostack/ouro-ui-apple"
SHA = "a" * 40


class BranchCITests(unittest.TestCase):
    def setUp(self):
        self.pr = {"number": 746, "state": "open", "draft": False, "changed_files": 1,
                   "head": {"ref": "copilot/fix", "sha": SHA, "repo": {"full_name": REPO}},
                   "base": {"ref": "main", "repo": {"full_name": REPO}}}
        self.event = {"action": "ready_for_review", "repository": {"full_name": REPO},
                      "sender": {"login": "reviewer", "type": "User"},
                      "pull_request": copy.deepcopy(self.pr)}
        self.files = [{"filename": "Sources/OuroHX/Components/OuroButton.swift"}]
        self.runs = []
        self.permission = "write"
        self.reads = []
        self.posts = []
        self.final = None
        self.pr_reads = 0

    def get(self, path):
        self.reads.append(path)
        if path.endswith("/permission"):
            return {"permission": self.permission}
        if path.endswith("/pulls/746"):
            self.pr_reads += 1
            return self.final if self.pr_reads > 1 and self.final else self.pr
        if "/files?" in path:
            page = int(path.split("page=")[-1])
            return self.files[(page - 1) * 100:page * 100]
        if "/runs?" in path:
            self.assertIn(f"head_sha={SHA}", path)
            page = int(path.split("page=")[-1])
            return {"workflow_runs": self.runs[(page - 1) * 100:page * 100]}
        self.fail(f"Unexpected read: {path}")

    def run_ci(self):
        return ci.start(self.event, REPO, self.get, lambda *args: self.posts.append(args))

    def run_record(self, **changes):
        return {"head_sha": SHA, "head_repository": {"full_name": REPO},
                "head_branch": "copilot/fix", "event": "workflow_dispatch",
                "html_url": "https://github.com/ourostack/ouro-ui-apple/actions/runs/1",
                **changes}

    def test_ready_dispatches_existing_ci_with_default_selection(self):
        self.assertIn("Started ci.yml", self.run_ci())
        self.assertEqual(self.posts, [(f"repos/{REPO}/actions/workflows/ci.yml/dispatches",
                                      {"ref": "copilot/fix", "inputs": {}})])
        self.assertEqual(self.pr_reads, 2)

    def test_only_a_human_ready_event_is_accepted(self):
        for action in ("opened", "synchronize", "reopened", "closed"):
            with self.subTest(action=action):
                self.event["action"] = action
                self.assertIn("No CI started", self.run_ci())
        self.event["action"] = "ready_for_review"
        self.event["sender"]["type"] = "Bot"
        self.run_ci()
        self.assertEqual(self.reads, [])
        self.assertEqual(self.posts, [])

    def test_requires_write_permission(self):
        for permission in ("read", "triage", "none"):
            self.permission = permission
            self.assertIn("write access", self.run_ci())
        self.assertEqual(self.posts, [])
        for permission in ("admin", "maintain"):
            self.permission = permission
            self.assertIn("Started ci.yml", self.run_ci())

    def test_untrusted_or_unready_pr_is_rejected(self):
        for change in (
            lambda pr: pr.update(draft=True),
            lambda pr: pr.update(state="closed"),
            lambda pr: pr["head"].update(repo={"full_name": "fork/repo"}),
            lambda pr: pr["head"].update(repo=None),
            lambda pr: pr["head"].update(ref="feature/fix"),
            lambda pr: pr["base"].update(ref="other"),
            lambda pr: pr["base"].update(repo={"full_name": "fork/repo"}),
        ):
            with self.subTest(change=change):
                bad = copy.deepcopy(self.event)
                change(bad["pull_request"])
                self.assertIn("No CI started", ci.start(bad, REPO, self.get, self.posts.append))
        bad = copy.deepcopy(self.event)
        bad["repository"]["full_name"] = "fork/repo"
        ci.start(bad, REPO, self.get, self.posts.append)
        self.assertEqual(self.reads, [])
        self.assertEqual(self.posts, [])

    def test_tested_inputs_and_documentation_only(self):
        for path in ("Sources/NewKit/data.json", "Tests/NewKitTests/data.json", "Plugins/New/plugin.swift",
                     "Package.swift", "Package.resolved", "README.md", "scripts/docc.sh", "scripts/api-break.sh",
                     "scripts/readme-app.sh", "scripts/new-app.sh", "Templates/App/Sources/App.swift", "Examples/OuroHXGallery/project.yml", "Templates/XrayProbe/project.yml",
                     ".github/workflows/ci.yml", ".github/workflows/duo-tour.yml",
                     ".github/workflows/feel-phones.yml", "scripts/ci-simulator.py", "tools/new-input.txt"):
            with self.subTest(path=path):
                self.assertTrue(ci.tested({path}))
        for path in ("docs/guide.md", "AGENTS.md", "CLAUDE.md", ".gitignore",
                     "scripts/test-copilot-branch-ci.py", "scripts/copilot-branch-ci.py",
                     ".github/workflows/copilot-branch-ci.yml"):
            with self.subTest(path=path):
                self.assertFalse(ci.tested({path}))
        self.files = [{"filename": "docs/guide.md"}]
        self.assertIn("no input", self.run_ci())
        self.assertEqual(self.posts, [])

    def test_rename_and_deleted_input_count(self):
        self.files = [{"filename": "docs/old.md",
                       "previous_filename": "Tests/OldTests/data.json", "status": "renamed"}]
        self.assertIn("Started ci.yml", self.run_ci())
        self.files = [{"filename": "Tests/OldTests/data.json", "status": "removed"}]
        self.assertIn("Started ci.yml", self.run_ci())

    def test_any_prior_dispatch_blocks_even_partial_or_cancelled(self):
        for status, conclusion in (("queued", None), ("in_progress", None), ("completed", "success"),
                                   ("completed", "failure"), ("completed", "cancelled")):
            with self.subTest(status=status, conclusion=conclusion):
                self.runs = [self.run_record(status=status, conclusion=conclusion,
                                             display_title="CI by hand, swift")]
                self.assertIn("already has CI", self.run_ci())
        self.assertEqual(self.posts, [])

    def test_linux_pr_other_workflow_events_fork_and_other_sha_do_not_count(self):
        self.runs = [self.run_record(event="pull_request"),
                     self.run_record(event="push", head_branch="other"),
                     self.run_record(head_sha="b" * 40),
                     self.run_record(head_repository={"full_name": "fork/repo"})]
        self.assertIn("Started ci.yml", self.run_ci())

    def test_main_run_counts(self):
        self.runs = [self.run_record(event="push", head_branch="main")]
        self.assertIn("already has CI", self.run_ci())
        self.assertEqual(self.posts, [])

    def test_files_and_runs_are_paginated(self):
        self.files = [{"filename": f"docs/{i}.md"} for i in range(100)] + self.files
        self.pr["changed_files"] = len(self.files)
        self.runs = [self.run_record(event="pull_request") for _ in range(100)] + [self.run_record()]
        self.assertIn("already has CI", self.run_ci())
        self.assertTrue(any("/files?per_page=100&page=2" in path for path in self.reads))
        self.assertTrue(any("/runs?" in path and "page=2" in path for path in self.reads))
        self.assertEqual(self.posts, [])

    def test_incomplete_file_listing_fails_closed(self):
        self.pr["changed_files"] = 3001
        with self.assertRaisesRegex(RuntimeError, "incomplete"):
            self.run_ci()
        self.assertEqual(self.posts, [])

    def test_stale_head_or_state_fails_closed(self):
        for field, value in (("draft", True), ("state", "closed")):
            self.final = {**self.pr, field: value}
            self.assertIn("changed", self.run_ci())
        self.final = copy.deepcopy(self.pr)
        self.final["head"]["sha"] = "b" * 40
        self.assertIn("changed", self.run_ci())
        self.assertEqual(self.posts, [])
        self.pr["head"]["sha"] = "b" * 40
        self.assertIn("changed", self.run_ci())

    def test_read_failure_and_uncertain_dispatch_are_not_retried(self):
        with self.assertRaises(OSError):
            ci.start(self.event, REPO, lambda path: (_ for _ in ()).throw(OSError("unavailable")),
                     self.posts.append)
        self.assertEqual(self.posts, [])
        with patch.object(ci, "gh") as dispatch:
            dispatch.side_effect = subprocess.TimeoutExpired("gh", 30)
            with self.assertRaises(subprocess.TimeoutExpired):
                ci.start(self.event, REPO, self.get, dispatch)
            self.assertEqual(dispatch.call_count, 1)

    def test_workflow_never_checks_out_pr_code_or_runs_on_push(self):
        text = (ROOT / ".github/workflows/copilot-branch-ci.yml").read_text()
        self.assertIn("  pull_request:\n    types: [ready_for_review]", text)
        # GitHub refuses this trigger in a public repository by default (#746).
        self.assertNotIn("  pull_request_target:", text)
        self.assertNotIn("synchronize", text)
        self.assertNotIn("  push:", text)
        self.assertIn("ref: ${{ github.event.repository.default_branch }}", text)
        self.assertNotIn("pull_request.head.sha", text)
        self.assertNotIn("pull_request.head.ref }}", text)
        self.assertIn("persist-credentials: false", text)
        self.assertIn("cancel-in-progress: false", text)
        self.assertNotIn("macos", text)


if __name__ == "__main__":
    unittest.main()
