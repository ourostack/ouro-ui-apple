#!/usr/bin/env python3
"""Checks scripts/next-release.py on a small repository, offline: python3 -I scripts/test-next-release.py"""
import importlib.util
import os
import pathlib
import subprocess
import tempfile
import time
import unittest

here = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("next_release", here / "next-release.py")
tool = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tool)


class Release(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.addCleanup(self.folder.cleanup)
        self.addCleanup(os.chdir, os.getcwd())
        os.chdir(self.folder.name)
        tool.git("init", "-q", "-b", "main")
        self.commit("first", "Package.swift")
        tool.git("tag", "v1.21.1")

    def commit(self, message, path, hours_ago=0):
        file = pathlib.Path(path)
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(message)
        tool.git("add", "-A")
        when = f"{int(time.time() - hours_ago * 3600)} +0000"
        env = {**os.environ, "GIT_COMMITTER_DATE": when, "GIT_AUTHOR_DATE": when}
        subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false", "commit", "-qm", message], check=True, env=env)
        return tool.git("rev-parse", "HEAD").strip()

    def decide(self, *green):
        return tool.decide("v1.21.1", "main", set(green), time.time())

    def test_the_newest_commit_that_passed_is_released_whatever_merged_since(self):
        older = self.commit("a", "Sources/a.swift")
        passed = self.commit("b", "Sources/b.swift")
        self.commit("replaced while it waited", "Sources/c.swift")
        self.assertEqual(self.decide(older, passed), {"action": "release", "newest": "v1.21.1", "sha": passed, "overdue": 0, "why": ""})

    def test_a_commit_that_changes_only_a_test_proves_the_ones_before_it(self):
        self.commit("a", "Sources/a.swift")
        passed = self.commit("fix the test", "Tests/a.swift")
        self.assertEqual(self.decide(passed)["sha"], passed)

    def test_nothing_new_for_apps_releases_nothing(self):
        passed = [self.commit(path, path) for path in ("README.md", "Tests/a.swift", "scripts/test-a.sh", ".github/workflows/ci.yml", "Examples/a.swift")]
        self.assertEqual(self.decide(*passed)["action"], "none")

    def test_the_released_commit_is_not_released_again(self):
        self.assertEqual(self.decide(tool.git("rev-parse", "v1.21.1").strip())["action"], "none")

    def test_a_workflow_apps_call_is_released(self):
        passed = self.commit("a", ".github/workflows/feel-phones.yml")
        self.assertEqual(self.decide(passed)["action"], "release")

    def test_work_no_run_has_proved_for_long_is_overdue(self):
        self.commit("a", "Sources/a.swift", hours_ago=15)
        self.commit("b", "Sources/b.swift", hours_ago=1)
        self.assertEqual((self.decide()["action"], self.decide()["overdue"]), ("none", 15))

    def test_a_change_and_its_revert_are_not_overdue(self):
        self.commit("a", "Sources/a.swift", hours_ago=20)
        tool.git("rm", "-q", "Sources/a.swift")
        reverted = self.commit("revert a", "Tests/a.swift", hours_ago=19)
        self.assertEqual((self.decide(reverted)["action"], self.decide(reverted)["overdue"]), ("none", 0))

    def test_a_tag_with_no_release_stops_it_and_is_named_once_overdue(self):
        passed = self.commit("a", "Sources/a.swift", hours_ago=15)
        held = tool.decide("v1.21.1", "main", {passed}, time.time(), ["v1.9.0", "v1.21.1", "v1.21.2", "vnext"])
        self.assertEqual((held["action"], held["overdue"]), ("none", 15))
        self.assertIn("v1.21.2", held["why"])
        self.assertEqual(tool.decide("v1.21.1", "main", {passed}, time.time(), ["v1.9.0", "v1.21.1"])["action"], "release")

    def test_claims_that_keep_failing_on_a_commit_stop_until_a_newer_one(self):
        failed = self.commit("a", "Sources/a.swift")
        def decide(*green):
            return tool.decide("v1.21.1", "main", set(green), time.time(), [], lambda sha: 2 if sha == failed else 0)
        self.assertEqual(decide(failed)["action"], "none")
        fixed = self.commit("b", "Sources/b.swift")
        self.assertEqual(decide(failed, fixed)["sha"], fixed)
        self.assertEqual(tool.decide("v1.21.1", "main", {failed}, time.time(), [], lambda sha: 1)["sha"], failed)

    def test_only_claims_that_passed_in_the_ci_run_are_used(self):
        name = pathlib.Path(here.parent, ".github/workflows/ios27-claims.yml").read_text(encoding="utf-8")
        self.assertIn(f"name: {tool.CLAIMS_JOB}\n", name)
        job = f"The release's claims / {tool.CLAIMS_JOB}"
        self.assertEqual(tool.claims_run("7", f"Core provenance\tsuccess\n{job}\tsuccess\n"), "7")
        for jobs in ("", "Core provenance\tsuccess\n", f"{job}\tfailure\n", f"{job}\tskipped\n"):
            self.assertIsNone(tool.claims_run("7", jobs), jobs)
        self.assertIsNone(tool.claims_run("", ""))

    def test_fresh_work_and_a_test_are_not_overdue(self):
        self.commit("a", "Tests/a.swift", hours_ago=30)
        self.commit("b", "Sources/b.swift", hours_ago=2)
        self.assertEqual(self.decide()["overdue"], 0)

    def test_waiting_work_is_told_apart_from_nothing_to_release(self):
        self.commit("a", "Tests/a.swift")
        self.assertEqual(self.decide()["waiting"], "")
        failed = self.commit("b", "Sources/b.swift")
        self.assertIn("no commit with it has passed CI", self.decide()["waiting"])
        self.assertIn("the claims failed", tool.decide("v1.21.1", "main", {failed}, time.time(), [], lambda sha: 2)["waiting"])

    def test_the_version_follows_what_changed(self):
        fixed = "-    let a = 1\n+    let a = 2\n+    /// A public thing to know\n+public import SwiftUI"
        self.assertEqual(tool.next_version("v1.21.1", ["Fix a"], fixed), "1.21.2")
        moved = "-    public func a() {}\n+public func a() {}"
        self.assertEqual(tool.next_version("v1.21.1", ["Move a"], moved), "1.21.2")
        value = "-    public static let primary = OuroColor(0x111111)\n+    public static let primary = OuroColor(0x222222)"
        self.assertEqual(tool.next_version("v1.21.1", ["Darker"], value), "1.21.2")
        switch = "+        case .a: return 1\n+        case limit: return 2\n+        case let b?: return 3"
        self.assertEqual(tool.next_version("v1.21.1", ["Fix a"], switch), "1.21.2")
        for new in ("+    case ghost", "+    case failed(reason: String)", "+    public init(_ name: String) {", "+    @MainActor public static func b() {}", "+open class C {"):
            self.assertEqual(tool.next_version("v1.21.1", ["Add b"], new), "1.22.0", new)
        self.assertEqual(tool.next_version("v1.21.1", ["Fix a", "Breaking: drop c"], fixed), "2.0.0")

    def test_the_notes_list_what_apps_get(self):
        self.commit("A button keeps its words (#1)\n\nWhy.", "Sources/a.swift")
        self.commit("A test (#2)", "Tests/a.swift")
        self.commit("Ouro Feel says why (#3)", "scripts/feel.py")
        self.assertEqual(tool.notes("v1.21.1", "main"), "- Ouro Feel says why (#3)\n- A button keeps its words (#1)\n")

    def test_the_install_lines_move(self):
        os.chdir(here.parent)
        for path in tool.INSTALL_LINES:
            text = pathlib.Path(path).read_text(encoding="utf-8")
            moved = tool.install_line(text, "9.8.7")
            self.assertEqual(moved.count('exact: "9.8.7"'), 1, path)
        with self.assertRaises(SystemExit):
            tool.install_line("Add the package.", "9.8.7")


if __name__ == "__main__":
    unittest.main()
