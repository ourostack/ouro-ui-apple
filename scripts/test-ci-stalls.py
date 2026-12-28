#!/usr/bin/env python3
"""Checks scripts/ci-stalls.py, offline: python3 -I scripts/test-ci-stalls.py"""
import importlib.util
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

spec = importlib.util.spec_from_file_location("stalls", Path(__file__).parent / "ci-stalls.py")
stalls = importlib.util.module_from_spec(spec)
spec.loader.exec_module(stalls)

LOG = """Test Case '-[U.Feel testA]' started.
    t =     0.00s Start Test at 2026-12-27 09:56:00.751
    t =     1.00s Tap "Me" Button
    t =    44.60s     Requesting snapshot of accessibility hierarchy for app with pid 9
<unknown>:0: error: -[U.Feel testA] : Failed to get matching snapshots: Timed out while evaluating UI query.
Test Case '-[U.Feel testA]' failed (300.000 seconds).
"""
HELD = LOG.replace("Timed out while evaluating UI query.", "Unable to perform work on main run loop, process main thread busy for 30.0s")
AT = "/Users/runner/Library/Developer/CoreSimulator/Devices/D/data/Containers/Bundle/Application/B/"
# As spindump writes the calls, from Poopalz run 52085249132: SettingsView's body ran over and over (#477).
OWN = """  240  start + 6688 (dyld + 204416) [0x1] 1-240
    240  static PoopalzApp.$main() + 40 (<compiler-generated> in Poopalz.debug.dylib + 3765500) [0x2] 1-240
      240  ??? [0x3] 1-240
        20   protocol witness for View.body.getter in conformance SettingsView + 52 (<compiler-generated> in Poopalz.debug.dylib + 9) [0x4] 1-20
          20   SettingsView.body.getter + 772 (SettingsView.swift:40,10 in Poopalz.debug.dylib + 8) [0x5] 1-20
            20   closure #1 in SettingsView.body.getter + 672 (SettingsView.swift:13,13 in Poopalz.debug.dylib + 7) [0x6] 1-20
        220  ??? [0x7] 21-240
"""
# From run 52098081982: a Mac so slow that XCUITest's own search of the screen didn't finish.
XCUITEST = """  240  start + 6688 (dyld + 204416) [0x1] 1-240
    240  static PoopalzApp.$main() + 40 (<compiler-generated> in Poopalz.debug.dylib + 3765500) [0x2] 1-240
      120  __XCTPerformOnMainRunLoop_block_invoke + 368 (XCTAutomationSupport + 160644) [0x3] 1-120
        120  writev + 8 (libsystem_kernel.dylib + 17916) [0x4] 1-120
         *120  VNOP_WRITE + 136 (kernel.release.vmapple + 2871160) [0x5] 1-120
      120  ??? [0x6] 121-240
"""


def process(name, pid, path, cpu, calls):
    return f"""Process:          {name} [{pid}]
UUID:             U
Path:             {path}
Num samples:      240 (1-240)

  Thread 0xd364    DispatchQueue "com.apple.main-thread"(1)    240 samples (1-240)    priority 47 (base 47)    cpu time {cpu}s    last ran 0.2s ago
  <process frontmost, thread QoS user interactive>
{calls}
  Thread 0xd365    240 samples (1-240)    priority 47 (base 47)    cpu time 2.0s
  240  other + 1 (Poopalz.debug.dylib + 1) [0x8] 1-240

  Binary Images:
           0x104c94000 -        0x104c9ffff  com.poopalz.app 1.1 (1)      <U>   {AT}Poopalz.app/Poopalz
           0x105204000 -        0x1058a7fff  libRPAC.dylib (106)          <U>   /usr/lib/libRPAC.dylib
           0x109114000 -        0x109dcffff  Poopalz.debug.dylib (0)      <U>   {AT}Poopalz.app/Poopalz.debug.dylib
           0x10a114000 -        0x10adcffff  XCTAutomationSupport (1)     <U>   {AT}Poopalz.app/Frameworks/XCTAutomationSupport

"""


def spindump(at, cpu, calls=OWN, pid=17028, target=None, others=""):
    return f"""Date/Time:        2026-12-27 {at}.658 +0000
Command:          Poopalz
PID:              {target or pid}
Duration:         4.99s
Duration Sampled: 2.40s (event ends 2.60s after samples)

{process("launchd_sim", 7, "/sbin/launchd_sim", 2.3, OWN)}{others}{process("Poopalz", pid, AT + "Poopalz.app/Poopalz", cpu, calls)}{process("U-Runner", 9, AT + "U-Runner.app/U-Runner", 2.3, OWN)}"""


class Stalls(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)

    def run_with(self, log, *dumps):
        (self.folder / "test.log").write_text(log)
        for number, dump in enumerate(dumps):
            (self.folder / f"test-look-{number}.txt").write_text(dump)
        return str(self.folder / "test.log")

    def verdict(self, *dumps, log=LOG):
        test = stalls.stalls(log)["Feel/testA"]
        return stalls.froze(test, stalls.during(test, stalls.looks(self.run_with(log, *dumps), None)))

    def test_a_freeze_in_the_apps_own_code_is_the_apps(self):
        dumps = spindump("09:58:39", 2.23), spindump("10:00:06", 2.21)
        self.assertEqual("`SettingsView.body` (SettingsView.swift:40)", self.verdict(*dumps))
        text = stalls.report("iPhone Duo, go 1", self.run_with(LOG, *dumps))
        self.assertIn("`Feel/testA`: Failed to get matching snapshots: Timed out while evaluating UI query.", text)
        self.assertIn("`Requesting snapshot of accessibility hierarchy for app with pid 9`", text)
        self.assertIn("At 09:58:39, Poopalz's main thread was busy: it ran for 2.2 of 2.4 seconds.", text)
        self.assertIn("**This is Poopalz, not a slow Mac.**", text)

    def test_a_main_thread_without_its_queue_is_still_found(self):
        dumps = [spindump(at, 2.23).replace('    DispatchQueue "com.apple.main-thread"(1)', "") for at in ("09:58:39", "10:00:06")]
        self.assertEqual("`SettingsView.body` (SettingsView.swift:40)", self.verdict(*dumps))

    def test_what_a_slow_mac_can_do_to_a_good_app_is_not(self):
        for why, dumps in {
            "one look": [spindump("09:58:39", 2.3)],
            "two looks at one moment": [spindump("09:58:39", 2.3), spindump("09:58:49", 2.3)],
            "only part of a processor, both times": [spindump("09:58:39", 1.2), spindump("10:00:06", 1.2)],
            "busy, then waiting": [spindump("09:58:39", 2.3), spindump("10:00:06", 0.1)],
            "waiting in between": [spindump("09:58:09", 2.3), spindump("09:58:39", 0.1), spindump("10:00:06", 2.3)],
            "another launch of the app": [spindump("09:58:39", 2.3), spindump("10:00:06", 2.3, pid=18000)],
            "XCUITest's own reading": [spindump("09:58:39", 2.3, XCUITEST), spindump("10:00:06", 2.3, XCUITEST)],
            "none of it the app's code": [spindump("09:58:39", 2.3, OWN.split("        20 ")[0]), spindump("10:00:06", 2.3)],
            "a test that didn't fail": [spindump("08:58:39", 2.3), spindump("09:00:06", 2.3)],
            "over before the step that failed": [spindump("09:56:10", 2.3), spindump("09:56:35", 2.3)],
            "a function that only passed by": [spindump("09:58:39", 2.3, OWN.replace("20   ", "1    ")), spindump("10:00:06", 2.3)],
            "the app's own main()": [spindump(at, 2.3, OWN.split("        20 ")[0].replace(
                "static PoopalzApp.$main() + 40 (<compiler-generated>", "static Main.main() + 40 (Main.swift:8")) for at in ("09:58:39", "10:00:06")],
        }.items():
            for old in self.folder.glob("*"):
                old.unlink()
            with self.subTest(why):
                self.assertIsNone(self.verdict(*dumps))

    def test_a_tap_the_app_took_in_between_ends_the_freeze(self):
        dumps = spindump("09:56:22", 2.3), spindump("09:57:10", 2.3)
        tapped = LOG.replace("    t =    44.60s", "    t =    30.00s         Synthesize event\n    t =    44.60s")
        self.assertIsNotNone(self.verdict(*dumps))
        self.assertIsNone(self.verdict(*dumps, log=tapped))

    def test_a_later_tests_looks_are_not_this_ones(self):
        died = LOG.split("Test Case '-[U.Feel testA]' failed")[0] + "    t =     0.00s Start Test at 2026-12-27 09:57:30.000\n"
        self.assertIsNone(self.verdict(spindump("09:58:39", 2.3), spindump("10:00:06", 2.3), log=died))

    def test_a_bundle_without_a_spindump_is_exported_once(self):
        bundle, calls = self.folder / "feel.xcresult", []
        bundle.mkdir()
        real = stalls.subprocess.run
        self.addCleanup(setattr, stalls.subprocess, "run", real)

        def export(args, **_):
            calls.append(args)
            (Path(args[-1]) / "manifest.json").write_text("[]")
        stalls.subprocess.run = export
        for _ in range(2):
            stalls.report("iPhone 17, go 1", self.run_with(LOG), str(bundle))
        self.assertEqual(1, len(calls))

    def test_a_waiting_thread_says_who_was_using_it(self):
        text = stalls.report("iPhone Duo, go 1", self.run_with(LOG, spindump("09:58:39", 0.06, XCUITEST)))
        self.assertIn("mostly waiting: it ran for 0.1 of 2.4 seconds. XCUITest was using it to read the screen for 50% of that time.", text)
        self.assertIn("Next to none of it was in Poopalz's own code.", text)
        self.assertIn("counts as the Mac's", text)

    def test_the_app_is_found_when_the_spindump_was_aimed_at_something_else(self):
        self.assertEqual("Poopalz", stalls.look(spindump("09:58:39", 2.3, target="0"))["app"])
        two = spindump("09:58:39", 2.3, target="0", others=process("Pals", 5, AT + "Pals.app/Pals", 2.3, OWN))
        self.assertIsNone(stalls.look(two))
        self.assertIsNone(stalls.look("spindump: no such process\n"))

    def test_without_a_look_it_says_so(self):
        self.assertIn("Nobody looked", stalls.report("iPhone 17, go 2", self.run_with(LOG, "")))

    def test_a_lost_tap_is_no_stall_while_the_app_answers(self):
        # Poopalz run 52313937926: Settings never opened, and the app answered about once a second (ourostack/poopalz#358).
        def missed(test="testA", said="XCTAssertTrue failed - Settings didn't open", quiet=3):
            steps = "".join(f"    t = {at:8.2f}s Checking existence of `Settings`\n" for at in [*range(0, 60, 3), *range(60 + quiet, 200, 3)])
            return (f"Test Case '-[U.Feel {test}]' started.\n    t =     0.00s Start Test at 2026-12-27 09:56:00.751\n    t =     0.00s Synthesize event\n"
                    f"{steps}F.swift:30: error: -[U.Feel {test}] : {said}\nTest Case '-[U.Feel {test}]' failed (201.000 seconds).\n")

        def told(log, *dumps, cause="The simulator lost a tap in Feel/testA Feel/testC"):
            with mock.patch.dict(os.environ, OURO_STALL_CAUSE=cause):
                return stalls.report("iPhone 17, go 1", self.run_with(log, *dumps))

        self.assertEqual("", told(missed()))
        both = told(missed() + missed("testB"))
        self.assertNotIn("Feel/testA", both)
        self.assertIn("Feel/testB", both)
        # One test can lose a tap and then find a real freeze.
        for why, text in {
            "another test's name": told(missed(), cause="The simulator lost a tap in Feel/testAB"),
            "another cause": told(missed(), cause="Timed out while evaluating UI query"),
            "the app hung": told(missed(said=stalls.HUNG)),
            "a read timed out": told(missed(said="Timed out while evaluating UI query.")),
            "the test says it froze": told(missed(said='XCTAssertLessThan failed: ("16.3") is not less than ("15.0") - Settings froze as it opened')),
            "a long silence": told(missed(quiet=16)),
            "one busy look": told(missed(), spindump("09:58:39", 2.3)),
            "a test that never ended": told(missed().rsplit("Test Case", 1)[0]),
        }.items():
            with self.subTest(why):
                self.assertIn("Feel/testA", text)

    def test_hung_names_only_what_the_app_did(self):
        dumps = spindump("09:58:39", 2.3), spindump("10:00:06", 2.3)
        self.assertEqual("", stalls.report("iPhone 17, go 1", self.run_with(LOG, dumps[0]), hung=True))
        self.assertIn("XCUITest says the app hung", stalls.report("iPhone 17, go 1", self.run_with(HELD, dumps[0]), hung=True))
        self.assertIn("**This is Poopalz", stalls.report("iPhone 17, go 1", self.run_with(LOG, *dumps), hung=True))
        for old in self.folder.glob("test-look-*"):
            old.unlink()
        said = "<unknown>:0: error: -[U.Feel testA] : failed - FAIL targets: could not check\n  - reading the screen failed: " + stalls.HUNG + "\n"
        self.assertIn("XCUITest says the app hung", stalls.report("iPhone 17, go 1", self.run_with(LOG.replace("Test Case '-[U.Feel testA]' f", said + "Test Case '-[U.Feel testA]' f")), hung=True))

    def test_the_macs_load_is_told_for_the_test_that_failed(self):
        log = self.run_with(LOG)
        (self.folder / "test-load.txt").write_text(
            "2026-12-27 09:50:00 900.00 3\n2026-12-27 09:57:00 12.10 3\n2026-12-27 09:58:00 106.06 3\n2026-12-27 09:59:00 199.79 3\n2026-12-27 10:00:00\n")
        self.assertIn("load was 106 through most of this test and 200 at its highest, on 3 processors", stalls.report("iPhone 17, go 1", log))

    def test_a_run_that_was_stopped(self):
        text = stalls.report("iPhone 17, go 1", self.run_with("ci-quiet-watch: xcodebuild wrote nothing for 600 s; stopped it\n"))
        self.assertIn("`the whole run`: xcodebuild wrote nothing for 600 s", text)


unittest.main()
