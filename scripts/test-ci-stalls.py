#!/usr/bin/env python3
"""Checks scripts/ci-stalls.py, offline: python3 -I scripts/test-ci-stalls.py"""
import importlib.util
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location("stalls", Path(__file__).parent / "ci-stalls.py")
stalls = importlib.util.module_from_spec(spec)
spec.loader.exec_module(stalls)

LOG = """Test Case '-[U.Feel testA]' started.
    t =     1.00s Tap "Me" Button
    t =    44.60s     Requesting snapshot of accessibility hierarchy for app with pid 9
<unknown>:0: error: -[U.Feel testA] : Failed to get matching snapshots: Timed out while evaluating UI query.
"""
SAMPLE = """Call graph:
    2500 Thread_1   DispatchQueue_1: com.apple.main-thread  (serial)
    + 2500 start  (in dyld) + 6992  [0x1]
    +   2500 main  (in App) + 20  [0x2]
    +     2000 PlayArea.body.getter  (in App) + 20  [0x3]
    +     500 other  (in App) + 20  [0x4]
    2500 Thread_2
"""


class Stalls(unittest.TestCase):
    def test_a_stall_names_the_test_the_step_and_the_main_thread(self):
        text = stalls.report("iPhone Duo, go 1", LOG, [SAMPLE])
        self.assertIn("`Feel/testA`: Failed to get matching snapshots: Timed out while evaluating UI query.", text)
        self.assertIn("`Requesting snapshot of accessibility hierarchy for app with pid 9`", text)
        self.assertIn("`start > main > PlayArea.body.getter`", text)

    def test_without_a_sample_it_says_so(self):
        self.assertIn("No sample", stalls.report("iPhone 17, go 2", LOG, ["Call graph:\n"]))

    def test_a_run_that_was_stopped(self):
        text = stalls.report("iPhone 17, go 1", "ci-quiet-watch: xcodebuild wrote nothing for 600 s; stopped it\n", [])
        self.assertIn("`the whole run`: xcodebuild wrote nothing for 600 s", text)


unittest.main()
