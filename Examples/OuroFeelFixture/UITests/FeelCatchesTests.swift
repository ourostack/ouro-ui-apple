@testable import OuroFeel
import OuroFeelCore
import UIKit
import XCTest

@MainActor
final class FeelIPadTests: XCTestCase {
    /// iPadOS can open the fixture in a floating window of its own accord (#891). The bug isn't there to catch in a window
    /// clear of the status bar, so such a launch is judged by where Close really is, and the log says so. At least one launch
    /// has to fill the screen, and the last one is made to float.
    func testButtonUnderStatusBarOnBothSides() {
        defer { XCUIDevice.shared.orientation = .portrait }
        var caughtFullScreen = false
        for side in [UIDeviceOrientation.landscapeLeft, .landscapeRight] {
            XCUIDevice.shared.orientation = side
            for bug in [true, false] {
                guard let app = launch(bug: bug, "\(side.rawValue)") else { continue }
                defer { app.terminate() }
                XCTAssertGreaterThan(app.frame.width, app.frame.height, "\(side): the native iPad window is landscape")
                XCTAssertGreaterThan(app.frame.height, 600, "\(side): the window is iPhone-sized, not native iPad")
                let name = "status-button-\(side.rawValue)-\(bug ? "bug" : "fixed")"
                if let shown = OuroFeel(app).floatingFrame() {
                    print("\(name): iPadOS opened the fixture in a floating window at \(shown), so Close is judged by where it is on the screen")
                    judge(app, isUnder: isUnderTheScreensBar(app), name: "\(name)-floating")
                } else {
                    XCTAssertEqual(isUnderTheScreensBar(app), bug, "\(name): Close is under the status bar only with the bug")
                    judge(app, isUnder: bug, name: name)
                    if bug { caughtFullScreen = true }
                }
            }
        }
        XCTAssertTrue(caughtFullScreen, "iPadOS opened the fixture in a floating window every time, so the bug was never there to catch. This is not a missed bug")
        floats()
    }

    /// The same bug in a window dragged to float: first at the top of the screen, then clear of the status bar.
    private func floats() {
        XCUIDevice.shared.orientation = .landscapeLeft
        guard let app = launch(bug: true, "floating") else { return }
        defer { app.terminate() }
        let feel = OuroFeel(app), screen = app.frame
        if feel.floatingFrame() == nil {
            drag(app, from: CGPoint(x: screen.maxX - 6, y: screen.maxY - 6), to: CGPoint(x: screen.maxX - 200, y: screen.maxY - 160))
        }
        guard let shown = feel.floatingFrame() else { return XCTFail("dragging the window's corner didn't make it float") }
        judge(app, isUnder: isUnderTheScreensBar(app), name: "status-button-floating")
        if isUnderTheScreensBar(app) {
            drag(app, from: CGPoint(x: shown.midX, y: shown.minY + 12), to: CGPoint(x: shown.midX + 80, y: shown.minY + 90))
        }
        guard !isUnderTheScreensBar(app) else { return XCTFail("dragging the window down didn't take it clear of the status bar") }
        judge(app, isUnder: false, name: "status-button-floating-clear")
    }

    private func launch(bug: Bool, _ what: String) -> XCUIApplication? {
        let app = XCUIApplication()
        app.launchArguments = ["-page", "status-button", "-bug", bug ? "1" : "0"]
        app.launch()
        if app.buttons["status-button.close"].waitForExistence(timeout: 30) { return app }
        XCTFail("\(what): Close did not appear")
        app.terminate()
        return nil
    }

    private func drag(_ app: XCUIApplication, from: CGPoint, to: CGPoint) {
        let corner = app.coordinate(withNormalizedOffset: .zero), origin = app.frame.origin
        func at(_ point: CGPoint) -> XCUICoordinate { corner.withOffset(CGVector(dx: point.x - origin.x, dy: point.y - origin.y)) }
        at(from).press(forDuration: 0.3, thenDragTo: at(to), withVelocity: .slow, thenHoldForDuration: 0.3)
        OuroFeel(app).pause(2)
    }

    /// Whether Close is under the status bar, from where XCTest finds the button on the screen and how thick the screen's bar
    /// is, and from nothing the checks work out.
    private func isUnderTheScreensBar(_ app: XCUIApplication) -> Bool {
        let bar = XCUIApplication(bundleIdentifier: "com.apple.springboard").statusBars.firstMatch.frame
        return app.buttons["status-button.close"].frame.minY < min(bar.width, bar.height) - 1
    }

    private func judge(_ app: XCUIApplication, isUnder: Bool, name: String) {
        let feel = OuroFeel(app), clear = feel.record(feel.clearOfChrome(), name: name)
        let named = feel.uncovered(by: ["status-button.close"])
        XCTAssertEqual(clear.passed, !isUnder, "\(name): \(clear.text)")
        XCTAssertEqual(named.passed, !isUnder, "\(name): \(named.text)")
        XCTAssertFalse(named.text.contains("status bar was hidden"), "\(name): \(named.text)")
        guard isUnder else { return }
        XCTAssertTrue(clear.detections.contains { $0.what.contains("status-button.close") && $0.what.contains("status area") }, "\(name): \(clear.text)")
        XCTAssertTrue(named.detections.contains { $0.what.contains("status-button.close") && $0.what.contains("status bar") }, "\(name): \(named.text)")
    }
}

/// Every Ouro Feel check, against the fixture's known bugs: each must fail with `-bug 1` and pass without it. The
/// failing runs are recorded, not asserted as failures of this test, so CI shows both reports.
@MainActor
final class FeelCatchesTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = true
        #if os(iOS)
        // Only from a pose a test leaves behind: on a freshly booted CI simulator, which reads unknown or face up while
        // its screen is portrait, setting portrait timed out "waiting for confirmation of orientation change" and failed
        // the shard's first test (#188).
        let now = XCUIDevice.shared.orientation
        if now.isLandscape || now == .portraitUpsideDown { XCUIDevice.shared.orientation = .portrait }
        #endif
    }

    /// XCTest can end a test early for an app that crashed, and still pass it when the crash was expected. A test that sets how
    /// many builds it judges fails when one was never judged.
    private var buildsToJudge = 0

    override func tearDown() {
        XCTAssertEqual(buildsToJudge, 0, "this many builds were never judged")
        super.tearDown()
    }

    private func launch(_ page: String, bug: Bool, _ extra: [String] = []) -> (XCUIApplication, OuroFeel) {
        let app = XCUIApplication()
        app.launchArguments = ["-page", page, "-bug", bug ? "1" : "0"] + extra
        app.launchEnvironment.merge(OuroFeel.recorderEnvironment) { _, new in new }
        app.launch()
        return (app, OuroFeel(app))
    }

    /// Runs `check` with and without the bug: it must fail with it and pass without it. `builds` narrows it to one
    /// build, for a check long enough that each build is its own test (and its own CI shard).
    private func both(_ page: String, _ extra: [String] = [], builds: [Bool] = [true, false], file: StaticString = #filePath, line: UInt = #line,
                      _ check: (XCUIApplication, OuroFeel) -> (FeelResult, FeelFilm?)) {
        for bug in builds {
            let (app, feel) = launch(page, bug: bug, extra)
            let (raw, film) = check(app, feel)
            let result = feel.record(raw, name: "\(page)-\(bug ? "bug" : "fixed")", film: film)
            XCTAssertEqual(result.passed, !bug, "\(page) with bug=\(bug):\n\(result.text)", file: file, line: line)
            if buildsToJudge > 0 { buildsToJudge -= 1 }
            app.terminate()
        }
    }

    /// ``both(_:_:builds:file:line:_:)`` for a check judged from a screen film: a failing run also saves the film's
    /// contact sheet beside its report (#73).
    private func both(screens page: String, file: StaticString = #filePath, line: UInt = #line,
                      _ check: (XCUIApplication, OuroFeel) -> (FeelResult, FeelScreenFilm)) {
        for bug in [true, false] {
            let (app, feel) = launch(page, bug: bug)
            let (raw, film) = check(app, feel)
            let result = feel.record(raw, name: "\(page)-\(bug ? "bug" : "fixed")", screenFilm: film)
            XCTAssertEqual(result.passed, !bug, "\(page) with bug=\(bug):\n\(result.text)", file: file, line: line)
            if bug { XCTAssertNotNil(film.contactSheet(), "the failing film has a contact sheet to save", file: file, line: line) }
            app.terminate()
        }
    }

    private func isBugBuild(_ app: XCUIApplication) -> Bool {
        guard let i = app.launchArguments.firstIndex(of: "-bug"), i + 1 < app.launchArguments.count else { return false }
        return app.launchArguments[i + 1] == "1"
    }

    /// A movement interrupted halfway, by SwiftUI and by UIKit. A panel on its way out is off the accessibility tree at
    /// once, so it has no bug build: it shows a leaving view is still followed.
    func testAMovementCarriesOnWhenInterrupted() {
        for (name, button, bug) in [("drawer", "Drawer", "jumped"), ("card", "Card", "jumped"), ("stepper", "Step", "lost its speed")] {
            both("interruption") { app, feel in
                let result = feel.keepsMoving("interruption.\(name)", whenPressing: button) { app.buttons[button].tap() }
                // Caught for what it is, not because it could not be checked.
                if isBugBuild(app) { XCTAssertTrue(result.detections.contains { $0.what.contains(bug) }, result.text) }
                return (result, nil)
            }
        }
        let (app, feel) = launch("interruption", bug: false)
        feel.expect(feel.keepsMoving("interruption.panel", whenPressing: "Panel") { app.buttons["Panel"].tap() })
        // Nothing to press is never a pass, and says so.
        let unpressed = feel.keepsMoving("interruption.panel", whenPressing: "Nothing") { app.buttons["Panel"].tap() }
        XCTAssertTrue(!unpressed.passed && unpressed.text.contains("was never interrupted while it moved"), unpressed.text)
        // On its way out there's nothing to press, so it's the way back that is followed and pressed.
        feel.expect(feel.keepsMoving("interruption.drawer", whenPressing: "Shut") { for _ in 0..<2 { app.buttons["Drawer"].tap() } })
    }

    /// A push filmed in the app, frame by frame: the fixed build's page slides in and settles; the bug build's page
    /// appears in one frame, a snap. XCUITest's idle wait cannot hide the push, since the app records it.
    func testAPushFilmedInTheApp() {
        for bug in [false, true] {
            func filmed() -> (XCUIApplication, OuroFeel, FeelFilm) {
                // The first tap on Open is ignored on purpose: a tap that doesn't take must be noticed and retried,
                // never judged as a page that was never on screen (#84).
                let (app, feel) = launch("transition", bug: bug, ["-missTaps", "1"])
                let open = app.buttons["transition.open"]
                XCTAssertTrue(open.waitForExistence(timeout: 30))
                let title = app.staticTexts["transition.title"]
                var film = feel.recordedFilm(["transition.title"]) { open.tap() }
                // A tap that didn't take films a list with no page: the title is in no frame and not on screen after.
                // One that took late is on screen now, and isn't retried, since the push it filmed is already gone. A
                // stalled recording is never retried here, so the recorder's own failures still fail.
                for _ in 0..<2 where film.stalledAt == nil && film.track("transition.title").isEmpty && !title.exists {
                    film = feel.recordedFilm(["transition.title"]) { open.tap() }
                }
                return (app, feel, film)
            }
            var (app, feel, film) = filmed()
            // A film with one frame held for over 0.3 s is a simulator that froze, not a push that snapped or a
            // recorder that failed: on loaded runners one film had a 4.2 s frame, and another 13 frames, one of them
            // 32.7 s long, which ran it past its cap. A passing film's longest frame was 0.26 s. It is filmed again from
            // a fresh launch, and a third frozen film is judged by the frames it has.
            let longestFrame = { (f: FeelFilm) in zip(f.frames, f.frames.dropFirst()).map { $1.t - $0.t }.max() ?? 0 }
            // A film that ran to the recorder's 20 s limit without the page in any frame is a simulator that froze too:
            // on main, a refilmed push stalled at 23.9 s with no page in it, and the page was on screen after (run
            // 43731737949). It is filmed again, up to three films in all. A recorder that stalls while the page is in
            // its frames is never refilmed, so the recorder's own failures still fail.
            let froze = { (f: FeelFilm) in longestFrame(f) > 0.3 || (f.stalledAt != nil && f.track("transition.title").isEmpty) }
            for _ in 0..<2 where froze(film) {
                print("[ouro-feel] the push film froze (longest frame \(longestFrame(film)) s, stalled at \(film.stalledAt.map { "\($0) s" } ?? "never")); filming it once more")
                app.terminate()
                (app, feel, film) = filmed()
            }
            // A good push the runner stalled right before the title moved cannot be judged, so it is filmed once more
            // and the retry is printed; a second unjudged film still fails (#249).
            let busy = { (f: FeelFilm) in f.snaps(of: "transition.title", appearing: true).findings.contains { $0.unchecked && $0.what.contains("busy") } }
            if !bug && busy(film) {
                print("[ouro-feel] the push film was busy where the title moved: \(film.snaps(of: "transition.title", appearing: true).text); filming it once more")
                app.terminate()
                (app, feel, film) = filmed()
            }
            let title = app.staticTexts["transition.title"]
            XCTAssertFalse(film.track("transition.title").isEmpty, title.exists
                ? "the push landed after the film ended, so it was not filmed"
                : "Open never took, so no push was filmed")
            XCTAssertNil(film.stalledAt, "the app recorded the push")
            let xs = Set(film.track("transition.title").map { Int($0.frame.minX.rounded()) })
            // The default gap: a move hidden in under 0.15 s reads as a snap whatever drew it. The bug build's push can
            // take the app 0.1 s to lay out, so the page arrives across one long frame.
            let snap = film.snaps(of: "transition.title", appearing: true)
            // The page does nothing slow, so a freeze in its push is the simulator's: without it, two pushes that took
            // 2.483 s and 1.200 s took 0.400 s and 0.399 s, as on any other run (#249). In an app, a freeze counts.
            let settle = Self.thawed(film, over: 0.3).settles("transition.title", within: 0.8, maxGap: 0.05)
            if bug {
                feel.record(snap, name: "snap-bug", film: film)
                // On a slow machine the page can arrive across a frame longer than the snap check's gap, which it then
                // cannot judge; it still never passes, and the title's single place shows the page did not travel.
                XCTAssertTrue(!snap.detections.isEmpty || busy(film), snap.text)
                XCTAssertFalse(snap.passed, snap.text)
                XCTAssertLessThanOrEqual(xs.count, 2, "the bug build's page did not travel: \(xs.sorted())")
            } else {
                feel.expect(snap)
                feel.record(settle, film: film)
                XCTAssertTrue(settle.passed, settle.text)
                XCTAssertGreaterThanOrEqual(xs.count, 8, "the push was filmed frame by frame: \(xs.sorted())")
            }
            print("[ouro-feel] recorded push (bug \(bug)): \(film.frames.count) frames, \(xs.count) places of the title, cadence \(film.cadence), longest frame \(longestFrame(film))")
            app.terminate()
        }
    }

    /// The film with each frame held longer than `limit` counted as one of its usual frames.
    private static func thawed(_ film: FeelFilm, over limit: Double) -> FeelFilm {
        var thawed = film, frozen = 0.0
        for (i, (a, b)) in zip(film.frames, film.frames.dropFirst()).enumerated() {
            if b.t - a.t > limit { frozen += b.t - a.t - film.typicalGap }
            thawed.frames[i + 1].t -= frozen
        }
        return thawed
    }

    /// A freeze in a push isn't the push's, and a push that is slow frame by frame still is.
    func testAFreezeIsNotThePushs() {
        func push(moving: Int, freeze: Double) -> FeelFilm {
            FeelFilm(window: CGRect(x: 0, y: 0, width: 400, height: 800), frames: (0..<moving + 60).map { i in
                FeelFrame(t: Double(i) / 50 + (i > moving / 2 ? freeze : 0), seen: [
                    FeelSeen(key: "title", frame: CGRect(x: Double(max(0, moving - i)) * 5, y: 100, width: 100, height: 20)),
                ])
            })
        }
        let frozen = push(moving: 20, freeze: 2)
        XCTAssertFalse(frozen.settles("title", within: 0.8).passed, "the check itself counts a freeze")
        XCTAssertTrue(Self.thawed(frozen, over: 0.3).settles("title", within: 0.8).passed)
        XCTAssertFalse(Self.thawed(push(moving: 50, freeze: 2), over: 0.3).settles("title", within: 0.8).passed)
    }

    /// The bug build's panel off the side fails; the covers of a "Reading Now" row (a horizontal ScrollView inside a
    /// vertical one) run off the side in both builds, and in landscape below the window's bottom too, and are a
    /// carousel's in a scrolled shelf, never outside the window (#67).
    func testInsideTheWindow() {
        both("window") { app, feel in
            let result = feel.insideWindow()
            if !isBugBuild(app) {
                XCTAssertTrue(app.buttons["window.cover.4"].exists || app.descendants(matching: .any)["window.cover.4"].exists,
                              "the row runs off the side, so the check is asked about a cover past the edge")
            } else {
                XCTAssertFalse(result.findings.contains { $0.what.contains("window.cover") }, "no cover is outside the window:\n\(result.text)")
            }
            return (result, nil)
        }
    }

    func testTapLanding() {
        both("taps") { app, feel in
            // The OS rate is context only: the bar is absolute, and on the iOS 27.2 simulator UIKit's switch drops it.
            let os = feel.osBaseline(trials: 5, rapid: true)
            let result = feel.tapLanding(on: app.descendants(matching: .any)["taps.toggle"].firstMatch, trials: 3, rapid: 5, rapidBaseline: os)
            if isBugBuild(app) {
                // The lock reads touch timestamps, so a double tap always meets it and paced taps never do.
                XCTAssertTrue(result.detections.contains { $0.what.contains("rapid taps") }, "taps lost while animating are named:\n\(result.text)")
                XCTAssertTrue(result.detections.contains { $0.what.hasPrefix("trailing edge:") }, "the dead strip is named:\n\(result.text)")
            }
            return (result, nil)
        }
    }

    /// Following every button. The segmented picker and the menus are not screens; the walk checks that the menus it
    /// opens close. The Filter menu never closes in the bug build; the Tags menu always closes, so it must pass in
    /// both builds. (Whether a tap opens the system Sort menu varies by iOS version, so the counts allow it either way.)
    /// The walk takes minutes per build, so each build is its own test: CI can run them side by side.
    func testTheWayBackBugBuild() { theWayBack(bug: true) }
    func testTheWayBackFixedBuild() { theWayBack(bug: false) }

    private func theWayBack(bug only: Bool) {
        both("nav", builds: [only]) { app, feel in
            let result = feel.wayBack(follow: FeelFollow(types: [.button]), depth: 1)
            let bug = isBugBuild(app)
            if bug {
                XCTAssertTrue(result.detections.contains { $0.what.contains("nav.filter") }, "the stuck Filter menu is named:\n\(result.text)")
                XCTAssertFalse(result.detections.contains { $0.what.contains("nav.tags") }, "the Tags menu closes:\n\(result.text)")
                XCTAssertFalse(result.detections.contains { $0.what.contains("nav.more") }, "expanding in place is no overlay:\n\(result.text)")
                XCTAssertTrue(result.detections.contains { $0.what.contains("nav.settings") && $0.what.contains("settled back") },
                              "the sheet that refuses a pull down moved and settled back, so it has no gesture back:\n\(result.text)")
                XCTAssertTrue(result.findings.contains { $0.unchecked && $0.what.contains("nav.chef") && $0.what.contains("moved nothing") },
                              "a swipe that moved nothing, even slower, could not be checked:\n\(result.text)")
                XCTAssertFalse(result.detections.contains { $0.what.contains("nav.chef") && $0.what.contains("gesture") },
                               "a swipe that moved nothing is no bug found:\n\(result.text)")
            } else {
                XCTAssertGreaterThanOrEqual(result.measures["overlays"] ?? 0, 2, "both custom menus were checked as overlays:\n\(result.text)")
                XCTAssertTrue(result.passed, "a well-behaved app passes:\n\(result.text)")
                XCTAssertEqual(result.measures["relaunches"], 0, "a well-behaved app needs no recovery:\n\(result.text)")
            }
            return (result, nil)
        }
    }

    /// A push under a tab bar, from a screen whose only other control the pushed page shares, is a new screen: it is
    /// asked for its way back (the bug build hides it) and is no overlay, in both builds.
    func testAPushUnderATabBar() { aPushUnderATabBar() }

    /// The same when the entry's screen lands 8 s after its tap, as on a busy runner (main runs 51693248670 and, over
    /// 5 s late, 51808780707): the walk waits for it, rather than walk the launch screen under the entry's name and
    /// pass. The launch screen's button moves at the tap and, on iOS 26.5, the system renames its tabs: neither is the
    /// entry landing (main run 51763616517).
    func testAnEntryThatLandsLate() { aPushUnderATabBar(["-late", "8"]) }

    /// An entry whose screen never comes is not checked: the launch screen never passes under its name (#510). The tab
    /// the app launches on changes nothing when tapped, and is walked.
    func testAnEntryThatNeverLands() {
        var (_, feel) = launch("push", bug: false, ["-late", "600"])
        feel.readyTimeout = 3
        let follow = FeelFollow(types: [], prefixes: ["none."])
        let never = feel.record(feel.wayBack(from: [chefs], follow: follow), name: "entry-never-lands")
        XCTAssertFalse(never.passed, never.text)
        XCTAssertTrue(never.findings.contains { $0.what.contains("Chefs: the launch screen was still showing") }, never.text)
        let tab = feel.record(feel.wayBack(from: [.tab("Kitchen")], follow: follow), name: "entry-launch-tab")
        XCTAssertFalse(tab.findings.contains { $0.what.contains("still showing") }, "the launch tab is there:\n\(tab.text)")
    }

    private var chefs: FeelEntry {
        FeelEntry("Chefs") { app in
            let link = app.buttons["push.chefs"].firstMatch
            if link.waitForExistence(timeout: 10) { link.tap() }
        }
    }

    private func aPushUnderATabBar(_ extra: [String] = []) {
        both("push", extra) { app, feel in
            let result = feel.wayBack(from: [chefs], follow: FeelFollow(types: [.button]), depth: 1)
            XCTAssertEqual(result.measures["overlays"] ?? 0, 0, "a push is no overlay:\n\(result.text)")
            XCTAssertGreaterThanOrEqual(result.measures["screens"] ?? 0, 1, "the pushed profile is a screen:\n\(result.text)")
            if isBugBuild(app) {
                // Not "push.chef" alone, which the launch screen's push.chefs also holds (main run 51770443528).
                XCTAssertTrue(result.detections.contains { $0.what.contains("push.chef: no visible way back") },
                              "the profile with no way back is named:\n\(result.text)")
            }
            return (result, nil)
        }
    }

    /// The system keyboard is not the app's: with a search field focused, the walk follows none of its keys. A hosted
    /// simulator's Emoji key was once followed, and its picker judged as an overlay that ignores taps outside (#60).
    func testTheKeyboardIsNotWalked() throws {
        let (app, feel) = launch("keyboard", bug: false)
        XCTAssertTrue(app.textFields["keyboard.field"].waitForExistence(timeout: 30))
        // A simulator with a hardware keyboard attached shows no software keyboard, and then there is nothing to skip.
        try XCTSkipUnless(app.keyboards.firstMatch.waitForExistence(timeout: 10), "no software keyboard on this simulator")
        let buttons = FeelFollow(types: [.button])
        // The page is its bar and its one link; the keyboard's suggestions, Emoji, Dictate and first-use tip are
        // neither (#270). Read again after the walk, since the tip can come up either time.
        func readsOnlyThePage(_ when: String) {
            XCTAssertEqual(feel.followable(buttons), ["keyboard.recipe"], when)
            XCTAssertEqual(feel.signature(buttons).split(separator: "|").count, 2, "\(when): \(feel.signature(buttons))")
            XCTAssertEqual(feel.targets(ignoring: []).targets.filter { $0.key == "Continue" }.count, 0, when)
        }
        readsOnlyThePage("before the walk")
        let result = feel.record(feel.wayBack(follow: buttons, depth: 1), name: "keyboard")
        readsOnlyThePage("after the walk")
        for key in ["Emoji", "Dictate", "Next keyboard"] {
            XCTAssertFalse(result.text.contains(key), "the keyboard's \(key) key was walked:\n\(result.text)")
        }
        XCTAssertTrue(result.findings.contains { $0.what.contains("keyboard.recipe") } || (result.measures["screens"] ?? 0) >= 1,
                      "the app's own Recipe link was walked:\n\(result.text)")
        XCTAssertTrue(result.passed, "a search field with the keyboard up has no broken way back:\n\(result.text)")
        app.terminate()
    }

    /// Shapes once misread as missing ways back, none a bug (``KitchenPage`` in the app): a tab switch, a zoom push whose
    /// edge swipe starts lower, a popover of a stepper, and a menu with a submenu. The walk passes them all.
    func testWhatIsNotABrokenWayBack() {
        var (app, feel) = launch("kitchen", bug: false)
        XCTAssertTrue(app.buttons["kitchen.seeAll"].waitForExistence(timeout: 30))
        var result = feel.wayBack(follow: FeelFollow(types: [.button, .cell]), depth: 1)
        // On a loaded free runner the simulator can drop every gesture sent to the zoomed recipe, through the walk's own
        // relaunch too (#112, and #193 on PR #189: twelve gestures, all moved=false, back button hittable). The walk then
        // says it could not check, and nothing else is wrong; walk once more on a fresh launch. A real miss comes back.
        let untouched = { (r: FeelResult) in
            !r.passed && r.findings.allSatisfy { $0.note || ($0.unchecked && $0.what.contains("the touch never reached the app")) }
        }
        if untouched(result) {
            print("[ouro-feel] no gesture reached the zoomed recipe; walking once more on a fresh launch (#193)")
            app.terminate()
            (app, feel) = launch("kitchen", bug: false)
            XCTAssertTrue(app.buttons["kitchen.seeAll"].waitForExistence(timeout: 30))
            result = feel.wayBack(follow: FeelFollow(types: [.button, .cell]), depth: 1)
        }
        result = feel.record(result, name: "kitchen")
        XCTAssertTrue(result.passed, "none of these is a broken way back:\n\(result.text)")
        XCTAssertTrue(result.findings.contains { $0.what.contains("kitchen.seeAll") && $0.what.contains("switched to") },
                      "See all is a tab switch:\n\(result.text)")
        XCTAssertTrue(result.findings.contains { $0.what.contains("kitchen.serves") && $0.what.contains("stepper") },
                      "the stepper's popover is asked only for a tap outside:\n\(result.text)")
        XCTAssertGreaterThanOrEqual(result.measures["good"] ?? 0, 1, "the zoomed recipe has a way back and a gesture back:\n\(result.text)")
        XCTAssertGreaterThanOrEqual(result.measures["overlays"] ?? 0, 2, "the popover and the menu were both checked:\n\(result.text)")
        XCTAssertFalse(result.findings.contains { $0.what.contains("kitchen.openInRecipes") && $0.what.contains("switched to") },
                       "Open in Recipes pushes a page, so it is checked as one, not noted as a tab switch:\n\(result.text)")
        app.terminate()
    }

    /// Near misses of those shapes (``KitchenPage`` with `-bug 1`), each a real broken way back the walk must still
    /// catch: a tab switch that pushes a page with its back button hidden, a popover whose Apply does not close it
    /// (it also holds a slider), and a menu that stays open after a pick while an Undo toast shows elsewhere.
    func testNearMissesOfWhatIsNotABrokenWayBack() {
        let (app, feel) = launch("kitchen", bug: true)
        XCTAssertTrue(app.buttons["kitchen.seeAll"].waitForExistence(timeout: 30))
        let result = feel.record(feel.wayBack(follow: FeelFollow(types: [.button, .cell]), depth: 1), name: "kitchen-bug")
        XCTAssertFalse(result.passed, "each near miss is a broken way back:\n\(result.text)")
        for key in ["kitchen.openInRecipes", "kitchen.heat", "kitchen.tidy"] {
            XCTAssertTrue(result.detections.contains { $0.what.contains(key) }, "\(key) is named:\n\(result.text)")
        }
        for key in ["kitchen.seeAll", "kitchen.serves", "kitchen.recipe", "kitchen.more"] {
            XCTAssertFalse(result.detections.contains { $0.what.contains(key) }, "\(key) is still no bug:\n\(result.text)")
        }
        app.terminate()
    }

    func testOverlayDismissal() {
        both("overlay") { _, feel in (feel.overlays([.button("overlay.open", overlay: "overlay.sidebar", pick: "overlay.saved")]), nil) }
    }

    func testPlaceStability() {
        both("place", ["-resetPlace", "1"]) { app, feel in
            for _ in 0..<3 { app.buttons["place.next"].tap() }
            // Relaunches keep the place: drop the reset.
            if let i = app.launchArguments.firstIndex(of: "-resetPlace") { app.launchArguments.removeSubrange(i...(i + 1)) }
            return (feel.place(read: { app.staticTexts["place.text"].label }), nil)
        }
    }

    /// The motion genres from one film each, on the fixture's own clock (``FixtureClock`` in the app): the film taps
    /// Play, then advances the app a tick (0.1 s) at a time and samples each tick, so a busy runner films the same 36
    /// frames as a quiet one, only more slowly. The motion starts half a second after Play.
    private func motion(_ judge: (FeelFilm) -> FeelResult) {
        both("motion") { app, feel in
            let play = app.buttons["motion.play"]
            _ = play.waitForExistence(timeout: 10)
            // Play before the film: nothing moves until the test advances the app's clock, and a Play that did not take
            // would leave a still card that no motion check can fail (#65). Tapped again if it did not take.
            let played = app.staticTexts["motion.played"]
            for _ in 0..<3 where !played.exists {
                play.tap()
                _ = played.waitForExistence(timeout: 10)
            }
            XCTAssertTrue(played.exists, "the motion page never started playing, so its film was not judged")
            guard played.exists else { return (FeelResult(check: "motion", passed: false, summary: "could not check: Play never took"), nil) }
            let film = feel.film(["motion.card", "motion.ghost", "Pancakes", "bar.full", "bar.compact"], steps: 35, tick: 0.1,
                                 clock: "motion.clock", advance: FeelClock.darwinNotification("bot.ouro.feel.fixture.tick"))
            return (judge(film), film)
        }
    }

    func testSnapWithNoTransition() { motion { $0.snaps(of: "motion.card") } }
    func testJumpAfterLanding() { motion { $0.jumps(of: "motion.card") } }
    func testDoubleDraw() { motion { $0.doubleDraws(of: ["Pancakes"]) } }
    func testLateOrLingeringChrome() { motion { $0.chrome(from: "bar.full", to: "bar.compact") } }
    /// The fixed card eases for 0.8 s of the app's clock; the bug's late nudge, 2 s after it landed, is well past 1.25 s.
    func testSettleTime() { motion { $0.settles("motion.card", within: 1.25) } }

    /// Flicker on the app's own clock: the bug's words turn, turn back and turn again, and its badge blinks on for one
    /// tick; the fixed page turns once and its badge appears once.
    func testFlicker() {
        both("flicker") { app, feel in
            let play = app.buttons["flicker.play"]
            _ = play.waitForExistence(timeout: 10)
            // Play before the film, as the motion page does (#65): nothing changes until the test advances the app's
            // clock, and a Play that did not take would film a still page with no badge (#86).
            let played = app.staticTexts["flicker.played"]
            guard tapUntil(play, { played.exists }) else {
                XCTFail("the flicker page never started playing, so its film was not judged")
                return (FeelResult(check: FeelGenre.flicker.rawValue, passed: false, summary: "could not check: Play never took"), nil)
            }
            let film = feel.film(["flicker.words", "flicker.badge"], steps: 12, tick: 0.1, clock: "flicker.clock",
                                 advance: FeelClock.darwinNotification("bot.ouro.feel.fixture.tick"))
            let result = film.flickers(of: ["flicker.words", "flicker.badge"])
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("flicker.words") && $0.what.contains("taken back") }, result.text)
                XCTAssertTrue(result.detections.contains { $0.what.contains("flicker.badge") && $0.what.contains("blinked on") }, result.text)
            }
            return (result, film)
        }
    }

    /// Flicker of the whole screen, judged from screenshots on the app's own clock: no element names the page. The bug's
    /// page turns, goes back for three ticks and turns again; the fixed page turns once.
    func testScreenFlicker() {
        both(screens: "screen-flicker") { app, feel in
            let play = app.buttons["screenflicker.play"]
            _ = play.waitForExistence(timeout: 10)
            // Both builds turn the page three ticks after Play, so a film that rests in one state only is a Play that
            // didn't take (CI, #185's run 43735965549: the bug build "never came back to a state it left"), never a page
            // that held. It is filmed once more from a fresh launch; a second still film is judged as it is.
            var film = FeelScreenFilm(frames: [])
            for attempt in 1...2 {
                if attempt > 1 {
                    print("[ouro-feel] the screen film never left its first state, so Play didn't take; filming it once more (#188)")
                    app.terminate()
                    app.launch()
                    _ = play.waitForExistence(timeout: 10)
                }
                film = feel.screenFilm(steps: 14, tick: 0.1, clock: "screenflicker.clock",
                                       advance: FeelClock.darwinNotification("bot.ouro.feel.fixture.tick")) { play.tap() }
                if film.stalledAt != nil || film.states().count >= 2 { break }
            }
            XCTAssertNil(film.stalledAt, "the app's clock answered every tick")
            let result = film.flickers()
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("came back to it") }, result.text)
            }
            return (result, film)
        }
    }

    /// In landscape, the screen film still blanks the app's clock (#73): its label changes every tick, so a clock left
    /// showing would make every tick a new state. With nothing else moving, every sample of the film is the same picture.
    /// The check is not vacuous: unblanked, at this width, two ticks of the clock are different pictures.
    func testTheClockIsBlankedInLandscape() {
        clockIsBlanked(landscape: true)
    }

    /// The same in portrait. On an iPhone the other screen films prove it too; on an iPad the fixture, an iPhone app,
    /// runs in compatibility mode, in a window smaller than the screen, and CI's iPad lane runs this and the landscape
    /// test there to prove the blanking lands on the clock (#73, item 2).
    func testTheClockIsBlankedInPortrait() {
        clockIsBlanked(landscape: false)
    }

    private func clockIsBlanked(landscape: Bool) {
        let (app, feel) = launch("screen-flicker", bug: false)
        defer { app.terminate(); XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.buttons["screenflicker.play"].waitForExistence(timeout: 10))
        let clock = app.staticTexts["screenflicker.clock"]
        let way = landscape ? "landscape" : "portrait"
        if landscape {
            XCUIDevice.shared.orientation = .landscapeLeft
            let deadline = Date().addingTimeInterval(10)
            // The screen turns. On an iPad the fixture, an iPhone app in compatibility mode, keeps a portrait window in
            // the middle of the landscape screen, so the window's own shape says nothing.
            func wide() -> Bool { let s = XCUIScreen.main.screenshot().image.size; return clock.exists && s.width > s.height }
            while !wide(), Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.2)) }
            XCTAssertTrue(wide(), "the screen never turned to landscape")
        }
        Thread.sleep(forTimeInterval: 1)
        let tick = FeelClock.darwinNotification("bot.ouro.feel.fixture.tick")
        // Unblanked (no element is keyed "no-clock"), two ticks apart: the clock's digits show.
        guard let before = feel.screenPicture(clock: "no-clock", width: 640) else { return XCTFail("no screenshot") }
        tick(); tick()
        Thread.sleep(forTimeInterval: 0.5)
        guard let after = feel.screenPicture(clock: "no-clock", width: 640) else { return XCTFail("no screenshot") }
        XCTAssertGreaterThan(FeelScreenFilm.difference(before, after) ?? 0, 0, "the clock's ticks don't show at this width, so the check below proves nothing")
        let film = feel.screenFilm(steps: 6, tick: 0.1, clock: "screenflicker.clock", advance: tick, width: 640)
        XCTAssertNil(film.stalledAt, "the app's clock answered every tick")
        if landscape {
            XCTAssertGreaterThan(film.frames.first.map { $0.width } ?? 0, film.frames.first.map { $0.height } ?? 0, "the film is landscape")
        }
        // Where two pictures differ, in points: so a failure says what changed.
        guard let first = film.frames.first else { return XCTFail("the film has no samples") }
        let scale = XCUIScreen.main.screenshot().image.size.width / CGFloat(first.width)
        let (snapshotWindow, seen) = feel.seen(["screenflicker.clock"])
        let snapshotClock = seen.first?.frame ?? .null
        func change(_ a: FeelScreenFrame, _ b: FeelScreenFrame) -> CGRect {
            var box = CGRect.null
            for i in 0..<min(a.gray.count, b.gray.count) where a.gray[i] != b.gray[i] {
                box = box.union(CGRect(x: CGFloat(i % a.width) * scale, y: CGFloat(i / a.width) * scale, width: scale, height: scale))
            }
            return box
        }
        // Only a change where the clock's digits are drawn is a clock left showing. A system banner that dropped in
        // during the film ("Ready for Apple Intelligence", main's run 51129396620) is not one.
        let digits = change(before, after)
        for (n, frame) in film.frames.enumerated().dropFirst() where change(first, frame).intersects(digits) {
            let box = change(first, frame)
            XCTFail("sample \(n) differs from the first at \(box) (screen points), the clock at \(clock.frame), window \(app.windows.firstMatch.frame); in the app's snapshot, the clock at \(snapshotClock), window \(snapshotWindow): the clock is not blanked in \(way)")
        }
        feel.record(film.flickers(states: 1), name: "\(way)-clock", screenFilm: film)
    }

    /// The first page shown after an open holds, judged from screenshots: the bug's cover goes onto another page that
    /// then jumps to his; the fixed cover holds until his page shows.
    func testRevealHolds() {
        both(screens: "reveal") { app, feel in
            let open = app.buttons["reveal.open"]
            _ = open.waitForExistence(timeout: 10)
            // The cover is up until Open: its picture is what the film's cover must look like.
            guard let cover = feel.screenPicture(clock: "reveal.clock") else {
                return (FeelResult.judged(check: FeelGenre.jumpAfterLanding.rawValue, passing: "", failing: { _ in "" },
                                          findings: [.couldNotCheck("no screenshot of the cover")]), FeelScreenFilm(frames: []))
            }
            // 2.4 s: the fixed build's page shows 0.7 s after Open takes, and a loaded runner can take Open late (main,
            // 2026-11-15: a 1.4 s film ended on the cover, "film for longer"). The bug build's jump comes 0.4 s after its
            // first page, so a longer film still sees it.
            let film = feel.screenFilm(steps: 24, tick: 0.1, clock: "reveal.clock",
                                       advance: FeelClock.darwinNotification("bot.ouro.feel.fixture.tick")) { open.tap() }
            XCTAssertNil(film.stalledAt, "the app's clock answered every tick")
            let result = film.revealHolds(cover: cover)
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("was replaced") }, result.text)
            }
            return (result, film)
        }
    }

    /// The same open, from a shelf that looks nothing like the cover (#73, item 4). The cover's picture is taken once
    /// Open has put the cover up, before the clock moves it on, and the film is judged against that. Judged against the
    /// shelf, the screen before Open, the film can't be checked, since no rest looks like it.
    func testRevealHoldsFromACoverShotWhileItIsUp() {
        both(screens: "reveal-shelf") { app, feel in
            let open = app.buttons["reveal.open"]
            _ = open.waitForExistence(timeout: 10)
            func couldNotCheck(_ why: String) -> FeelResult {
                FeelResult.judged(check: FeelGenre.jumpAfterLanding.rawValue, passing: "", failing: { _ in "" }, findings: [.couldNotCheck(why)])
            }
            guard let shelf = feel.screenPicture(clock: "reveal.clock") else { return (couldNotCheck("no screenshot of the shelf"), FeelScreenFilm(frames: [])) }
            open.tap()
            // Open has taken once the cover is up: the screen no longer looks like the shelf. The clock doesn't move
            // until the film ticks it, so the cover stays up for its picture.
            var cover = shelf
            let deadline = Date().addingTimeInterval(10)
            while (FeelScreenFilm.difference(shelf, cover) ?? 0) < 1, Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
                if let now = feel.screenPicture(clock: "reveal.clock") { cover = now }
            }
            XCTAssertGreaterThan(FeelScreenFilm.difference(shelf, cover) ?? 0, 1, "the cover looks like the shelf, so this proves nothing")
            let film = feel.screenFilm(steps: 24, tick: 0.1, clock: "reveal.clock",
                                       advance: FeelClock.darwinNotification("bot.ouro.feel.fixture.tick"))
            XCTAssertNil(film.stalledAt, "the app's clock answered every tick")
            let fromShelf = film.revealHolds(cover: shelf)
            XCTAssertTrue(fromShelf.findings.contains { $0.unchecked },
                          "judged against the shelf, nothing looks like the cover: \(fromShelf.text)")
            let result = film.revealHolds(cover: cover)
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("was replaced") }, result.text)
            }
            return (result, film)
        }
    }

    /// The same open as ``testRevealHolds`` for an app with no clock of its own (#94): the page runs on wall time and the
    /// film is one screenshot per XCUITest read, judged in reads. The bug's cover goes onto another page that then jumps
    /// to his; the fixed cover holds until his page shows.
    func testRevealHoldsByReads() {
        both("reveal-reads") { app, feel in
            let open = app.buttons["revealreads.open"]
            _ = open.waitForExistence(timeout: 10)
            // At least 7 s: the bug's jump comes 4 s after Open, and a loaded runner can take the tap late. The film
            // shoots its own cover first, with its own settings, while the cover is up (#73, item 5).
            let film = feel.screenFilm(cover: true, atLeast: 7) { open.tap() }
            XCTAssertEqual(film.byReads, true)
            XCTAssertNotNil(film.cover, "the film shot its cover")
            XCTAssertTrue(film.timedBy?.contains("reads") ?? false, film.timedBy ?? "no timedBy")
            let result = film.revealHolds()
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("was replaced") }, result.text)
            }
            return (result, nil)
        }
    }

    /// Place kept through stray input: a tap in the middle, an edge swipe, the Contents sheet swiped away and a trip
    /// to the Home Screen, after reading on to page 3. The bug build's middle tap turns the page and its sheet resets it.
    func testPlaceKeptThroughStrayInput() {
        both("stray") { app, feel in
            let next = app.buttons["stray.next"]
            _ = next.waitForExistence(timeout: 10)
            next.tap(); next.tap()
            let contents = FeelPlaceStep.sheetDismissed("Contents", sheet: "stray.sheet") { $0.buttons["stray.contents"].tap() }
            let result = feel.placeHeld(across: [.strayTap(), .edgeSwipe, contents, .background],
                                        read: { app.staticTexts["stray.page"].label })
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.hasPrefix("stray tap") }, result.text)
                XCTAssertTrue(result.detections.contains { $0.what.hasPrefix("Contents opened and swiped away") }, result.text)
                XCTAssertFalse(result.detections.contains { $0.what.hasPrefix("edge swipe") }, result.text)
            }
            return (result, nil)
        }
    }

    /// Place kept through stray input in a reader that scrolls: a tap at the top edge (the status bar) and a swipe
    /// across and back, among the other stray steps. The bug build's status bar tap scrolls to the chapter's start, and
    /// coming back from the next chapter lands at this one's end, as Gatefold build 39's scroll mode did.
    func testPlaceKeptThroughAStatusBarTapAndASwipeAcrossAndBack() {
        both("scroll-reader") { app, feel in
            let place = app.staticTexts["scroll.place"]
            XCTAssertTrue(place.waitForExistence(timeout: 10))
            let result = feel.placeHeld(across: FeelPlaceStep.strayReading, read: { place.label })
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.hasPrefix("tap at the top edge") }, result.text)
                XCTAssertTrue(result.detections.contains { $0.what.hasPrefix("swipe across and back") }, result.text)
                XCTAssertFalse(result.detections.contains { $0.what.hasPrefix("stray tap") }, result.text)
            }
            return (result, nil)
        }
    }

    /// The fixed build's swipe across really reaches the next chapter, so the round trip's pass is a trip that came
    /// back, not a swipe that never arrived.
    func testTheSwipeAcrossReachesTheNextChapter() {
        let (app, _) = launch("scroll-reader", bug: false)
        let place = app.staticTexts["scroll.place"]
        XCTAssertTrue(place.waitForExistence(timeout: 10))
        let start = place.label
        let w = app.windows.firstMatch.frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: w.minX + w.width * 0.8, dy: w.midY))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: w.minX + w.width * 0.2, dy: w.midY)), withVelocity: .fast, thenHoldForDuration: 0)
        let away = NSPredicate { _, _ in place.label.hasPrefix("chapter 2") }
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: away, object: nil)], timeout: 10), .completed,
                       "the swipe across reached chapter 2 (was \(start), now \(place.label))")
        app.terminate()
    }

    /// Covered content: the bug build's running head sits over the first line and its Close button under the status
    /// bar; the fixed build's sit clear.
    func testCoveredContent() {
        both("cover") { app, feel in
            XCTAssertTrue(app.staticTexts["cover.line.1"].waitForExistence(timeout: 10))
            let result = feel.uncovered(by: ["cover.head", "cover.close"])
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("\"cover.head\" covers") }, result.text)
                // Only when the system reported the status bar along the window's top; otherwise the report notes it,
                // and this says so in the log rather than passing quietly.
                if result.findings.contains(where: { $0.note && $0.what.contains("status bar") }) {
                    print("[ouro-feel] cover-bug: the status bar was not read, so Close under it was not judged")
                } else {
                    XCTAssertTrue(result.detections.contains { $0.what.contains("\"cover.close\"") && $0.what.contains("status bar") },
                                  result.text)
                }
            }
            return (result, nil)
        }
    }

    /// Content readiness (gatefold run 46076998864): a check waits for what it measures instead of scoring an empty
    /// page. The fixed page's words and ready signal arrive once the check has begun, and the covered-content check waits for
    /// them and passes. The bug page's never arrive, and the check fails as "never became ready", with no bug found.
    /// Each build runs with the app's ready signal and without it, when the check waits on its own content alone.
    func testACheckWaitsForContentAndSaysWhenItNeverComes() {
        for signal in [true, false] {
            for bug in [true, false] {
                let name = "late-\(bug ? "bug" : "fixed")-\(signal ? "signal" : "content")"
                var (app, feel) = launch("late", bug: bug)
                if signal { feel.ready = { ($0.descendants(matching: .any)["late.ready"].firstMatch.value as? String) == "1" } }
                feel.readyTimeout = bug ? 20 : 60
                XCTAssertTrue(app.staticTexts["late.head"].waitForExistence(timeout: 10))
                XCTAssertFalse(app.staticTexts["late.line.1"].exists, "\(name): the words were there before the check began")
                DispatchQueue.global().asyncAfter(deadline: .now() + 5) { FeelClock.darwinNotification("bot.ouro.feel.fixture.tick")() }
                let began = Date()
                let result = feel.record(feel.uncovered(by: ["late.head"], within: "late.page"), name: name)
                let took = Date().timeIntervalSince(began)
                print("[ouro-feel] \(name): \(result.passed ? "PASS" : "FAIL") after \(String(format: "%.1f", took)) s: \(result.summary)")
                if bug {
                    XCTAssertFalse(result.passed, "\(name)\n\(result.text)")
                    XCTAssertTrue(result.summary.hasPrefix("never became ready: no content came on screen"), "\(name)\n\(result.text)")
                    XCTAssertTrue(result.findings.contains(where: \.neverReady), "\(name)\n\(result.text)")
                    XCTAssertTrue(result.detections.isEmpty, "\(name): an empty page is never scored\n\(result.text)")
                    XCTAssertGreaterThanOrEqual(result.measures["waited"] ?? 0, 20, "\(name)\n\(result.text)")
                } else {
                    XCTAssertTrue(result.passed, "\(name)\n\(result.text)")
                    XCTAssertTrue(app.staticTexts["late.line.1"].exists, "\(name): the check passed before the words came")
                }
                app.terminate()
            }
        }
    }

    /// Inside the window, for what you read too: the bug build's text column slides past the window's side while
    /// every control stays inside.
    func testInsideTheWindowAlsoChecksTheTextColumn() {
        both("cover") { app, feel in
            XCTAssertTrue(app.staticTexts["cover.line.1"].waitForExistence(timeout: 10))
            let result = feel.insideWindow(poses: [.current], also: ["cover.column"])
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("cover.column") }, result.text)
            }
            return (result, nil)
        }
    }

    /// Viewport holds still: the bug build's page scrolls sideways too and its lines run past the window's side, so a
    /// drag across pans the text; the fixed build's page holds, and the shelf inside it scrolls sideways as it should.
    func testViewportHoldsStill() {
        both("viewport") { app, feel in
            XCTAssertTrue(app.staticTexts["viewport.line.1"].waitForExistence(timeout: 10))
            let result = feel.viewportHolds()
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("past the trailing side of scroll view \"viewport.page\"") },
                              result.text)
                XCTAssertTrue(result.detections.contains { $0.what.contains("moved its content") }, result.text)
            }
            XCTAssertFalse(app.staticTexts["viewport.sheet"].exists, "a drag pressed the card it crossed")
            return (result, nil)
        }
    }

    /// Chrome floats over content: the bug build's pill sits under the page and shrinks it; the fixed build's floats
    /// over the lines, which run underneath and end clear of it.
    func testChromeFloatsOverContent() {
        both("float") { app, feel in
            XCTAssertTrue(app.staticTexts["float.line.1"].waitForExistence(timeout: 10))
            let result = feel.chromeFloats(["float.restart"], over: "float.page")
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("sits beside") }, result.text)
            }
            return (result, nil)
        }
    }

    /// Chrome floats over content, at the end: the bug build's pill floats, but the last line stays under it however
    /// far the page scrolls.
    func testChromeLeavesTheEndClear() {
        both("float-under") { app, feel in
            XCTAssertTrue(app.staticTexts["float.line.1"].waitForExistence(timeout: 10))
            let result = feel.chromeFloats(["float.restart"], over: "float.page")
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("stays") && $0.what.contains("under") }, result.text)
            }
            return (result, nil)
        }
    }

    /// One action finishes the intent: the bug build's book downloads and stays shut until a second tap; the fixed
    /// build's opens once its download is done.
    func testOneActionFinishesTheIntent() {
        both("intent") { app, feel in
            let book = app.buttons["intent.book"]
            XCTAssertTrue(book.waitForExistence(timeout: 10))
            let result = feel.finishesIntent(book, opens: "intent.reader", within: 20)
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("took a second tap") }, result.text)
            }
            return (result, nil)
        }
    }

    /// Still while idle: the bug build's Close and status bar take turns three times a second with no input.
    func testStillWhileIdle() {
        both("idle") { app, feel in
            XCTAssertTrue(app.staticTexts["idle.page"].waitForExistence(timeout: 10))
            let result = feel.stillWhileIdle(for: 3)
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("\"idle.close\"") }, result.text)
            }
            return (result, nil)
        }
    }

    /// Still while idle judges only what the app draws (gatefold #639's run 46078753578): a control with no name that
    /// comes into the app far past the window's edge mid-watch is not a change.
    func testStillWhileIdleJudgesOnlyWhatIsDrawn() {
        let (app, feel) = launch("idle", bug: false, ["-offstage", "1"])
        XCTAssertTrue(app.staticTexts["idle.page"].waitForExistence(timeout: 10))
        let before = app.buttons.count
        let result = feel.record(feel.stillWhileIdle(for: 20), name: "idle-offstage")
        let after = app.buttons.count
        print("[ouro-feel] idle-offstage: \(result.passed ? "PASS" : "FAIL"): \(result.summary) (buttons \(before) then \(after))")
        XCTAssertEqual(before, 1, "the near miss came before the watch began")
        XCTAssertEqual(after, 2, "the control past the edge never came into the app, so this proves nothing")
        XCTAssertTrue(result.passed, result.text)
        app.terminate()
    }

    /// Still while idle believes the screen over accessibility (poopalz run 51311638050): a button accessibility loses
    /// while its picture stays is noted, and one that really goes still fails.
    func testStillWhileIdleKnowsALostControlFromAGoneOne() {
        for (help, passes) in [("drawn", true), ("gone", false)] {
            let (app, feel) = launch("idle", bug: false, ["-help", help])
            XCTAssertTrue(app.buttons["idle.help"].waitForExistence(timeout: 10), "the button left before the watch began")
            let result = feel.record(feel.stillWhileIdle(for: 20), name: "idle-help-\(help)")
            print("[ouro-feel] idle-help-\(help): \(result.passed ? "PASS" : "FAIL"): \(result.summary)")
            XCTAssertFalse(app.buttons["idle.help"].exists, "the button never left accessibility, so this proves nothing")
            XCTAssertEqual(result.passed, passes, result.text)
            XCTAssertTrue(result.findings.contains { $0.what.contains("\"idle.help\"") }, result.text)
            app.terminate()
        }
    }

    /// One tick of the fixture's clock, then a wait for the app to show it, so each read is one tick later however slow
    /// the runner.
    private func tick(_ app: XCUIApplication) -> () -> Void {
        let clock = app.staticTexts["fight.clock"]
        let advance = FeelClock.darwinNotification("bot.ouro.feel.fixture.tick")
        return {
            let before = clock.label
            advance()
            let deadline = Date().addingTimeInterval(30)
            while clock.label == before && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
        }
    }

    /// The fight page's place: empty while the veil is up.
    private func fightPlace(_ app: XCUIApplication) -> () -> String {
        { app.staticTexts["fight.veil"].exists ? "" : app.staticTexts["fight.page"].label }
    }

    /// Taps until `took` holds, up to three times. A loaded simulator can drop a tap, and a move that never happened
    /// would be judged as a place that held (#86); with nothing on the app's clock advancing, a second tap is safe.
    private func tapUntil(_ target: XCUIElement, _ took: () -> Bool) -> Bool {
        for _ in 0..<3 where !took() {
            target.tap()
            let deadline = Date().addingTimeInterval(5)
            while !took() && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        }
        return took()
    }

    /// Navigation that fights you, read once a tick on the app's own clock: the bug build's sync lands three ticks after
    /// Next and pulls the page back; the fixed build's sync agrees.
    func testNavigationThatFightsYou() {
        both("fight") { app, feel in
            _ = app.buttons["fight.next"].waitForExistence(timeout: 10)
            // Both builds show page 2 at once; the bug's sync pulls it back only once the clock advances.
            let turn = FeelPlaceStep("next page") { feel in
                let page = feel.app.staticTexts["fight.page"]
                // Any page past the first: on a loaded runner a tap can take after tapUntil's 5 s wait, and the tap
                // sent after it takes too (Page 3). That is still Next taking, and each build's sync still follows it.
                XCTAssertTrue(self.tapUntil(feel.app.buttons["fight.next"]) { page.exists && page.label != "Page 1" }, "Next never took")
            }
            let result = feel.placeFights([turn], reads: 6, between: tick(app), read: fightPlace(app))
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("late restore") }, result.text)
            }
            return (result, nil)
        }
    }

    /// A tap on the right edge while a Contents jump's veil is up: the bug build queues it and lands a page past the one
    /// chosen; the fixed build swallows it and lands on page 30.
    func testATapWhileAJumpIsUnderWayLandsWhereYouChose() {
        both("fight") { app, feel in
            _ = app.buttons["fight.contents"].waitForExistence(timeout: 10)
            let jump = FeelPlaceStep("Contents to page 30, with a tap on the right edge under the veil") { feel in
                let veil = feel.app.staticTexts["fight.veil"]
                XCTAssertTrue(self.tapUntil(feel.app.buttons["fight.contents"]) { veil.exists }, "Contents never took")
                let edge = feel.app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5))
                if self.isBugBuild(feel.app) {
                    // The bug build queues the tap and marks it; a dropped one would land on page 30 and pass it.
                    let queued = feel.app.staticTexts["fight.queued"]
                    for _ in 0..<3 where !queued.exists { edge.tap(); _ = queued.waitForExistence(timeout: 5) }
                    XCTAssertTrue(queued.exists, "the edge tap under the veil never took")
                } else {
                    edge.tap()
                }
            }
            let result = feel.placeFights([.move(jump, landsOn: "Page 30")], reads: 6, between: tick(app), read: fightPlace(app))
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("not where you chose") }, result.text)
            }
            return (result, nil)
        }
    }

    /// No input at all: the bug build's cloud reply, arriving three ticks after the page opens, moves the page; the
    /// fixed build offers it instead.
    func testALateCloudReplyNeverMovesThePlace() {
        both("fight", ["-cloud", "1"]) { app, feel in
            _ = app.buttons["fight.next"].waitForExistence(timeout: 10)
            let result = feel.placeHeld(across: [.noInput], reads: 6, between: tick(app), read: fightPlace(app))
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.hasPrefix("no input moved the place") }, result.text)
            }
            return (result, nil)
        }
    }

    // MARK: Gatefold's jank hunt, 2026-11-27 (ourostack/gatefold#646 to #654)

    /// Content clears the fold, on a fold the page declares (no simulator folds): the bug's one column runs across it;
    /// the fixed page has a page on each side.
    func testContentClearsTheFold() {
        both("fold") { app, feel in
            _ = app.descendants(matching: .any)["ouro.fold"].waitForExistence(timeout: 10)
            let result = feel.clearsTheFold(spread: true, posture: "a simulated fold, held like a book")
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("runs across the fold") }, result.text)
            }
            return (result, nil)
        }
    }

    /// A turn lays out like a fresh launch: the bug's portrait panel lingers in landscape, and is missing when it turns
    /// back; the fixed page's panel follows the window.
    func testATurnLaysOutLikeAFreshLaunch() {
        both("relayout") { app, feel in
            _ = app.descendants(matching: .any)["relayout.page"].waitForExistence(timeout: 10)
            let result = feel.laysOutFresh()
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("\"relayout.panel\" is still on screen") }, result.text)
            }
            return (result, nil)
        }
    }

    /// Your place survives a turn, with a scroll between turns: the bug goes back to the first turn's place; the fixed
    /// page keeps the line at the top.
    func testYourPlaceSurvivesATurn() {
        both("turn-place") { app, feel in
            _ = app.scrollViews["turn.page"].waitForExistence(timeout: 10)
            let result = feel.placeSurvivesTurns(within: "turn.page")
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("the place") }, result.text)
            }
            return (result, nil)
        }
    }

    /// What you're typing survives a new shape: the bug builds quit, lose the words, lose the caret and put it back at the
    /// end (#694), and each is named; the fixed page keeps all three.
    func testWhatYoureTypingSurvivesANewShape() {
        for (loses, said) in [("words", "lost the words"), ("caret", "lost the caret"), ("place", "moved the caret from")] {
            typingLoses(loses, said)
        }
        both("typing", builds: [false]) { _, feel in (feel.typingSurvives(in: "typing.field"), nil) }
    }

    /// A field that takes no more typing after a change is the app's doing while it's still empty too, but not when iOS had
    /// the keys or when nobody could tell (#802).
    func testAnEmptyFieldThatStopsTakingTypingIsTheAppsDoing() {
        typingLoses("keys", "an empty field left a caret that takes no typing", appHasKeys: { true })
        // iOS has the keys at the change that loses the caret, and the app has them once the caret is back.
        var asked = 0
        both("typing", ["-loses", "caretAndKeys"], builds: [true]) { _, feel in
            let result = feel.typingSurvives(in: "typing.field", appHasKeys: { asked += 1; return asked > 1 })
            XCTAssertTrue(result.detections.contains { $0.what.contains("an empty field left a caret that takes no typing") }, result.text)
            return (result, nil)
        }
        let unchecked: [(String, String, () -> Bool?)] = [
            ("keys", "iOS kept the keys", { false }), ("keys", "couldn't be read", { nil }),
        ]
        for (loses, said, appHasKeys) in unchecked {
            both("typing", ["-loses", loses], builds: [true]) { _, feel in
                let result = feel.typingSurvives(in: "typing.field", appHasKeys: appHasKeys)
                XCTAssertTrue(result.detections.isEmpty && result.text.contains(said), "\(loses):\n\(result.text)")
                return (result, nil)
            }
        }
    }

    /// The same check on an app that quits. XCTest fails a test whose app crashed, beside what the check says, and its report
    /// can come half a minute later (#761). So this crash has a test of its own, which waits for the report: a crash in
    /// another build still fails the test above.
    func testAnAppThatQuitsAsYouTypeIsCaught() {
        let reported = expectation(description: "XCTest reported the crash")
        reported.expectedFulfillmentCount = 2
        reported.assertForOverFulfill = false
        let crash = XCTExpectedFailure.Options()
        crash.isStrict = false
        crash.issueMatcher = { issue in
            guard issue.compactDescription.contains("crashed") else { return false }
            reported.fulfill()
            return true
        }
        XCTExpectFailure("the app quits on purpose", options: crash)
        typingLoses("app", "made the app quit")
        // An app that quits on the first text it's given has no keys either, and that is never put down to iOS (#797).
        typingLoses("appAsTyped", "made the app quit", appHasKeys: { false })
        // No report at all is fine: the check has already said that the app quit.
        _ = XCTWaiter().wait(for: [reported], timeout: 60)
    }

    /// A first text that never shows is put down to iOS only when iOS had the keys (#797), and never to the app (#802). On a Duo
    /// iOS's earns another go.
    func testAFirstTextThatNeverShowsSaysWhoHadTheKeys() {
        for appHasKeys in [false, true] {
            both("typing", ["-loses", "everything"], builds: [true]) { _, feel in
                let result = feel.typingSurvives(in: "typing.field", appHasKeys: { appHasKeys })
                XCTAssertTrue(result.detections.isEmpty && result.summary.contains("never showed what was typed"), result.text)
                XCTAssertEqual(result.text.contains("iOS kept the keys"), !appHasKeys, result.text)
                return (result, nil)
            }
        }
    }

    /// A field that can't be tapped ends the check with an answer, whoever has the keys. Tapping it stopped the whole test, so a
    /// go that iOS spoiled was never tried again (#860).
    func testAFieldOutOfReachIsAnAnswer() {
        for (loses, iOSHasThem) in [("reach", true), ("reach", false), ("cover", true), ("cover", false), ("away", true)] {
            both("typing", ["-loses", loses], builds: [true]) { _, feel in
                let result = feel.typingSurvives(in: "typing.field", appHasKeys: { !iOSHasThem })
                XCTAssertEqual(result.detections.isEmpty, iOSHasThem, result.text)
                XCTAssertTrue(result.text.contains(iOSHasThem ? "iOS kept the keys" : "lost the caret"), result.text)
                if iOSHasThem { XCTAssertTrue(result.text.contains("couldn't be tapped"), "\(loses):\n\(result.text)") }
                XCTAssertEqual(result.measures["shapes"], 1, "\(loses):\n\(result.text)")
                return (result, nil)
            }
        }
    }

    /// A field that only needs scrolling to is still tried again after iOS had the keys (#860).
    func testAFieldBelowTheFoldIsScrolledTo() {
        both("typing", ["-loses", "sight"], builds: [true]) { _, feel in
            let result = feel.typingSurvives(in: "typing.field", appHasKeys: { false })
            XCTAssertGreaterThan(result.measures["shapes"] ?? 0, 1, result.text)
            return (result, nil)
        }
    }

    private func typingLoses(_ loses: String, _ said: String, appHasKeys: (() -> Bool?)? = nil) {
        both("typing", ["-loses", loses], builds: [true]) { app, feel in
            let result = feel.typingSurvives(in: "typing.field", appHasKeys: appHasKeys)
            XCTAssertTrue(result.detections.contains { $0.what.contains(said) }, "\(loses):\n\(result.text)")
            return (result, nil)
        }
    }

    /// A jump lands on its own, on time: the bug's Contents jump waits for the next tap on the page; the fixed one lands.
    func testAJumpLandsOnItsOwn() {
        both("jump") { app, feel in
            let contents = app.buttons["jump.contents"]
            _ = contents.waitForExistence(timeout: 10)
            // Timed from when the app has the tap: a loaded simulator held one for 16 s while the app answered every
            // read of its screen, then handed it over with the check's second tap (#428).
            let result = feel.landsOnItsOwn(named: "the jump from Contents to page 30") {
                contents.tap()
                let tapped = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'tapped'"), object: contents)
                XCTAssertEqual(XCTWaiter().wait(for: [tapped], timeout: 60), .completed, "the tap on Contents never reached the app")
            } landed: {
                app.staticTexts["Page 30"].exists
            }
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("landed only after a tap") }, result.text)
            }
            return (result, nil)
        }
    }

    /// What you asked for lands in clear view: the bug's search hit lands under the "Back to where you were" pill; the
    /// fixed one near the top.
    func testWhatYouAskedForLandsInClearView() {
        both("hit") { app, feel in
            let search = app.buttons["hit.result"]
            _ = search.waitForExistence(timeout: 10)
            let result = feel.landsInClearView("hit.target", chrome: ["hit.back"], over: "hit.page") { search.tap() }
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("landed under") }, result.text)
            }
            return (result, nil)
        }
    }

    /// A notice gets out of the way: the bug's notice stays over the first line; the fixed page makes room for it.
    func testANoticeGetsOutOfTheWay() {
        both("notice") { app, feel in
            _ = app.descendants(matching: .any)["notice.banner"].waitForExistence(timeout: 10)
            let result = feel.noticeGivesWay("notice.banner", within: "notice.page", after: 3)
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("still covers") }, result.text)
            } else {
                let undone = feel.noticeGivesWay("notice.banner", within: "notice.page",
                                                 then: .sheetDismissed("a sheet", sheet: "no such sheet") { _ in })
                XCTAssertTrue(!undone.passed && undone.detections.isEmpty, "a step that didn't happen says nothing about the notice: \(undone.text)")
            }
            return (result, nil)
        }
    }

    /// Every target is big enough to hit: the bug's close button is its 14 pt glyph; the fixed one is 44 pt.
    func testEveryTargetIsBigEnoughToHit() {
        both("targets") { app, feel in
            _ = app.buttons["targets.close"].waitForExistence(timeout: 10)
            let result = feel.targetsBigEnough()
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("\"targets.close\" is 14×14 pt") }, result.text)
            }
            return (result, nil)
        }
    }

    /// Words are for people: the bug shows a canceled load's error by its own name.
    func testWordsAreForPeople() {
        both("words") { app, feel in
            _ = app.staticTexts["words.title"].waitForExistence(timeout: 10)
            let result = feel.wordsAreForPeople()
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("shows an error's own name") }, result.text)
            }
            return (result, nil)
        }
    }

    /// A link that goes nowhere is named without a tap: the bug's address is a placeholder nothing filled in (#525).
    func testALinkThatGoesNowhereIsNamed() {
        both("links") { app, feel in
            _ = app.staticTexts["links.title"].waitForExistence(timeout: 10)
            let result = feel.wordsAreForPeople()
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("the link \"How we handle your data\" goes nowhere") }, result.text)
            }
            return (result, nil)
        }
    }

    /// Words keep a margin from the sides: the bug's article has no side padding; a row of tags scrolls off in both.
    func testWordsKeepAMarginFromTheSides() {
        both("margins") { app, feel in
            _ = app.staticTexts["margins.title"].waitForExistence(timeout: 10)
            let result = feel.wordsKeepMargin()
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("\"margins.title\" is 0 pt from the left side") }, result.text)
            }
            return (result, nil)
        }
    }

    /// One look runs every still-screen check, so each page's bug fails its own check in it, and the panel form judges only
    /// the panel.
    func testOneLookCatchesEveryStillScreenBug() {
        for (page, sign, check) in [("margins", "margins.title", FeelCheck.wordsKeepMargin), ("words", "words.title", .wordsAreForPeople),
                                    ("clear", "clear.heading", .clearOfChrome)] {
            both(page) { app, feel in
                _ = app.staticTexts[sign].waitForExistence(timeout: 10)
                let results = feel.look()
                XCTAssertEqual(results.count, 6)
                return (results.first { $0.check == check.name } ?? results[0], nil)
            }
        }
        both("panel") { app, feel in
            _ = app.staticTexts["panel.heading"].waitForExistence(timeout: 10)
            let results = feel.look(on: "panel")
            for result in results { XCTAssertFalse(result.text.contains("of the page behind the panel"), result.text) }
            if !isBugBuild(app) {
                // What opens is judged over the whole screen, so that check needs no panel.
                let missing = feel.look(on: "no such panel").filter { $0.check != FeelCheck.nothingOpensUnasked.name }
                XCTAssertFalse(missing.isEmpty)
                for result in missing { XCTAssertFalse(result.passed, result.text) }
            }
            return (results[0], nil)
        }
    }

    /// Content keeps clear of the chrome, which the check finds itself: the bug's + floats over the heading.
    func testContentKeepsClearOfTheChrome() {
        both("clear") { app, feel in
            _ = app.staticTexts["clear.heading"].waitForExistence(timeout: 10)
            let result = feel.clearOfChrome()
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("\"clear.heading\" is under the floating control \"clear.add\"") }, result.text)
            }
            return (result, nil)
        }
    }

    /// The field you're typing in is all above the keyboard (#765): the bug's box runs on under it.
    func testTheFieldYouTypeInIsAboveTheKeyboard() {
        both("covered") { app, feel in
            _ = app.staticTexts["covered.heading"].waitForExistence(timeout: 10)
            app.textFields.firstMatch.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "the keyboard is not up")
            // The keyboard's arrival and the scroll after it.
            Thread.sleep(forTimeInterval: 2)
            let result = feel.clearOfChrome()
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("under the keyboard") }, result.text)
            }
            return (result, nil)
        }
    }

    /// A field that says nothing is judged by its own frame, on a page that doesn't scroll too: a covered one fails and a
    /// composer pinned over the keys passes. Ignoring a button in a field's box doesn't leave the field out.
    func testAFieldThatSaysNothingIsJudgedByItsFrame() {
        for (kind, bug) in [("fixed", true), ("search", true), ("composer", false), ("button", true)] {
            both("covered", ["-kind", kind], builds: [bug]) { app, feel in
                _ = app.staticTexts["covered.heading"].waitForExistence(timeout: 10)
                (kind == "search" ? app.searchFields : app.textFields).firstMatch.tap()
                XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "\(kind): the keyboard is not up")
                Thread.sleep(forTimeInterval: 2)
                let result = feel.clearOfChrome(ignoring: kind == "button" ? ["covered.clear"] : [])
                if bug { XCTAssertTrue(result.detections.contains { !$0.unchecked && $0.what.contains("under the keyboard") }, "\(kind): \(result.text)") }
                return (result, nil)
            }
        }
    }

    /// Text that runs on under the keys can't be judged, because nothing says which line you're on: neither a pass nor a
    /// fault. The app draws it, since iOS gives a `UITextView` or `TextEditor` a frame that ends at the keys (iOS 26.5).
    func testWhatCannotBePlacedAgainstTheKeyboardIsNotPassed() {
        both("covered", ["-kind", "drawn"], builds: [true]) { app, feel in
            XCTAssertTrue(app.staticTexts["covered.heading"].waitForExistence(timeout: 20), "no page")
            // It fills the page under its heading.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "the keyboard is not up")
            Thread.sleep(forTimeInterval: 2)
            let result = feel.clearOfChrome()
            XCTAssertTrue(result.findings.contains { $0.unchecked && $0.what.contains("doesn't say which line you're on") }, result.text)
            XCTAssertFalse(result.detections.contains { !$0.unchecked && $0.what.contains("typing in") }, result.text)
            return (result, nil)
        }
    }

    /// No loose letters in a bar: the bug's bar is in two pieces, and the page's letters show between them.
    func testNoLooseLettersInABar() {
        both("bar") { app, feel in
            XCTAssertTrue(app.buttons["bar.search"].waitForExistence(timeout: 10))
            let result = feel.noLooseLetters(between: ["bar.contents", "bar.search"])
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("between \"bar.contents\" and \"bar.search\"") }, result.text)
            } else {
                XCTAssertFalse(feel.noLooseLetters(between: ["no such bar"]).passed, "a bar that isn't up is never a pass")
                let byLabel = feel.noLooseLetters(between: ["Contents", "Search"])
                XCTAssertTrue(byLabel.passed, "pieces with identifiers are found by their labels too: \(byLabel.text)")
            }
            return (result, nil)
        }
    }

    /// A panel that covers the page is judged for what is on it, and the page behind it is not. The bug's Done floats over
    /// the panel's own heading, and its name is cut short. Unnamed, the panel reads as buttons over the page, and a panel
    /// that isn't there is never a pass.
    func testAPanelIsJudgedAndNotThePageBehindIt() {
        both("panel") { app, feel in
            _ = app.staticTexts["panel.heading"].waitForExistence(timeout: 10)
            let result = feel.clearOfChrome(on: "panel")
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("\"panel.heading\" is under the floating control \"panel.done\"") }, result.text)
            } else {
                XCTAssertFalse(feel.clearOfChrome().passed, "the page behind the panel should be judged when no panel is named")
                let missing = feel.clearOfChrome(on: "no such panel")
                XCTAssertFalse(missing.passed, missing.text)
                XCTAssertTrue(missing.text.contains("\"no such panel\" was not on screen"), missing.text)
            }
            XCTAssertFalse(result.text.contains("of the page behind the panel"), result.text)
            return (result, nil)
        }
        both("panel") { app, feel in
            _ = app.staticTexts["panel.heading"].waitForExistence(timeout: 10)
            let result = feel.wordsAreWhole(on: "panel")
            if isBugBuild(app) {
                XCTAssertEqual(result.detections.count, 1, result.text)
                XCTAssertTrue(result.detections.first?.what.contains("\"panel.name\" is cut short") == true, result.text)
            } else {
                XCTAssertFalse(feel.wordsAreWhole().passed, "the page behind the panel should be judged when no panel is named")
                XCTAssertFalse(feel.wordsAreWhole(on: "no such panel").passed)
            }
            return (result, nil)
        }
    }

    /// Words are whole: the bug's name ends in an ellipsis; "Warming up…" has its own in both.
    func testWordsAreWhole() {
        both("whole") { app, feel in
            _ = app.staticTexts["whole.name"].waitForExistence(timeout: 10)
            let result = feel.wordsAreWhole()
            if isBugBuild(app) {
                XCTAssertEqual(result.detections.count, 1, result.text)
                XCTAssertTrue(result.detections.first?.what.contains("\"whole.name\" is cut short") == true, result.text)
            } else {
                // On its side the words are read too, not reported as a picture with nothing to read.
                let wide = feel.wordsAreWhole(poses: [.landscape])
                XCTAssertTrue(wide.passed, wide.text)
            }
            return (result, nil)
        }
    }

    /// Rows keep one rhythm: the bug's wrapped row fills its minimum height. The page has a toolbar that claims the whole
    /// screen and draws nothing, which must not hide the rows from the check.
    func testRowsKeepOneRhythm() {
        both("rows") { app, feel in
            _ = app.staticTexts["Lemons"].waitForExistence(timeout: 10)
            XCTAssertEqual(app.toolbars.firstMatch.frame, app.windows.firstMatch.frame, "the toolbar claims the whole screen")
            let result = feel.rowsKeepRhythm()
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("Flat-leaf parsley") }, result.text)
            }
            return (result, nil)
        }
    }

    /// What you send shows: the bug gives the message its room and draws nothing in it.
    func testWhatYouSendShows() {
        both("sent") { app, feel in
            let send = app.buttons["sent.send"]
            _ = send.waitForExistence(timeout: 10)
            send.tap()
            let result = feel.sentWordsShow("Train is late again", within: 3)
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("nothing is drawn there") }, result.text)
            }
            return (result, nil)
        }
    }

    /// A long chat with the keyboard up, as Ari used it (2026-12-24): it stays filled as it opens and after a jump, reaches
    /// both sides, nothing floats over the message being read, and the keyboard can be put away.
    func testAChatReadsWellWithTheKeyboardUp() throws {
        let (_, blank) = launch("chat", bug: true, ["-cached", "60", "-blank", "1"])
        let rested = blank.listStaysFilled("Conversation", for: 4)
        blank.record(rested, name: "chat-blank-bug")
        XCTAssertFalse(rested.detections.isEmpty, rested.text)
        for bug in [true, false] {
            let (app, feel) = launch("chat", bug: bug, ["-typing", "1"]), list = "Conversation"
            _ = app.buttons["Close"].waitForExistence(timeout: 10)
            func judge(_ result: FeelResult, _ name: String, catches: Bool) {
                feel.record(result, name: "chat-\(name)-\(bug ? "bug" : "fixed")")
                if bug, catches { XCTAssertFalse(result.detections.isEmpty, result.text) }
                if !bug { XCTAssertTrue(result.passed, result.text) }
            }
            judge(feel.listStaysFilled(list, for: 4), "opens", catches: false)
            let jump = app.buttons["Jump to latest"]
            XCTAssertFalse(jump.exists, "the chat didn't open at its newest message")
            judge(feel.listReachesTheSides(list), "sides", catches: true)
            let box = app.descendants(matching: .any).matching(NSPredicate(format: "(label == 'Message' OR placeholderValue == 'Message') AND elementType IN {49, 52}")).firstMatch
            box.tap()
            try XCTSkipUnless(app.keyboards.firstMatch.waitForExistence(timeout: 10), "no software keyboard on this simulator")
            judge(feel.listStaysFilled(list), "keyboard-up", catches: false)
            if !bug { XCTAssertTrue(app.staticTexts["Chat"].exists, "the chat lost its title") }
            if !bug { XCTAssertFalse(jump.exists, "the keyboard pushed the end of the chat out of view") }
            judge(feel.keyboardHasAWayDown(in: list), "keyboard-down", catches: true)
            // On the messages above the box: lower down is the keyboard, which reads a swipe as a word.
            let page = app.windows.firstMatch, x = box.frame.midX, bottom = box.frame.minY - 20
            func at(_ y: CGFloat) -> XCUICoordinate { page.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)) }
            at(bottom - 90).press(forDuration: 0.02, thenDragTo: at(bottom))
            XCTAssertTrue(jump.waitForExistence(timeout: 5), "scrolled up, the chat offers no way back to the end")
            judge(feel.clearOfChrome(), "reading", catches: true)
            judge(feel.listStaysFilled(list) { jump.tap() }, "jumped", catches: false)
            XCTAssertTrue(jump.waitForNonExistence(timeout: 5), "Jump to latest stopped short of the end")
        }
    }

    /// Each kind of thing that can open by itself, and a quiet launch.
    func testNothingOpensUnasked() {
        // The iOS question comes last: it stays up until it is answered, over whatever launches next.
        for kind in ["sheet", "uikit", "cover", "alert", "dialog", "popover", "card", "permission"] {
            both("unasked", ["-kind", kind], builds: [true]) { _, feel in (feel.nothingOpensUnasked(), nil) }
        }
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons.firstMatch
        if question.exists { question.tap() }
        both("unasked", builds: [false]) { _, feel in (feel.nothingOpensUnasked(), nil) }
    }

    /// One look at a screen also catches what opens over it meanwhile, on a page and over something the test opened itself.
    func testOneLookCatchesWhatOpensMeanwhile() {
        for (kind, asked) in [("sheet", ""), ("alert", ""), ("uikit", "sheet"), ("loading", "sheet"), ("cover", "sheet"), ("uikit", "cover")] {
            let (app, quiet) = launch("unasked", bug: true, ["-kind", kind, "-held", "1", "-asks", asked])
            defer { app.terminate() }
            let name = "\(kind) over \(asked.isEmpty ? "the page" : "a \(asked)")"
            XCTAssertTrue(app.buttons["unasked.ask"].waitForExistence(timeout: 10))
            func looked(_ feel: OuroFeel) -> FeelResult? {
                let result = feel.look().first { $0.check == FeelCheck.nothingOpensUnasked.name }
                if result == nil { XCTFail("\(name): look() didn't check it") }
                return result
            }
            // The fixture opens, and the second time closes, its sheet between the look's two readings.
            var meanwhile = quiet
            meanwhile.midLook = {
                CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName("bot.ouro.feel.fixture.opens" as CFString), nil, nil, true)
                quiet.pause(2)
            }
            if !asked.isEmpty {
                // Quiet with what was asked for still opening.
                app.buttons["unasked.ask"].tap()
            }
            if let result = looked(quiet) { XCTAssertTrue(result.passed, "\(name), before it opened: \(result.text)") }
            guard let caught = looked(meanwhile) else { continue }
            quiet.record(caught, name: "unasked-look-\(kind)-\(asked)")
            XCTAssertEqual(caught.detections.count, 1, "\(name): \(caught.text)\n\(app.debugDescription)")
            if asked == "cover" {
                XCTAssertTrue(caught.detections.first?.what.contains("You might meet") ?? false, "it names the sheet: \(caught.text)")
                // The cover is the same one when the sheet over it closes.
                let news = app.staticTexts["unasked.news"]
                XCTAssertTrue(news.exists, "the sheet closed before the look")
                guard let closed = looked(meanwhile) else { continue }
                XCTAssertFalse(news.exists, "the sheet never closed")
                XCTAssertTrue(app.staticTexts["unasked.cover"].exists, "the cover closed too")
                XCTAssertTrue(closed.passed, "\(name), closing: \(closed.text)\n\(app.debugDescription)")
            }
        }
    }

    /// A page opens on whole lines, and one look at it checks that. A row half seen, and a line cut on a page with plenty
    /// more below, say there is more, so they pass. So does a page on a sheet that
    /// isn't at its full height, which moves before its page does.
    func testAPageOpensOnWholeLines() {
        opens()
        for kind in ["row", "more", "lazy", "sheet", "grows"] { opens(["-kind", kind], builds: [false]) }
    }

    /// The same on a phone on its side, where a drag beside the camera moves nothing (#562).
    func testAPageOnItsSideOpensOnWholeLines() {
        defer { XCUIDevice.shared.orientation = .portrait }
        for side in [UIDeviceOrientation.landscapeLeft, .landscapeRight] { opens(on: side) }
        opens(["-kind", "more"], builds: [false], on: .landscapeLeft)
    }

    /// On a phone on its side, a page is still saved to its end.
    func testAPageOnItsSideIsScrolledToItsEnd() {
        defer { XCUIDevice.shared.orientation = .portrait }
        let (app, feel) = launch("side", bug: false)
        defer { app.terminate() }
        turn(app, to: .landscapeLeft)
        XCTAssertFalse(app.staticTexts["Line 1, read to the end"].exists, "it had read the page to its end before saving it")
        feel.expect(feel.savePage("Lines"))
        XCTAssertTrue(app.staticTexts["Line 1, read to the end"].exists, "it read the page to its end")
    }

    private func turn(_ app: XCUIApplication, to side: UIDeviceOrientation) {
        XCUIDevice.shared.orientation = side
        let wide = expectation(for: NSPredicate { _, _ in app.frame.width > app.frame.height }, evaluatedWith: nil)
        wait(for: [wide], timeout: 10)
    }

    private func opens(_ extra: [String] = [], builds: [Bool] = [true, false], on side: UIDeviceOrientation? = nil) {
        both("opens", extra, builds: builds) { app, feel in
            XCTAssertTrue(app.buttons["opens.send"].waitForExistence(timeout: 10))
            if let side { turn(app, to: side) }
            let title = app.staticTexts["opens.title"], place = title.frame.minY
            let result = feel.look().first { $0.check == FeelCheck.opensOnWholeLines.name }
            XCTAssertEqual(title.frame.minY, place, accuracy: 1, "a page it pulled up is put back")
            XCTAssertEqual(result?.measures["pages"], 1, "the page was not judged: \(result?.text ?? "look() didn't check it")")
            return (result ?? feel.opensOnWholeLines(), nil)
        }
    }

    /// An app says only what it knows: a "no" the answer takes back, and a list called empty before it loaded.
    func testAnAppSaysOnlyWhatItKnows() {
        for (kind, builds) in [("no", [true, false]), ("nothing", [true])] {
            both("known", ["-kind", kind], builds: builds) { app, feel in
                XCTAssertTrue(app.staticTexts["Studio"].waitForExistence(timeout: 10))
                let result = feel.saysOnlyWhatItKnows(when: "a remembered Mac") {
                    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName("bot.ouro.feel.fixture.answers" as CFString), nil, nil, true)
                    return app.buttons["known.control"].waitForExistence(timeout: 10)
                }
                XCTAssertEqual(result.detections.count, isBugBuild(app) ? 1 : 0, result.text)
                return (result, nil)
            }
        }
    }

    /// A page stays until you close it, when an answer is picked on it.
    func testAPageStaysOpen() {
        both("stays") { app, feel in
            app.buttons["stays.open"].tap()
            return (feel.staysOpen(afterPicking: app.buttons["stays.Smooth"], with: app.buttons["stays.done"]), nil)
        }
    }

    private nonisolated static func saysItClosed(_ finding: FeelFinding) -> Bool {
        finding.what.contains("it closed again") || finding.what.contains("made the app close")
    }

    /// XCTest fails a test whose app crashed, beside what the check says. A build that should pass and crashes still fails:
    /// the check sees the app close.
    private func expectTheAppToStop() {
        let crashes = XCTExpectedFailure.Options()
        crashes.isStrict = false
        crashes.issueMatcher = { $0.compactDescription.contains("bot.ouro.feel.fixture crashed") }
        XCTExpectFailure("the bug builds stop", options: crashes)
    }

    private func tapped(_ kind: String? = nil, leave: ((XCUIApplication) -> Void)? = nil, bug: Bool, _ judge: (FeelResult) -> Void = { _ in }) {
        both("tapped", kind.map { ["-kind", $0] } ?? [], builds: [bug]) { app, feel in
            let result = feel.notificationOpens(in: "bot.ouro.feel.fixture", payload: ["message": "Dinner?"],
                                                landing: app.staticTexts["tapped.message"]) { leave?(app) }
            judge(result)
            return (result, nil)
        }
    }

    /// A tapped notification that loses its message or stops the app, and one that opens it.
    func testATappedNotificationOpensWhatItIsAbout() {
        buildsToJudge = 4
        expectTheAppToStop()
        tapped("lost", bug: true) { XCTAssertEqual($0.detections.filter { $0.what.contains("never showed") }.count, 2, $0.text) }
        tapped("crash", bug: true) { XCTAssertEqual($0.detections.filter(Self.saysItClosed).count, 2, $0.text) }
        tapped(bug: false)
        // An app that opens where you left it is on the message again after the first tap.
        tapped("remembers", leave: { $0.navigationBars.buttons.firstMatch.tap() }, bug: false)
    }

    /// iOS 27 stops the app by itself for a delegate method that is `async`; before it that form opens as it should. The app
    /// really crashes, which XCTest reports beside what the check says, so it has a test of its own.
    func testATappedNotificationThatIOSClosesTheAppForIsCaught() throws {
        guard #available(iOS 27, *) else { throw XCTSkip("iOS closes the app from iOS 27") }
        buildsToJudge = 1
        expectTheAppToStop()
        tapped("async", bug: true) { XCTAssertFalse($0.detections.isEmpty, $0.text) }
    }

    /// An app that closes while the check still looks, that closes for one of the two taps, or that is gone before its tap is
    /// told as that, and never fails the test another way.
    func testAnAppThatClosesAroundATapIsToldAsThat() {
        buildsToJudge = 4
        expectTheAppToStop()
        for (kind, closed, unchecked) in [("late", 2, 0), ("brief", 2, 0), ("woken", 1, 0), ("quits", 0, 1)] {
            tapped(kind, bug: true) { result in
                XCTAssertEqual(result.detections.filter(Self.saysItClosed).count, closed, "\(kind): \(result.text)")
                XCTAssertEqual(result.detections.count, closed, "\(kind): \(result.text)")
                XCTAssertEqual(result.findings.filter(\.unchecked).count, unchecked, "\(kind): \(result.text)")
                // Both were in front for a while, however long the tap took to come back.
                if closed == 2 { XCTAssertTrue(result.detections.allSatisfy { $0.what.contains("it closed again") }, "\(kind): \(result.text)") }
                if closed < 2 { XCTAssertTrue(result.findings.contains { $0.what.contains("in the background") }, "\(kind): \(result.text)") }
            }
        }
    }

    /// A message that is there twice can't be read, which is never told as one that didn't show.
    func testAMessageThatCannotBeReadIsNotCalledMissing() {
        buildsToJudge = 1
        tapped("twice", bug: true) { result in
            XCTAssertTrue(result.detections.isEmpty, result.text)
            XCTAssertEqual(result.findings.filter { $0.unchecked && $0.what.localizedCaseInsensitiveContains("multiple") }.count, 2, result.text)
        }
    }

    /// A sheet sits even, and one look at a screen with a sheet open checks it.
    func testASheetSitsEven() {
        both("sides") { app, feel in
            XCTAssertEqual(feel.look().count, 6, "with nothing open there is no sheet to judge")
            app.buttons["sides.open"].tap()
            XCTAssertTrue(app.buttons["sides.save"].waitForExistence(timeout: 10))
            let result = feel.look().last ?? feel.sheetSitsEven()
            XCTAssertEqual(result.check, FeelCheck.sheetSitsEven.name)
            XCTAssertNotNil(result.measures["right"], "the sheet's sides were not judged: \(result.text)")
            return (result, nil)
        }
    }

    /// A sheet shows a way out: a Close button or a grabber. A full-screen cover is not judged.
    func testASheetShowsAWayOut() {
        func opened(_ app: XCUIApplication) {
            app.buttons["wayout.open"].tap()
            XCTAssertTrue(app.buttons["wayout.send"].waitForExistence(timeout: 10))
        }
        for way in ["close", "grabber"] {
            both("wayout", ["-way", way]) { app, feel in
                opened(app)
                let result = feel.look().first { $0.check == FeelCheck.sheetShowsAWayOut.name }
                XCTAssertNotNil(result, "look() judges an open sheet's way out:\n\(app.debugDescription)")
                return (result ?? feel.sheetShowsAWayOut(), nil)
            }
        }
        let (app, feel) = launch("wayout", bug: false, ["-way", "cover"])
        opened(app)
        XCTAssertEqual(feel.look().count, 6, "a cover is no sheet, so neither sheet check judges it:\n\(app.debugDescription)")
    }

    /// A row that comes for a moment as a tap goes through moves everything under it down and back (#631).
    func testNothingJumpsAndComesBack() {
        for page in ["brief", "brief-springs", "brief-covers", "brief-covers-plain", "brief-covers-uikit"] {
            both(page) { app, feel in
                let send = app.buttons["brief.send"]
                XCTAssertTrue(send.waitForExistence(timeout: 30))
                let result = feel.nothingJumpsAndComesBack { send.tap() }
                XCTAssertTrue(result.passed || !result.detections.isEmpty, "it judged the page:\n\(result.text)")
                return (result, nil)
            }
        }
        for page in ["brief-behind", "brief-behind-kept", "brief-behind-plain", "brief-behind-uikit", "brief-asks", "brief-asks-near"] {
            let (app, feel) = launch(page, bug: true)
            XCTAssertTrue(app.buttons["brief.send"].waitForExistence(timeout: 30))
            let result = feel.nothingJumpsAndComesBack { app.buttons["brief.send"].tap() }
            XCTAssertTrue(result.passed, "\(page): nobody sees anything jump:\n\(result.text)")
        }
        for page in ["brief-words", "brief-words-emptied", "brief-words-reused"] {
            let (app, feel) = launch(page, bug: true)
            XCTAssertTrue(app.buttons["brief.send"].waitForExistence(timeout: 30))
            let result = feel.nothingJumpsAndComesBack { app.buttons["brief.send"].tap() }
            XCTAssertTrue(!result.passed && result.detections.isEmpty, "\(page): the words it was opened for have gone:\n\(result.text)")
        }
    }

    /// A picture that is another one in the next frame (#819), however it's drawn, turned by itself and by a tap.
    func testOnePictureMovesOnToTheNext() {
        for page in ["picture", "picture-canvas", "picture-uikit"] {
            both(page) { app, plain in
                var feel = plain
                feel.keepsEveryFilm = isBugBuild(app)
                XCTAssertTrue(app.buttons["Next"].waitForExistence(timeout: 30))
                let turned = feel.picturesMoveOn()
                if isBugBuild(app) { XCTAssertTrue(turned.detections.contains { $0.what.contains("picture") && $0.what.contains("hard cut") }, turned.text) } else { feel.expect(turned) }
                // One on and one back, though this wheel tells VoiceOver no value.
                XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Kind 0'")).firstMatch.exists, "it was left as it was found")
                // The keyboard's own window stays when it goes, over the whole app.
                app.textFields["Words"].tap()
                XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "the keyboard was up")
                app.textFields["Words"].typeText("hello\n")
                // Next drops as the keyboard goes, and a tap aimed before that lands above it.
                XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "the keyboard is still up")
                let tapped = feel.picturesMoveOn(takes: 3) { app.buttons["Next"].tap() }
                let now = "Kind \(Int(tapped.measures["takes"] ?? 0) % 3)"
                XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", now)).firstMatch.exists, "every tap changed the picture, so it's \(now)")
                // Caught for what it is, not because it could not be checked.
                if isBugBuild(app) { XCTAssertFalse(tapped.detections.isEmpty, tapped.text) }
                print("[picture-cadence] \(page) \(turned.measures) \(tapped.measures)")
                return (tapped, nil)
            }
        }
    }

    /// A film that begins with the keyboard up, which then goes: the page sits lower after, and it's still the same page (#905).
    func testAPictureThatCutsAsTheKeyboardGoesIsNeverSilent() {
        let (app, plain) = launch("picture-uikit", bug: true)
        var feel = plain
        feel.keepsEveryFilm = true
        let words = app.textFields["Words"]
        XCTAssertTrue(words.waitForExistence(timeout: 30))
        words.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "the keyboard was up")
        let result = feel.picturesMoveOn {
            words.typeText("\n")
            app.buttons["Next"].tap()
        }
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Kind 1'")).firstMatch.exists, "the tap changed the picture")
        XCTAssertTrue(result.text.contains("could not tell") || !result.detections.isEmpty, result.text)
    }

    /// A wheel already at its end can only be turned back, and is put there again.
    func testAWheelAtItsEndIsTurnedToo() {
        both("picture-end") { app, feel in
            let end = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Kind 2'")).firstMatch
            XCTAssertTrue(end.waitForExistence(timeout: 30))
            let turned = feel.picturesMoveOn()
            if isBugBuild(app) { XCTAssertTrue(turned.detections.contains { $0.what.contains("hard cut") }, turned.text) }
            XCTAssertTrue(end.exists, "it was left as it was found")
            return (turned, nil)
        }
    }

    /// What is right at once, or moves by itself, is nobody's hard cut.
    func testWhatIsRightAtOnceIsNoHardCut() {
        let (app, feel) = launch("picture-fine", bug: false)
        XCTAssertTrue(app.buttons["Photo"].waitForExistence(timeout: 30))
        feel.expect(feel.picturesMoveOn())
        for name in ["Photo", "card.1", "Slide", "Count", "Dark", "Dark", "Two", "One", "Sheet"] {
            let result = feel.picturesMoveOn { app.buttons[name].firstMatch.tap() }
            feel.record(result, name: "picture-fine-\(name)")
            XCTAssertTrue(result.passed, "\(name): \(result.text)")
        }
        app.swipeDown(velocity: .fast)
        let typed = feel.picturesMoveOn { app.textFields["Words"].tap(); app.textFields["Words"].typeText("hello") }
        XCTAssertTrue(typed.passed, "typing: \(typed.text)")
    }

    /// The clock and battery stay readable while rows of both colours pass behind the app's own frame.
    func testTheClockStaysReadable() {
        for bug in [true, false] {
            let (app, feel) = launch("clock", bug: bug)
            _ = app.staticTexts["Row 0"].waitForExistence(timeout: 10)
            let result = feel.clockStaysReadable(swipes: 6)
            feel.record(result, name: "clock-\(bug ? "bug" : "fixed")")
            if bug { XCTAssertFalse(result.detections.isEmpty, result.text) } else { XCTAssertTrue(result.passed, result.text) }
        }
    }

    /// An app that never comes to rest makes XCUITest's 60 s waits before and after the drag run out. A readable clock
    /// still passes, and one that can't be read only while the finger drags is still found (#568).
    func testTheClockIsReadInAnAppThatNeverComesToRest() {
        for bug in [false, true] {
            let (app, feel) = launch("clock", bug: bug, ["-restless", "1"])
            _ = app.staticTexts["Row 0"].waitForExistence(timeout: 10)
            let began = Date(), result = feel.clockStaysReadable(swipes: 0)
            feel.record(result, name: "clock-restless-\(bug ? "bug" : "fixed")")
            XCTAssertGreaterThan(Date().timeIntervalSince(began), 55, "no wait ran out, so this proves nothing")
            if bug { XCTAssertTrue(result.detections.contains { $0.what.contains("while scrolling,") }, result.text) } else { XCTAssertTrue(result.passed, result.text) }
        }
    }

    /// The clock is read over a sheet's list without dragging the sheet shut.
    func testReadingTheClockLeavesASheetOpen() {
        let (app, feel) = launch("clock-sheet", bug: false)
        XCTAssertTrue(app.staticTexts["Chapter 0"].waitForExistence(timeout: 10))
        let result = feel.clockStaysReadable()
        XCTAssertTrue(result.passed, result.text)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Chapter '")).firstMatch.exists, "the check closed the sheet")
    }

    /// The screen shows only the before, the after or a veil, at a jump judged from screenshots: the bug shows another
    /// page on the way; the fixed jump shows a plain veil, then the target.
    func testTheScreenShowsOnlyTheBeforeTheAfterOrAVeilAtAJump() {
        both(screens: "landing") { app, feel in
            let jump = app.buttons["landing.jump"]
            _ = jump.waitForExistence(timeout: 10)
            // At least 4 s: the page lands 1.5 s after Jump, and a loaded runner can take the tap late.
            let film = feel.screenFilm(cover: true, atLeast: 4) { jump.tap() }
            let result = feel.beforeAfterOrVeil(film)
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("neither the before, the after nor a veil") }, result.text)
            }
            return (result, film)
        }
    }

    /// The same through a turn, whose pictures change shape: the bug's page is drawn squeezed for 3 s after it; the
    /// fixed page re-lays out with the turn.
    func testTheScreenShowsOnlyTheBeforeTheAfterOrAVeilThroughATurn() {
        both(screens: "turn-film") { app, feel in
            _ = app.wait(for: .runningForeground, timeout: 10)
            RunLoop.current.run(until: Date().addingTimeInterval(1))
            let film = feel.screenFilm(cover: true, atLeast: 5) { XCUIDevice.shared.orientation = .landscapeLeft }
            // Judged before turning back: its later picture must be of the landscape after.
            let result = feel.beforeAfterOrVeil(film)
            XCUIDevice.shared.orientation = .portrait
            if isBugBuild(app) {
                XCTAssertTrue(result.detections.contains { $0.what.contains("neither the before, the after nor a veil") }, result.text)
            }
            return (result, film)
        }
    }

    /// Every tab is saved from its top to its end, and an app with no tab bar says so rather than passing with nothing.
    func testSavingEveryPageLeavesNoneOut() {
        let (app, feel) = launch("push", bug: false)
        let result = feel.expect(feel.savePages())
        XCTAssertEqual(result.measures["pages"], 2)
        XCTAssertTrue(app.tabBars.buttons.element(boundBy: 1).isSelected, "it went through the tabs")
        app.terminate()
        let (_, none) = launch("keyboard", bug: false)
        XCTAssertFalse(none.record(none.savePages(), name: "no-tab-bar").passed)
        XCTAssertTrue(none.expect(none.savePage("Keyboard")).passed)
    }

    /// A Search tab's button leaves the bar when the tab turns into its field (#620). It starts there with the keyboard up, so
    /// the other tabs must come back before they can be saved, and then saves Search again.
    func testSavingEveryPageSavesASearchTabThatBecomesItsField() throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("a Search tab becomes its field from iOS 26") }
        let (app, feel) = launch("search-tab", bug: false)
        app.tabBars.buttons["Search"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        let result = feel.expect(feel.savePages())
        XCTAssertEqual(result.measures["pages"], 3)
        XCTAssertTrue(app.searchFields.firstMatch.exists, "it ended on the Search tab")
        XCTAssertTrue(app.staticTexts["Found 1, read to the end"].exists, "it read Search to its end")
    }

    /// Each drag on a page at its end shrank the tabs or brought them back, so Spoonjoy's pages never ended (#578). A page
    /// saved on its own leaves every tab there, for savePages() to count.
    func testSavingPagesEndsUnderATabBarThatShrinks() throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("a tab bar shrinks from iOS 26") }
        let (app, feel) = launch("shrinking-tabs", bug: false)
        feel.expect(feel.savePage("Short on its own"))
        XCTAssertEqual(app.tabBars.buttons.count, 3, "it left the tabs shrunk")
        XCTAssertEqual(feel.expect(feel.savePages()).measures["pages"], 3)
        app.tabBars.buttons["Long"].tap()
        XCTAssertTrue(app.staticTexts["Long 1, read to the end"].waitForExistence(timeout: 5), "it read the long page to its end")
        app.swipeUp()
        expectation(for: NSPredicate(format: "count == 1"), evaluatedWith: app.tabBars.buttons)
        waitForExpectations(timeout: 5)
        XCTAssertEqual(feel.expect(feel.savePages()).measures["pages"], 3, "it counted the tabs while they were shrunk")
    }

    /// Going back to the top of a sheet that was there already dragged Poopalz's send sheet shut (2026-12-25).
    func testSavingASheetLeavesItOpen() {
        let (app, feel) = launch("viewport", bug: false)
        app.buttons["viewport.card"].tap()
        XCTAssertTrue(app.staticTexts["viewport.sheet"].waitForExistence(timeout: 5))
        feel.expect(feel.savePage("Your year"))
        XCTAssertTrue(app.staticTexts["viewport.sheet"].exists, "the sheet is still open")
    }

    /// Not a pass or fail: one `XCTHitchMetric` reading of the fixed motion page, so the result bundle shows what the
    /// simulator reports (a proxy; gate hitches on a device).
    func testHitchMetricReading() throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("XCTHitchMetric needs iOS 26") }
        let (app, feel) = launch("motion", bug: false)
        let advance = FeelClock.darwinNotification("bot.ouro.feel.fixture.tick")
        feel.measureHitches(in: self, iterations: 1) {
            app.buttons["motion.play"].tap()
            _ = feel.film(["motion.card"], steps: 15, tick: 0.1, clock: "motion.clock", advance: advance)
        }
    }
}
