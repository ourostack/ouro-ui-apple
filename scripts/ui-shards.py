#!/usr/bin/env python3
"""CI only: which UI tests each shard runs, so several simulators share one build. One plan per suite.

    python3 -I scripts/ui-shards.py check                                # every suite's plan matches its test sources
    python3 -I scripts/ui-shards.py <suite> args <shard>                 # that shard's xcodebuild test selection
    python3 -I scripts/ui-shards.py <suite> pages <shard>                # its audit pages (the suite's page filter), or nothing
    python3 -I scripts/ui-shards.py <suite> env <file.xctestrun> K=V...  # set environment for the suite's UI test target
    python3 -I scripts/ui-shards.py <suite> ran <shard> <bundle.xcresult>    # it ran its plan, and audited its pages
    python3 -I scripts/ui-shards.py <suite> plan                         # each shard's measured seconds, to rebalance by

Suites: `gallery` (Examples/OuroHXGallery) and `feel` (Examples/OuroFeelFixture).

The gallery's shards are written out below, because where some of its tests run matters. Feel's tests run in any order, so
`spread` deals them out: longest first, each to the lightest shard. Only its slow tests need a measured time.

The last shard of each suite is the catch-all: it runs the whole UI test target except the other shards' tests and the
suite's skipped classes, so a test no shard names still runs there, and it audits every page no other shard names, so a
new component's page needs no edit here. `check` fails the `paths` job when a test is named twice, a named test no
longer exists, an audit page is in two shards or none of the pages, or the gallery's pages and the UI tests' page
claims differ (each component registers both from its own files: `Sources/Pages/` and `UITests/Pages/`). `ran` reads a shard's result
bundle and fails when the shard ran other tests than its plan or audited other pages, so a shard can never pass by
running nothing.

The gallery's accessibility audit (1607 s on an iPhone simulator in main's run 49307608163) is split by page through its
OURO_AUDIT_PAGES filter: each shard with pages runs it with only its own pages, and together they cover every page.

Seconds come from result bundles of a real CI run, named beside each suite's plan; a test's time varies by up to
half again between runs on hosted runners, so rebalance only when a shard runs much longer than the others across
runs. A new gallery test lands in the catch-all shard until it is moved.
"""
import json
import plistlib
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# A page's claims, or a gallery page, names its page: `override class var page: String { "toasts" }`.
PAGE = r'override class var page: String \{ "(\w+)" \}'
# Seconds `plan` counts for an audit page no run has measured: banners', a page of about the same size.
UNMEASURED_PAGE = 35.0
# Seconds `spread` counts for a test with no measured time: the mean of Feel's 51 others in run 52055938648.
UNMEASURED_TEST = 20.0

# Seconds each test (and each audit page, both sheet detents counted under "sheet") took. A catch-all shard's "tests"
# are the ones it is known to run, for the plan's totals and for `ran`.
SUITES = {
    "gallery": {
        "tests_dir": "Examples/OuroHXGallery/UITests",
        "target": "OuroHXGalleryUITests",
        # MotionTests: the main-only hitch probe. FoldPostureTests: needs an iPhone Duo and Device Hub, which Xcode 26 lacks.
        # FeelMenuTests: needs an iPhone Duo folded shut.
        "skipped_classes": {"MotionTests", "FoldPostureTests", "FeelMenuTests"},
        # The audit's pages are its page claims, one file each (`override class var page: String { "toasts" }`), filtered
        # by OURO_AUDIT_PAGES; the gallery's own pages in `app_dir` must be the same set.
        "audit": {"test": "ComponentClaimTests/testEveryComponentPagePassesTheAccessibilityAudit",
                  "pages_in": PAGE, "app_dir": "Examples/OuroHXGallery/Sources"},
        # Seconds from #61's run 42432765989. The keyboard-sheet test (272 s) is the floor, so shard 1 holds it and
        # the idea board's scenes, and runs no audit pages.
        "shards": {
            1: {"tests": {"ComponentClaimTests/testASheetWithTheKeyboardUpKeepsItsFieldAndActionInSight": 272.5,
                          "ComponentClaimTests/testAnEmptyStatesSymbolSitsAboveItsTitle": 24.8,
                          # CI's iPhone: 56 to 65 s for Escape (run 49357723793), and 28 to 38 s and 34 to 46 s on
                          # main's runs from #325 to #336. They press hardware keys, so they sit here, where XCTest
                          # runs them by name after the software keyboard's tests, and in no shard with audit pages.
                          "ComponentClaimTests/testEscapeClosesTheSheetTheDialogsAndTheSelect": 58.9,
                          "ComponentClaimTests/testTabAndShiftTabWalkTheFieldsInReadingOrder": 29.5,
                          "ComponentClaimTests/testTheSheetAndTheDialogsReadTheirSpecsFocusOrder": 37.5,
                          # Core's list journey, which presses Tab, Enter and Shift+Tab. Not measured on CI yet: 29 s
                          # on an iPhone 17 Pro simulator (iOS 26.5, Xcode 27.2). A 13-inch iPad simulator took 484 s
                          # on a Mac under a load average near 60, 458 s of it waiting for SpringBoard before the first key.
                          "ComponentClaimTests/testTheListJourneyIsReadAfterEveryStep": 29.2,
                          # 14 and 26 launches, from run 52397615147, which had 24 of the 26 (406.2 s).
                          "KeptPlaceTests/testASheetReportsThatItClosedOnceWhenTheLayoutIsSwapped": 189.7,
                          "KeptPlaceTests/testASheetIsShownOnceAndClosesWheneverTheLayoutIsSwapped": 440.0,
                          # Skips before iOS 27 (190 to 203 s with VoiceOver on an iOS 27.2 simulator).
                          "ComponentClaimTests/testFocusReturnsToWhatOpenedIt": 1.0,
                          # The idea board from every side, from run 52207081723.
                          "IdeasSceneTests/testNothingOpensByItself": 47.0,
                          "IdeasSceneTests/testEverySideReadsAsItShould": 149.0,
                          "IdeasSceneTests/testANewThingGetsOneLineUnderItAndNothingOverIt": 9.0,
                          "IdeasSceneTests/testAnIdeaIsSentAndStaysAtTheTop": 15.0,
                          "IdeasSceneTests/testWithNoSignalNothingWrittenIsLost": 11.0,
                          "IdeasSceneTests/testWantingShowsTheCountOnTheSameRowAndUndoes": 13.0,
                          "IdeasSceneTests/testALostSignalPutsAWantBack": 11.0,
                          "IdeasSceneTests/testAReportedIdeaGoesAtOnceAndOursHasNoReport": 12.0,
                          "IdeasSceneTests/testTheQuestionIsAnsweredInOnePress": 10.0,
                          "IdeasSceneTests/testChangingYourWordsHandsThemBack": 12.0,
                          # Not measured on CI yet.
                          "IdeasSceneTests/testTheBoardOpensWhereTheAnswerIsAndAtTheTopWithNoNews": 15.0,
                          "IdeasSceneTests/testAFinishedIdeaDoesNotColourInUnderReduceMotion": 30.0,
                          "IdeasSceneTests/testAnAnswerBehindAQuestionIsReadAfterIt": 15.0,
                          "IdeasSceneTests/testAnAnswerThatComesLateIsNewsUntilItIsRead": 20.0,
                          "IdeasSceneTests/testDrawingsThatComeLateLeaveTheAnswerOnScreen": 60.0,
                          "IdeasSceneTests/testDrawingsThatComeLateNeverPullThePageBack": 25.0,
                          "IdeasSceneTests/testYourIdeaIsFramedOnlyWhenYouAreTakenToIt": 15.0,
                          "IdeasSceneTests/testShowMeLandsInATabThatIsNotInFront": 60.0,
                          "IdeasSceneTests/testANewThingWaitsInATabThatIsNotInFront": 45.0,
                          "IdeasSceneTests/testAVeryLongIdeaIsCutToFit": 35.0,
                          "IdeasSceneTests/testAVeryLongIdeaIsCutOnAPageThatScrolls": 12.0,
                          "IdeasSceneTests/testTakingEverythingBackAsksOnceMoreAndEmptiesIt": 12.0,
                          "IdeasSceneTests/testEveryPagePassesTheAccessibilityAudit": 124.0},
                "pages": {}},
            # Shards 2 to 4 rebalanced on main's run 49307608163 (iPhone): shard 2 ran its tests in 440 s, shard 3 in
            # 1118 s and the catch-all in 1712 s, 1045 s of them auditing 19 pages. That run's catch-all lost its first
            # launch to a simulator timeout, and its retry ran past the job's 60 minutes. Moved here, with that run's
            # seconds: testVoiceOverLabels and six audit pages to shard 2, two pages to shard 3.
            2: {"tests": {"ComponentClaimTests/testASheetKeepsTheFocusedFieldInSightRatherThanItsEnd": 149.2,
                          "ComponentClaimTests/testAnEmptyStatesActionSpansTheWidthAtAccessibilitySizes": 150.3,
                          "ComponentClaimTests/testVoiceOverLabels": 223.5,
                          # A dialog taller than its room (#894), here and in shard 3: the catch-all has no time left for it.
                          # Seconds from run 53286111919, less the cases dropped since; those marked ~ are guesses.
                          "TallDialogTests/testAllOfATallDialogCanBeReachedOnAPhoneOnItsSide": 300.0,
                          "TallDialogTests/testAllOfATallDialogCanBeReachedWithTheKeyboardUp": 260.0,  # ~
                          "TallDialogTests/testEveryButtonOfATallDialogWorks": 250.0,  # ~
                          "TallDialogTests/testAToastThatComesWhileADialogIsOpen": 130.0,  # ~
                          "TallDialogTests/testADialogWithFieldsLeavesItsSheetWhereItWas": 111.0,
                          "TallDialogTests/testASheetsFieldStaysInSightAfterAQuestionAndAToast": 50.0},  # ~
                "pages": {"sheet": 140.3, "loading": 69.1, "chat": 65.9, "avatars": 65.7, "immersive": 60.8,
                          "choices": 59.0, "items": 56.5}},
            3: {"tests": {"ComponentClaimTests/testEveryControlIs44Points": 253.5,
                          "ComponentClaimTests/testEveryPageReadsTheSameTreeInEveryTheme": 442.5,
                          "TallDialogTests/testAToastCoversNoneOfADialog": 390.0,
                          "TallDialogTests/testAllOfADialogInsideAShortOuroSheetCanBeReached": 290.0,
                          "TallDialogTests/testAllOfADialogOverAShortSheetCanBeReached": 180.0,
                          "TallDialogTests/testADialogThatFitsLooksAsItsPanelDoes": 53.0,
                          "TallDialogTests/testAToastBehindACoverTakesNoRoom": 30.0,  # ~
                          "TallDialogTests/testADialogThatFitsIsOnlyAsTallAsItsParts": 16.0,
                          "TallDialogTests/testAnEditorInADialogThatFitsScrolls": 11.0,
                          "TallDialogTests/testAConfirmationInsideADialogAnswers": 10.0},
                # toasts, buttons and cards took 422 s together in that run; the figure for each is older.
                "pages": {"toasts": 94.6, "buttons": 78.8, "cards": 35.0, "forms": 54.8, "navigation": 53.7}},
            4: {"tests": {"ComponentClaimTests/testCloseControlsClose": 38.3,
                          "ComponentClaimTests/testAToastShowsAboveASheet": 17.3,
                          "ComponentClaimTests/testATallSheetOpensAtItsTopAtTheLargestSize": 16.1,
                          "ComponentClaimTests/testAToastWithAnActionWaits": 21.2,
                          "FeelTests/testAToastStackArrivesWithoutJumpsGhostsOrALongSettle": 8.4,
                          "ComponentClaimTests/testTheAuditWaitsOutASystemBanner": 20.7},
                # The catch-all: it also audits every page no other shard names (UNMEASURED_PAGE seconds each in `plan`).
                "pages": {"empty": 50.9, "banners": 68.9}},
        },
    },
    "feel": {
        "tests_dir": "Examples/OuroFeelFixture/UITests",
        "target": "OuroFeelFixtureUITests",
        "skipped_classes": {"FeelIPadTests"},
        "audit": None,
        # The slower of two runs, 52056107560 and 52055938648 (one simulator, serial), for each test over 45 s.
        # testTheClockIsReadInAnAppThatNeverComesToRest is from run 52058198034.
        "spread": 3,
        "seconds": {f"FeelCatchesTests/{test}": seconds for test, seconds in {
            "testAnAppThatClosesAroundATapIsToldAsThat": 255.1,  # these three from run 52794985325
            "testATappedNotificationOpensWhatItIsAbout": 281.3, "testAMessageThatCannotBeReadIsNotCalledMissing": 89.3,
            "testTheWayBackBugBuild": 322.4, "testTheClockIsReadInAnAppThatNeverComesToRest": 287.6, "testTapLanding": 244.7, "testTheWayBackFixedBuild": 193.7,
            "testNearMissesOfWhatIsNotABrokenWayBack": 169.3, "testTheClockStaysReadable": 158.1,
            "testAPushUnderATabBar": 144.0, "testAnEntryThatLandsLate": 134.2, "testWhatIsNotABrokenWayBack": 120.7,
            "testSavingEveryPageSavesASearchTabThatBecomesItsField": 101.2,  # one run, 52147974129
            "testNothingOpensUnasked": 100.3, "testAChatReadsWellWithTheKeyboardUp": 87.1,
            "testACheckWaitsForContentAndSaysWhenItNeverComes": 85.1, "testYourPlaceSurvivesATurn": 82.0,
            "testOneLookCatchesEveryStillScreenBug": 74.6, "testATurnLaysOutLikeAFreshLaunch": 68.4,
            "testStillWhileIdleKnowsALostControlFromAGoneOne": 53.6, "testPlaceStability": 51.1,
            "testViewportHoldsStill": 47.4}.items()},
    },
}

ATTRS = r"(?:@[\w.]+(?:\([^)]*\))?\s+)*"
# A test class, or an extension of one in another file (a component's own tests beside its page claims).
CLASS = re.compile(rf"^\s*{ATTRS}(?:(?:final|public|open|internal|private|fileprivate)\s+)*(?:class|extension)\s+(\w+)\b")
FUNC = re.compile(rf"^\s*{ATTRS}(?:(?:override|public|open|internal|final|nonisolated)\s+)*func\s+(test\w+)\s*\(")


def declared_pages(root, pattern):
    """The pages the Swift files under `root` name with `pattern`, in file order, or None when none does."""
    found = [page for path in sorted(root.rglob("*.swift")) for page in re.findall(pattern, path.read_text())]
    return found or None


def source_tests(root, skipped, pages_in=None):
    """Every `Class/testName` under `root` (any depth, attributes allowed), and the audit's pages when it has one."""
    tests = set()
    for path in sorted(root.rglob("*.swift")):
        text = path.read_text()
        cls = None
        for line in text.splitlines():
            m = CLASS.match(line)
            if m:
                cls = m.group(1)
            m = FUNC.match(line)
            if m and cls and cls not in skipped:
                tests.add(f"{cls}/{m.group(1)}")
    return tests, declared_pages(root, pages_in) if pages_in else None


def spread(count, seconds, tests):
    """`count` shards holding every test once: longest first, each to the shard with the fewest seconds so far."""
    shards = {n: {"tests": {}, "pages": {}} for n in range(1, count + 1)}
    for test in sorted(tests, key=lambda t: (-seconds.get(t, UNMEASURED_TEST), t)):
        lightest = min(shards.values(), key=lambda s: sum(s["tests"].values()))
        lightest["tests"][test] = seconds.get(test, UNMEASURED_TEST)
    return shards


for _suite in SUITES.values():
    if "spread" in _suite:
        _tests, _ = source_tests(ROOT / _suite["tests_dir"], _suite["skipped_classes"])
        _suite["shards"] = spread(_suite["spread"], _suite["seconds"], _tests)


def problems(suite, tests, pages):
    shards, audit = suite["shards"], suite["audit"]
    out = []
    assigned = [t for s in shards.values() for t in s["tests"]]
    paged = [p for s in shards.values() for p in s["pages"]]
    for name in sorted(set(assigned)):
        if assigned.count(name) > 1:
            out.append(f"{name} is in more than one shard")
    for name in sorted((set(assigned) | set(suite.get("seconds", {}))) - tests):
        out.append(f"{name} is in the plan but not in the tests: remove or rename it in scripts/ui-shards.py")
    if audit is None:
        if paged:
            out.append("this suite has no audit to split, but a shard lists pages")
        return out
    if audit["test"] in assigned:
        out.append(f"{audit['test']} is split by page: list its pages, not the test")
    if pages is None:
        out.append(f"the audit's pages (`{audit['pages_in']}`) were not found")
        return out
    for page in sorted(set(paged)):
        if paged.count(page) > 1:
            out.append(f"audit page {page} is in more than one shard")
    for page in sorted(set(pages)):
        if pages.count(page) > 1:
            out.append(f"audit page {page} has more than one page claims class")
    for page in sorted(set(paged) - set(pages)):
        out.append(f"audit page {page} is in a shard but not in the audit's pages")
    return out


def app_problems(pages, app_pages):
    """The gallery's pages against the UI tests' page claims: every page has both, once."""
    out = []
    pages, app_pages = pages or [], app_pages or []
    for page in sorted(set(app_pages)):
        if app_pages.count(page) > 1:
            out.append(f"gallery page {page} is registered more than once")
    for page in sorted(set(app_pages) - set(pages)):
        out.append(f"gallery page {page} has no page claims: add UITests/Pages/<Name>.swift with its VoiceOver checks")
    for page in sorted(set(pages) - set(app_pages)):
        out.append(f"page claims for {page} have no gallery page: add Sources/Pages/<Name>.swift")
    return out


def shard_pages(suite, shard, pages):
    """The audit pages `shard` runs: its own, and for the catch-all also every page no other shard names."""
    own = list(suite["shards"][shard]["pages"])
    if shard != max(suite["shards"]) or suite["audit"] is None:
        return own
    named = {p for n, s in suite["shards"].items() if n != shard for p in s["pages"]}
    return own + [p for p in (pages or []) if p not in named and p not in own]


def others(suite, shard):
    return sorted(t for n, s in suite["shards"].items() if n != shard for t in s["tests"])


def args(suite, shard):
    target, spec = suite["target"], suite["shards"][shard]
    if shard == max(suite["shards"]):
        # The catch-all: the whole target, less the other shards' tests and the skipped classes.
        return ([f"-only-testing:{target}"] + [f"-skip-testing:{target}/{t}" for t in others(suite, shard)]
                + [f"-skip-testing:{target}/{c}" for c in sorted(suite["skipped_classes"])])
    lines = [f"-only-testing:{target}/{t}" for t in spec["tests"]]
    if spec["pages"]:
        lines.append(f"-only-testing:{target}/{suite['audit']['test']}")
    return lines


def set_env(suite, xctestrun, pairs):
    """Write KEY=VALUE pairs into the suite's UI test target's environment in an .xctestrun (format 1 or 2)."""
    target_name = suite["target"]
    env = dict(p.split("=", 1) for p in pairs)
    with open(xctestrun, "rb") as f:
        plist = plistlib.load(f)
    targets = []
    for config in plist.get("TestConfigurations", []):
        targets += config.get("TestTargets", [])
    targets += [v for k, v in plist.items() if isinstance(v, dict) and k != "__xctestrun_metadata__" and "TestBundlePath" in v]
    ui = [t for t in targets if t.get("BlueprintName", "") == target_name
          or str(t.get("TestBundlePath", "")).endswith(f"{target_name}.xctest")]
    if not ui:
        raise SystemExit(f"::error::{xctestrun} has no {target_name} target")
    for target in ui:
        # The UI test runner reads EnvironmentVariables; TestingEnvironmentVariables reaches the bundle in a hosted run.
        # `ran` checks after the run that a page filter took effect.
        for key in ("EnvironmentVariables", "TestingEnvironmentVariables"):
            target.setdefault(key, {}).update(env)
    with open(xctestrun, "wb") as f:
        plistlib.dump(plist, f)
    print(f"{' '.join(pairs)} in {len(ui)} {target_name} target(s) of {xctestrun}")


AUDIT_RUN = re.compile(r"^(\w+)( large)? (default|UICT\w+) (light|dark)$")


def pages_in(titles):
    """The pages an audit's activity titles name ("toasts default light", "sheet large UICT... dark")."""
    return [m.group(1) for m in map(AUDIT_RUN.match, titles) if m]


def tests_in(nodes):
    """`Class/testName` of every test case in xcresulttool's `tests` tree."""
    out = []

    def walk(node, cls):
        kind = node.get("nodeType")
        if kind == "Test Case":
            out.append(f"{cls}/{node['name'].removesuffix('()')}")
            return
        for child in node.get("children", []):
            walk(child, node["name"] if kind == "Test Suite" else cls)

    for node in nodes:
        walk(node, None)
    return out


def ran_problems(suite, shard, ran, pages_ran, pages=None):
    spec = suite["shards"][shard]
    audited = shard_pages(suite, shard, pages)
    want = set(spec["tests"]) | ({suite["audit"]["test"]} if audited else set())
    out = []
    if not ran:
        out.append(f"shard {shard} ran no tests")
    if shard == max(suite["shards"]):
        if missing := sorted(want - set(ran)):
            out.append(f"shard {shard} did not run {missing}")
        if extra := sorted(set(ran) & set(others(suite, shard))):
            out.append(f"shard {shard} ran other shards' tests {extra}")
        if skipped := sorted(t for t in ran if t.split("/")[0] in suite["skipped_classes"]):
            out.append(f"shard {shard} ran skipped tests {skipped}")
    elif set(ran) != want:
        out.append(f"shard {shard} should run {sorted(want)}; it ran {sorted(set(ran))}")
    if audited and (set(pages_ran) != set(audited) or len(pages_ran) < 4 * len(audited)):
        out.append(f"shard {shard} should audit {sorted(audited)} at both sizes in light and dark; "
                   f"it audited {sorted(set(pages_ran))} in {len(pages_ran)} runs")
    return out


def xcresult(bundle, *what):
    out = subprocess.run(["xcrun", "xcresulttool", "get", "test-results", *what, "--path", bundle, "--compact"],
                         capture_output=True, text=True, timeout=120)
    if out.returncode != 0:
        raise SystemExit(f"::error title=UI shards::xcresulttool {' '.join(what)} on {bundle}: {out.stderr.strip()[:300]}")
    return json.loads(out.stdout)


def check_ran(suite, shard, bundle):
    ran = tests_in(xcresult(bundle, "tests").get("testNodes", []))
    pages = suite_pages(suite)
    pages_ran = []
    if shard_pages(suite, shard, pages):
        acts = xcresult(bundle, "activities", "--test-id", f"{suite['audit']['test']}()")
        pages_ran = pages_in([a.get("title", "") for run in acts.get("testRuns", []) for a in run.get("activities", [])])
    found = ran_problems(suite, shard, ran, pages_ran, pages)
    for line in found:
        print(f"::error title=UI shards::{line}")
    if not found:
        print(f"Shard {shard} ran {len(ran)} tests" + (f" and audited {sorted(set(pages_ran))} in {len(pages_ran)} runs" if pages_ran else ""))
    return 1 if found else 0


def selftest():
    import tempfile
    audit = {"test": "A/testAudit", "pages_in": PAGE}
    tests = {"A/test1", "A/test2", "A/testAudit"}
    good = {"target": "T", "skipped_classes": {"M"}, "audit": audit,
            "shards": {1: {"tests": {"A/test1": 1}, "pages": {"p": 1}}, 2: {"tests": {"A/test2": 1}, "pages": {"q": 1}}}}
    assert problems(good, tests, ["p", "q"]) == [], problems(good, tests, ["p", "q"])
    # A page no shard names is the catch-all's.
    loose = dict(good, shards={1: {"tests": {"A/test1": 1}, "pages": {"p": 1}}, 2: {"tests": {}, "pages": {}}})
    assert problems(loose, tests, ["p", "q"]) == [], problems(loose, tests, ["p", "q"])
    assert shard_pages(loose, 2, ["p", "q"]) == ["q"] and shard_pages(loose, 1, ["p", "q"]) == ["p"]
    assert ran_problems(loose, 2, ["A/test2", "A/testAudit"], ["q"] * 4, ["p", "q"]) == []
    assert ran_problems(loose, 2, ["A/test2"], [], ["p", "q"]), "the catch-all must audit the loose page"
    assert any("more than one page claims" in p for p in problems(good, tests, ["p", "q", "q"]))
    # The gallery's pages and the page claims are the same set.
    assert app_problems(["p", "q"], ["q", "p"]) == []
    assert any("gallery page r has no page claims" in p for p in app_problems(["p"], ["p", "r"]))
    assert any("page claims for q have no gallery page" in p for p in app_problems(["p", "q"], ["p"]))
    found = problems(dict(good, shards={1: {"tests": {"A/test1": 1, "A/gone": 1}, "pages": {"p": 1, "q": 1}},
                                        2: {"tests": {"A/test1": 1}, "pages": {"p": 1}}}), tests, ["p", "q"])
    assert any("A/test1 is in more than one" in p for p in found) and any("page p is in more than one" in p for p in found)
    assert any("A/gone is in the plan but not in the tests" in p for p in found), found
    assert any("split by page" in p for p in problems(dict(good, shards={1: {"tests": {"A/testAudit": 1}, "pages": {}}}), tests, ["p", "q"]))
    plain = {"target": "F", "skipped_classes": set(), "audit": None,
             "shards": {1: {"tests": {"A/test1": 1}, "pages": {}}, 2: {"tests": {"A/test2": 1}, "pages": {}}}}
    assert problems(plain, {"A/test1", "A/test2"}, None) == []
    # A suite that is spread: new tests don't pile up in the catch-all, each test runs once, and a renamed one is named.
    many = {f"A/new{i}" for i in range(9)} | {"A/slow"}
    dealt = spread(3, {"A/slow": 4 * UNMEASURED_TEST}, many)
    assert sorted(len(s["tests"]) for s in dealt.values()) == [2, 4, 4], dealt
    assert sorted(t for s in dealt.values() for t in s["tests"]) == sorted(many)
    assert any("A/gone is in the plan" in p for p in problems(dict(plain, seconds={"A/gone": 9}), {"A/test1", "A/test2"}, None))
    # The catch-all selects the whole target less the others and the skipped classes; the rest name theirs.
    assert args(good, 1) == ["-only-testing:T/A/test1", "-only-testing:T/A/testAudit"], args(good, 1)
    assert args(good, 2) == ["-only-testing:T", "-skip-testing:T/A/test1", "-skip-testing:T/M"], args(good, 2)
    assert args(plain, 1) == ["-only-testing:F/A/test1"] and args(plain, 2) == ["-only-testing:F", "-skip-testing:F/A/test1"]
    # `ran`: exact for a named shard, a superset for the catch-all, and never a pass on nothing.
    assert ran_problems(good, 1, ["A/test1", "A/testAudit"], ["p"] * 4) == []
    assert ran_problems(good, 1, ["A/test1"], [])
    assert ran_problems(good, 1, [], [])
    assert ran_problems(good, 2, ["A/test2", "A/testAudit", "B/new"], ["q"] * 4) == []
    assert ran_problems(good, 2, ["A/test2", "A/testAudit", "A/test1"], ["q"] * 4)
    assert ran_problems(good, 2, ["A/test2", "A/testAudit", "M/testX"], ["q"] * 4)
    assert ran_problems(good, 2, ["A/test2", "A/testAudit"], ["p", "q", "q", "q", "q"])
    assert ran_problems(plain, 1, ["A/test1"], []) == [] and ran_problems(plain, 2, [], [])
    titles = ["Set Up", "sheet default light", "sheet large UICTContentSizeCategoryAccessibilityXXXL dark",
              "toasts default light expanded", "Find the \"Save\" Button", "buttons UICTContentSizeCategoryAccessibilityXXXL light"]
    assert pages_in(titles) == ["sheet", "sheet", "buttons"], pages_in(titles)
    nodes = [{"nodeType": "Test Plan", "name": "P", "children": [{"nodeType": "Unit test bundle", "name": "T", "children": [
        {"nodeType": "Test Suite", "name": "A", "children": [{"nodeType": "Test Case", "name": "test1()"}]}]}]}]
    assert tests_in(nodes) == ["A/test1"], tests_in(nodes)
    # The source scan sees attributed classes and tests, in subfolders too.
    with tempfile.TemporaryDirectory() as d:
        sub = Path(d) / "sub"
        sub.mkdir()
        (sub / "X.swift").write_text('@MainActor\nfinal class X: XCTestCase {\n  @MainActor func testOne() {}\n'
                                     '  override func testTwo() async throws {}\n  func helper() {}\n}\n'
                                     '@MainActor final class Y: Base {\n  func testThree() {}\n}\n'
                                     'final class M: XCTestCase {\n  func testSkipped() {}\n}\n'
                                     'extension X {\n  func testFour() {}\n}\n')
        (sub / "A.swift").write_text('final class APageClaims: GalleryPageClaims {\n    override class var page: String { "a" }\n}\n')
        (Path(d) / "B.swift").write_text('final class BPageClaims: GalleryPageClaims {\n    override class var page: String { "b" }\n}\n')
        found_tests, found_pages = source_tests(Path(d), {"M"}, audit["pages_in"])
        assert found_tests == {"X/testOne", "X/testTwo", "X/testFour", "Y/testThree"}, found_tests
        assert sorted(found_pages) == ["a", "b"], found_pages


def suite_pages(suite):
    """The audit's pages, from the page claims in the suite's tests, or None for a suite with no audit."""
    audit = suite["audit"]
    return declared_pages(ROOT / suite["tests_dir"], audit["pages_in"]) if audit else None


def check_all():
    selftest()
    failed = False
    for name, suite in SUITES.items():
        audit = suite["audit"]
        tests, pages = source_tests(ROOT / suite["tests_dir"], suite["skipped_classes"], audit and audit["pages_in"])
        found = problems(suite, tests, pages)
        if audit and audit.get("app_dir"):
            found += app_problems(pages, declared_pages(ROOT / audit["app_dir"], audit["pages_in"]))
        for line in found:
            print(f"::error title=UI shards ({name})::{line}")
        failed |= bool(found)
        if not found:
            named = {t for s in suite["shards"].values() for t in s["tests"]}
            catch_all = max(suite["shards"])
            print(f"{name}: {len(tests)} tests" + (f" and {len(pages)} audit pages" if audit else "") + f" in {len(suite['shards'])} shards")
            for test in sorted(tests - named - ({audit["test"]} if audit else set())):
                print(f"::notice title=UI shards ({name})::{test} runs in the catch-all shard {catch_all}; give it a "
                      "measured time and a shard in scripts/ui-shards.py")
    return 1 if failed else 0


def main(argv):
    if argv == ["check"]:
        return check_all()
    if len(argv) >= 2 and argv[0] in SUITES:
        suite, cmd, rest = SUITES[argv[0]], argv[1], argv[2:]
        shard = int(rest[0]) if rest and rest[0].isdigit() and int(rest[0]) in suite["shards"] else None
        if cmd == "args" and shard and len(rest) == 1:
            print("\n".join(args(suite, shard)))
            return 0
        if cmd == "pages" and shard and len(rest) == 1:
            print(",".join(shard_pages(suite, shard, suite_pages(suite))))
            return 0
        if cmd == "env" and len(rest) >= 2 and all("=" in p for p in rest[1:]):
            set_env(suite, rest[0], rest[1:])
            return 0
        if cmd == "ran" and shard and len(rest) == 2:
            return check_ran(suite, shard, rest[1])
        if cmd == "plan" and not rest:
            pages = suite_pages(suite)
            for n, spec in suite["shards"].items():
                audited = sum(spec["pages"].get(p, UNMEASURED_PAGE) for p in shard_pages(suite, n, pages))
                print(f"shard {n}: {sum(spec['tests'].values()) + audited:.0f} s")
            return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
