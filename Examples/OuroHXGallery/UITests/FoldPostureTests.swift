#if DEBUG
@testable import OuroFeel
#else
import OuroFeel
#endif
import OuroFeelCore
import OuroHX
import OuroHXTesting
import XCTest

/// The fold postures on a real iPhone Duo simulator, its hinge moved by Device Hub. Only Xcode 27.1 or later has the
/// Duo, and only Device Hub can fold it, so this runs where both are: boot a Duo, open Device Hub, run
/// `swift run ouro-devicehub serve "$DIR"` and pass `TEST_RUNNER_OURO_DUO_POSTURE_DIR="$DIR"` to
/// `xcodebuild test -only-testing:OuroHXGalleryUITests/FoldPostureTests`. Without the directory it skips, so the
/// gallery's shards (Xcode 26, no Duo) never run it. Folding.md says what each component does:
///
/// - **Sheet.** Held as a tabletop, it rests on the lower half, below the fold, even when it asks for full height. In
///   a book it rests on one page, never across the fold.
/// - **Item and card.** No posture of their own: placed in one pane, they lay out in its width. In a book's leading
///   page every control stays left of the fold, and the page passes the accessibility audit and VoiceOver's checks.
/// - **Keyboard.** It changes no posture: not coming, not going, and not across a turn made while it is up.
///
/// One test, in order, because the hinge is the simulator's state: open flat (a book), turned a quarter (one tall
/// page) and bent (a tabletop). Device Hub shots of each posture are kept in the request directory's `shots/`.
@MainActor
final class FoldPostureTests: XCTestCase {
    private var hinge: Hinge!

    override func setUp() async throws {
        continueAfterFailure = true
        guard ProcessInfo.processInfo.environment["OURO_DUO_POSTURE_DIR"] != nil else {
            throw XCTSkip("Needs an iPhone Duo and ouro-devicehub serve; CI's Duo job runs it.")
        }
        hinge = Hinge(duo: try OuroDuoHinge())
    }

    override func tearDown() async throws {
        // After a failure nobody knows how the Duo is held, so the next test presses whatever it asks for.
        if (testRun?.totalFailureCount ?? 0) > 0 { Hinge.held = nil }
    }

    /// The Duo's hinge, without the press that asks for the posture an earlier one left: each takes nine seconds, and one
    /// test ends as the next begins (#793).
    @MainActor private struct Hinge {
        static var held: OuroDuoHinge.Posture?
        let duo: OuroDuoHinge

        func set(_ posture: OuroDuoHinge.Posture, file: StaticString = #filePath, line: UInt = #line) throws {
            guard Self.held != posture else { return }
            Self.held = nil
            try duo.set(posture, file: file, line: line)
            Self.held = posture
        }

        func set(_ posture: OuroDuoHinge.Posture, file: StaticString = #filePath, line: UInt = #line, whileMoving look: @escaping () -> Void) throws {
            Self.held = nil
            try duo.set(posture, file: file, line: line, whileMoving: look)
            Self.held = posture
        }

        func rotateRight(file: StaticString = #filePath, line: UInt = #line) throws { try duo.rotateRight(file: file, line: line) }
        func shot(_ name: String, file: StaticString = #filePath, line: UInt = #line) throws { try duo.shot(name, file: file, line: line) }
        func appHasKeys(_ bundleID: String, file: StaticString = #filePath, line: UInt = #line) throws -> Bool {
            try duo.appHasKeys(bundleID, file: file, line: line)
        }
    }

    private func launch(_ page: String, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-page", page, "-scheme", "light", "-foldProbe", "1"] + extra
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        sleep(3)
        return app
    }

    /// The posture the gallery's fold reader gives ("tabletop, fold 371 to 419") and its fold band's two edges.
    private func posture(_ app: XCUIApplication) -> (name: String, from: CGFloat, to: CGFloat) {
        let probe = app.staticTexts["fold.posture"]
        XCTAssertTrue(probe.waitForExistence(timeout: 10), "the gallery shows no fold probe")
        let text = probe.label
        let numbers = text.split(whereSeparator: { !$0.isNumber }).compactMap { Double($0) }.map { CGFloat($0) }
        let name = String(text.prefix { $0 != "," })
        return (name, numbers.first ?? 0, numbers.dropFirst().first ?? 0)
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func sheet(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: OuroSheetMetrics.accessibilityIdentifier).firstMatch
    }

    /// A web page in the app is told where the fold is (`ouroReportsFold(to:)`): the line it draws there lies on the
    /// app's own fold, held wide and flat, then in the same page held tall and bent, then in a page that opens held
    /// that way. It does whether the page runs under the safe area, starts below it or inside the app's own insets, is zoomed, or sits to one
    /// side in a right-to-left app.
    func testAWebPageDrawsItsFoldWhereTheAppsIs() throws {
        try hinge.set(.open)
        for fit in ["cover", "auto", "zoomed", "rtl", "inset"] {
            var app = launch("buttons", ["-webFold", fit])
            var line: XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Page's fold")).firstMatch }
            func check(_ name: String, hinge kind: String) {
                let told = NSPredicate(format: "label == %@", "Page's fold, \(kind)")
                XCTAssertTrue(line.waitForExistence(timeout: 20), "\(fit), \(name): the page drew no fold")
                XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: told, evaluatedWith: line)], timeout: 20), .completed, "\(fit), \(name): the page says \(line.label)")
                let held = posture(app), drawn = name == "book" ? line.frame.midX : line.frame.midY
                print("[web-fold] \(fit), \(name): page's line \(line.frame), app's fold \(held)")
                XCTAssertEqual(held.name, name)
                XCTAssertEqual(drawn, (held.from + held.to) / 2, accuracy: 2, "\(fit), \(name): the page's fold is off the app's")
                guard fit == "inset" else { return }
                // Without its insets the page would pass as `cover` does.
                let corner = app.descendants(matching: .any)["Page's corner"].firstMatch.frame, window = app.windows.firstMatch.frame
                print("[web-fold] \(fit), \(name): page's corner \(corner), window \(window)")
                XCTAssertEqual(corner.minX - window.minX, 60, accuracy: 2, "\(name): the insets didn't move the page across")
                XCTAssertEqual(corner.minY - window.minY, 100, accuracy: 2, "\(name): the insets didn't move the page down")
            }
            check("book", hinge: "fullyOpen")
            try hinge.shot("web-fold-\(fit)-book")
            try hinge.rotateRight()
            try hinge.set(.partiallyOpen)
            check("tabletop", hinge: "partiallyOpen")
            try hinge.shot("web-fold-\(fit)-tabletop")
            app.terminate()
            app = launch("buttons", ["-webFold", fit])
            check("tabletop", hinge: "partiallyOpen")
            app.terminate()
            try hinge.set(.open)
            // Wide again, the other way up: one turn, where going back takes three, at eleven seconds each (#793).
            try hinge.rotateRight()
        }
        // Ten turns so far; two more hold the Duo as it was.
        for _ in 0..<2 { try hinge.rotateRight() }
    }

    /// Ouro HX for web's `useFoldPosture`, `useViewportSize` and `resolveFoldNavPlacement`, at the release upstream-sources.lock.json
    /// names, in a page told the fold by `ouroReportsFold(to:)`. Its rail sits on the right side of the fold in each posture and reaches
    /// the bottom of the screen, also in a page that opens wide and isn't folded: one that listened to `resize` alone fell short there in
    /// some launches (ourostack/ouro-ui#7739), so that one opens three times.
    func testTheWebHookPlacesItsRailAroundTheFold() throws {
        var app = XCUIApplication()
        func reopen() {
            app.terminate()
            app = launch("buttons", ["-webFold", "hook"])
        }
        func check(_ name: String, _ says: String) {
            let rail = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Places, ")).firstMatch
            guard rail.waitForExistence(timeout: 20) else {
                return XCTFail("\(name): no rail. If the page says it isn't built, run npm ci && npm run build in Examples/WebFoldHook, then xcodegen generate.")
            }
            let told = expectation(for: NSPredicate(format: "label == %@", "Places, " + says), evaluatedWith: rail)
            XCTAssertEqual(XCTWaiter.wait(for: [told], timeout: 20), .completed, "\(name): expected \(says), the page says \(rail.label)")
            let at = rail.frame, window = app.windows.firstMatch.frame, held = posture(app)
            print("[web-hook] \(name): \(rail.label) at \(at), app \(held), window \(window)")
            XCTAssertEqual(at.maxY, window.maxY, accuracy: 2, "\(name): the rail doesn't reach the bottom of the screen")
            if says.hasPrefix("book") { XCTAssertLessThanOrEqual(at.maxX, held.from + 1, "\(name): the rail crosses the fold") }
            if says.hasPrefix("tabletop") { XCTAssertGreaterThanOrEqual(at.minY, held.to - 1, "\(name): the rail isn't below the fold") }
        }
        try hinge.set(.open)
        for time in 1...3 {
            reopen()
            check("opened wide, time \(time)", "book rail first")
        }
        try hinge.shot("web-hook-wide")
        try hinge.set(.partiallyOpen)
        check("bent wide", "book rail first")
        try hinge.set(.open)
        try hinge.rotateRight()
        check("open tall", "single rail")
        try hinge.set(.partiallyOpen)
        check("bent tall", "tabletop rail second")
        try hinge.shot("web-hook-bent-tall")
        reopen()
        check("opened while bent tall", "tabletop rail second")
        try hinge.set(.open)
        for _ in 0..<3 { try hinge.rotateRight() }
        try hinge.set(.closed)
        sleep(3)
        app.activate()
        check("closed", "closed rail")
        reopen()
        check("opened while closed", "closed rail")
        try hinge.shot("web-hook-closed")
        app.terminate()
        try hinge.set(.open)
    }

    /// A chat in a sheet's card on one page keeps its last message above the message box as the keyboard comes and goes.
    /// SwiftUI puts the list back where it was a moment after the keyboard comes, which once hid the message.
    func testAChatOnOnePageKeepsItsLastMessage() throws {
        for pose in [OuroDuoHinge.Posture.open, .partiallyOpen] {
            try hinge.set(pose)
            let app = launch("sheet", ["-foldSheet", "chat"])
            let last = app.staticTexts["fold.chat.last"].firstMatch
            let box = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Message Ouro' AND elementType IN {49, 52}")).firstMatch
            XCTAssertTrue(box.waitForExistence(timeout: 10), "\(pose): the chat did not open")
            func check(_ when: String) {
                sleep(2)
                print("[fold-chat] \(pose.rawValue), \(when): last message \(last.frame), message box \(box.frame), window \(app.windows.firstMatch.frame)")
                XCTAssertTrue(last.isHittable && last.frame.maxY <= box.frame.minY, "\(pose), \(when): the last message (\(last.frame)) is not above the message box (\(box.frame))")
                XCTAssertFalse(app.buttons["Jump to latest"].exists, "\(pose), \(when): the chat left its end")
            }
            check("opened")
            box.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "\(pose): no keyboard")
            check("keyboard up")
            try hinge.shot("chat-\(pose.rawValue)-keyboard")
            app.buttons["Hide keyboard"].firstMatch.tap()
            check("keyboard down")
            app.terminate()
        }
    }

    /// The keyboard never changes the posture: not as it comes, not as it goes, not when the Duo is turned with it up.
    /// What it leaves of an open Duo held tall is wider than it is tall, which gave another posture, another layout and
    /// no box (#740).
    func testTheKeyboardNeverChangesThePosture() throws {
        try hinge.set(.open)
        let app = launch("colors", ["-foldTyping", "1"])
        let box = app.textFields["fold.typing.box"].firstMatch, reader = app.staticTexts["fold.typing.posture"].firstMatch
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 10), "no box to type in")
        var turns = 0
        func turn() throws {
            try hinge.rotateRight()
            turns += 1
            sleep(2)
        }
        defer {
            try? hinge.set(.open)
            for _ in 0..<((4 - turns % 4) % 4) { try? hinge.rotateRight() }
        }
        func given() -> String { reader.value as? String ?? "" }
        /// The names of the postures given since `all`.
        func names(since all: String) -> [String] {
            XCTAssertTrue(given().hasPrefix(all), "the reader forgot the postures it gave")
            return given().dropFirst(all.count).split(separator: "|").map { String($0.prefix { $0 != "(" }) }
        }
        var onTheWay: [String: [String]] = [:]
        /// Turns the Duo with no keyboard, and remembers what the reader gives on the way: iOS lays a turn out in
        /// steps, and says where the fold is only after the first.
        func turnsBare(to name: String) throws {
            let all = given()
            try turn()
            onTheWay[name] = names(since: all)
            XCTAssertEqual(onTheWay[name]?.last, name, "turning with no keyboard")
            print("[fold-typing] to \(name), no keyboard: \(onTheWay[name] ?? [])")
        }
        func bringUp(_ when: String) {
            box.tap()
            XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "\(when): no keyboard")
            sleep(2)
        }
        func putAway(_ when: String) {
            app.typeText("\n")
            XCTAssertTrue(keyboard.waitForNonExistence(timeout: 10), "\(when): the keyboard is still up")
            sleep(2)
        }
        /// Brings the keyboard up, types and puts it away. The reader gives no other posture on the way.
        func types(_ letter: String, _ name: String, _ when: String) throws {
            sleep(2)
            let before = reader.label, all = given(), words = box.value as? String
            XCTAssertTrue(before.hasPrefix(name), "\(when): the Duo should read as \(name), not \(before)")
            XCTAssertTrue(all.hasSuffix(before), "\(when): the box says nothing of the postures it was given")
            bringUp(when)
            try hinge.shot("typing-\(when)")
            XCTAssertEqual(reader.label, before, "\(when): the keyboard coming changed the posture")
            XCTAssertTrue(box.exists && keyboard.exists, "\(when): the box or the keyboard went away by itself")
            box.typeText(letter)
            XCTAssertNotEqual(box.value as? String, words, "\(when): nothing was typed")
            XCTAssertTrue((box.value as? String ?? "").localizedCaseInsensitiveContains(letter), "\(when): the box should hold \(letter)")
            putAway(when)
            XCTAssertEqual(reader.label, before, "\(when): the keyboard going changed the posture")
            XCTAssertEqual(given(), all, "\(when): the reader gave another posture while the keyboard came and went")
        }
        /// Whether `way` goes through `bare`'s postures in their order. The same one given again is no change, and one
        /// may be left out, but going back to one it had left is a change the bare turn doesn't show.
        func isInOrder(_ way: [String], within bare: [String]) -> Bool {
            func changes(_ names: [String]) -> [String] {
                names.reduce(into: []) { if $0.last != $1 { $0.append($1) } }
            }
            var left = changes(bare)[...]
            return changes(way).allSatisfy { name in
                guard let next = left.firstIndex(of: name) else { return false }
                left = left[(next + 1)...]
                return true
            }
        }
        /// Turns the Duo with the keyboard up. What the reader gives then is what it gives once the keyboard is gone,
        /// by way of nothing the same turn doesn't show without one, and the box still takes what is typed.
        func turnsWhileTyping(to name: String, _ letter: String, _ when: String) throws {
            bringUp(when)
            let all = given()
            try turn()
            XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "\(when): the keyboard should stay up through the turn")
            try hinge.shot("typing-\(when)")
            let up = reader.label
            XCTAssertTrue(up.hasPrefix(name), "\(when): the Duo should read as \(name), not \(up)")
            let way = names(since: all)
            print("[fold-typing] to \(name), keyboard up: \(way)")
            XCTAssertTrue(isInOrder(way, within: onTheWay[name] ?? []), "\(when): the turn went by way of \(way), and with no keyboard by way of \(onTheWay[name] ?? [])")
            box.typeText(letter)
            XCTAssertTrue((box.value as? String ?? "").localizedCaseInsensitiveContains(letter), "\(when): the box should hold \(letter)")
            putAway(when)
            XCTAssertEqual(reader.label, up, "\(when): the posture under the keyboard was not the Duo's")
        }

        try types("a", "book", "open-wide")
        try turnsBare(to: "tabletop")
        try types("b", "tabletop", "open-tall")
        try turnsBare(to: "book")
        try turnsBare(to: "tabletop")
        try turnsWhileTyping(to: "book", "e", "turned-wide")
        try turnsWhileTyping(to: "tabletop", "f", "turned-tall")
        try hinge.set(.partiallyOpen)
        try types("c", "tabletop", "on-a-table")
        try hinge.set(.closed)
        try types("d", "closed", "shut")
    }

    /// Ouro Feel's stray tap reaches the app on the open Duo. Aimed at the app it went nowhere, so a check that a stray
    /// tap keeps your place passed with nothing tapped (ourostack/anyhoo#418). Here it lands on a message box, which
    /// brings up the keyboard.
    func testFeelsTapReachesTheOpenDuo() throws {
        try hinge.set(.open)
        let app = launch("sheet", ["-foldSheet", "chat"])
        let box = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Message Ouro' AND elementType IN {49, 52}")).firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 10), "the chat did not open")
        let window = app.windows.firstMatch.frame
        let at = CGPoint(x: (box.frame.midX - window.minX) / window.width, y: (box.frame.midY - window.minY) / window.height)
        _ = OuroFeel(app).placeHeld(across: [.strayTap(at: at)], read: { box.exists ? "chat" : "" })
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "Feel's tap at \(at) never reached the message box")
        app.terminate()
    }

    /// Ouro Feel's check that what you're typing survives a new shape, through real folds, on a sheet whose layout is built
    /// again at each (#694). `-caretIn` puts the caret mid-word, which no key does on a Duo. Another go when iOS kept the keys
    /// (#460); scripts/ci-ui-infra.sh reads the third's words to rerun the job on a fresh Mac: change both together.
    func testTypingSurvivesTheFold() throws {
        let hinge = try XCTUnwrap(self.hinge)
        defer { try? hinge.set(.open) }
        var untappable: String?
        for go in 1...3 {
            // Open first: launched shut with these layouts, the page is built twice at once and its sheet is gone.
            try hinge.set(.open)
            let app = launch("sheet", ["-foldLayouts", "1", "-foldSheet", "1", "-caretIn", "24|68"])
            let feel = OuroFeel(app)
            let result = feel.typingSurvives([
                FeelPlaceStep("shutting the Duo") { _ in try? hinge.set(.closed) },
                FeelPlaceStep("opening the Duo") { _ in try? hinge.set(.open) },
            ], in: "fold.sheet.own.name", appHasKeys: { try? hinge.appHasKeys("bot.ouro.hx.gallery") })
            app.terminate()
            guard result.detections.isEmpty, result.findings.contains(where: { $0.what.contains("iOS kept the keys from the app") }) else {
                feel.expect(result)
                XCTAssertFalse(result.summary.contains("at their end"), "the caret should have been mid-word:\n\(result.text)")
                return
            }
            // Not known to be iOS's doing alone, so the job's summary, which shows this line, and the last word name it too.
            let finding = result.findings.first { $0.what.contains("couldn't be tapped") }?.what
            print("iOS kept the keys from the app after a fold: Ouro Feel's typing check, go \(go) (#460)" + (finding.map { "; \($0) (#868)" } ?? ""))
            untappable = finding ?? untappable
        }
        if let untappable { return XCTFail("\(untappable) (#868), in one of 3 goes that iOS kept the keys in (#460)") }
        XCTFail("iOS kept the keys from the app after a fold, 3 times (#460)")
    }

    /// Ouro Feel judges each page of an open Duo as a page: its rows may scroll out from under its own button, words that
    /// never move may not lie under one, and a white clock on the white inner screen is too faint (#486).
    func testFeelJudgesEachPageOfTheOpenDuo() throws {
        for pose in [OuroDuoHinge.Posture.open, .partiallyOpen] {
            try hinge.set(pose)
            for kind in ["plain", "layers", "stuck", "short", "faint"] {
                let app = launch("colors", ["-foldPages", kind]), feel = OuroFeel(app), name = "\(pose.rawValue), \(kind)"
                try hinge.shot("pages-\(pose.rawValue)-\(kind)")
                // What Feel once failed: a row under a button too narrow to run across the window.
                // Read in one go: asking each of a page's words for its label and frame took half a minute (#793).
                var rows: [CGRect] = []
                func walk(_ e: any XCUIElementSnapshot) {
                    if e.elementType == .staticText, e.label.contains(" row ") { rows.append(e.frame) }
                    e.children.forEach(walk)
                }
                walk(try app.snapshot())
                for button in ["Ask about the house", "Restart the Mac"] {
                    let frame = app.buttons[button].frame
                    XCTAssertLessThan(frame.width, app.windows.firstMatch.frame.width * FeelClear.across, "\(name): \(button) runs across the window")
                    XCTAssertTrue(rows.contains { $0.intersection(frame).height > 1 }, "\(name): no row is under \(button), \(frame)")
                }
                let clear = feel.record(feel.clearOfChrome(), name: "\(name) chrome")
                let clock = feel.record(feel.clockStaysReadable(swipes: 1), name: "\(name) clock")
                XCTAssertEqual(clear.passed, kind != "stuck" && kind != "short", "\(name): \(clear.text)")
                XCTAssertEqual(clear.detections.filter { $0.what.contains("words that never move") }.count, kind == "stuck" ? 2 : 0, "\(name): \(clear.text)")
                XCTAssertEqual(clear.findings.contains { $0.note && $0.what.contains("The whole page") }, kind == "layers", "\(name): \(clear.text)")
                XCTAssertEqual(clock.passed, kind != "faint", "\(name): \(clock.text)")
                XCTAssertEqual(clock.detections.isEmpty, kind != "faint", "\(name), a clock that wasn't read proves nothing: \(clock.text)")
                app.terminate()
            }
        }
        try hinge.set(.open)
    }

    // Reads Ouro Feel's internals, which a Release build (the hitch probe's) doesn't open to tests.
    #if DEBUG
    /// Ouro Feel's films and its colours beside a bar see the open Duo's inner screen, held wide and held tall, and the
    /// films are the right way up. The main screen's picture and the app's own are black there (#625).
    func testFeelsPicturesShowTheOpenDuo() throws {
        try hinge.set(.open)
        let app = launch("buttons"), feel = OuroFeel(app)
        for held in ["wide", "tall"] {
            if held == "tall" { try hinge.rotateRight() }
            let window = app.windows.firstMatch.frame
            let words = app.staticTexts.allElementsBoundByIndex.filter { $0.identifier != "fold.posture" && $0.isHittable }.map(\.frame)
                .filter { !$0.isEmpty && window.contains($0) }
            XCTAssertGreaterThan(words.count, 3, "\(held): too few words to look for")
            let film = feel.screenFilm(cover: true, reads: 6, atLeast: 0, width: Int(window.width), statusBand: 0)
            func drawn(_ frame: FeelScreenFrame, _ places: [CGRect]) -> Int {
                places.count { place in
                    let shades = (Int(place.minY)..<min(Int(place.maxY), frame.height)).flatMap { y in
                        (Int(place.minX)..<min(Int(place.maxX), frame.width)).map { frame.gray[y * frame.width + $0] }
                    }
                    return Int(shades.max() ?? 0) - Int(shades.min() ?? 0) >= 48
                }
            }
            let frames = [film.cover].compactMap { $0 } + film.frames
            let mirrored = words.map { CGRect(x: window.width - $0.maxX, y: window.height - $0.maxY, width: $0.width, height: $0.height) }
            let column = FeelChrome(kind: .bar, key: "column", frame: window.insetBy(dx: window.width / 3, dy: 100))
            let beside = feel.strips(beside: [column], window: window).flatMap(\.colours)
            print("[duo-pictures] \(held), \(window.size): \(words.count) words, drawn in each frame \(frames.map { drawn($0, words) }), upside down \(frames.map { drawn($0, mirrored) }); beside a column \(beside.count) colours, lightest \(beside.joined().max() ?? 0); \(film.timedBy)")
            XCTAssertGreaterThan(frames.count, 1, "\(held): no film")
            for frame in frames { XCTAssertEqual(drawn(frame, words), words.count, "\(held): the film misses words on the screen") }
            XCTAssertGreaterThan(beside.joined().max() ?? 0, 128, "\(held): the light page beside a column reads as black")
        }
        // A picture of the window would fail the test once the app is gone, so these ask the app nothing (#799).
        let camera = feel.camera(open: true, readings: 1), before = camera().size
        app.terminate()
        XCTAssertEqual(camera().size, before, "with the app gone, the inner screen's picture changed size")
        for _ in 0..<3 { try hinge.rotateRight() }
    }
    #endif

    /// A sheet opened at launch stays open as the shut Duo's layout changes to tabs.
    func testAShutDuoOpensItsSheetWhileChoosingALayout() throws {
        try hinge.set(.closed)
        let app = launch("sheet", ["-foldLayouts", "1", "-foldSheet", "1"])
        defer { app.terminate() }
        let field = app.textFields["fold.sheet.own.name"].firstMatch
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "shut, the app's own sheet did not open")
        sleep(8)
        XCTAssertTrue(field.isHittable, "shut, the app's own sheet did not stay open")
        XCTAssertEqual(app.textFields.matching(identifier: "fold.sheet.own.name").count, 1)
        guard done.waitForExistence(timeout: 5) else { XCTFail("the sheet has no Done button"); return }
        done.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 10), "Done should close the sheet")
        XCTAssertEqual(posture(app).name, "closed")
    }

    /// While one layout fades into another, one copy of an open sheet is on screen, not each layout's own: on a book's page,
    /// and as the Duo is shut and opened, which moves the sheet between a page and the system's (#790). It then closes at
    /// the first try and reports once.
    func testAnOpenSheetHasOneCopyWhileTheLayoutFades() throws {
        defer { try? hinge.set(.open) }
        for kind in ["ours", "own"] {
            for (name, from, to, fade) in [("page to page", .open, nil, ["-swapLayouts", "1", "-swapAnimated", "1", "-swapAfter", "4"]),
                                           ("page to page and back", .open, nil, ["-swapLayouts", "1", "-swapAnimated", "1", "-swapAfter", "4", "-swapAgain", "0.3"]),
                                           ("page to system", .open, .closed, ["-foldLayouts", "1", "-foldFades", "1"]),
                                           ("system to page", .closed, .open, ["-foldLayouts", "1", "-foldFades", "1"])]
                as [(String, OuroDuoHinge.Posture, OuroDuoHinge.Posture?, [String])] {
                try hinge.set(from)
                let at = "\(kind), \(name)", app = launch("sheet", ["-handover", kind, "-handoverCopies", "1"] + fade)
                defer { app.terminate() }
                let inside = app.staticTexts.matching(identifier: "handover.inside")
                XCTAssertTrue(inside.firstMatch.waitForExistence(timeout: 10), "\(at): no sheet")
                if let to { try hinge.set(to) }
                sleep(5)
                XCTAssertEqual(inside.count, 1, "\(at): copies after the fade")
                app.buttons["Close"].firstMatch.tap()
                XCTAssertTrue(inside.firstMatch.waitForNonExistence(timeout: 10), "\(at): Close should close it")
                let closes = app.staticTexts["handover.closes"]
                XCTAssertTrue(closes.waitForExistence(timeout: 10), "\(at): no page")
                sleep(1)
                XCTAssertEqual(closes.label, "Closed 1 times", at)
                let seen = closes.value as? String ?? ""
                print("[copies] \(at): \(seen)")
                XCTAssertFalse(seen.isEmpty, "\(at): nothing was recorded")
                XCTAssertFalse(seen.split(separator: "|").contains { $0.filter(\.isLetter).count > 1 }, "\(at): two copies on screen: \(seen)")
            }
        }
    }

    /// On the shut Duo, a sheet that opens below the clock has the same margin on both sides, `.ouroSheet` and
    /// `.ouroFoldSheet` alike; one at full height keeps clear of the clock (#498).
    func testAShutDuosSheetHasEvenSides() throws {
        try hinge.set(.closed)
        var closeEnds: [String: CGFloat] = [:]
        for (name, arguments, button) in [("fitted", ["-open", "1"], "Save"), ("medium", ["-open", "1", "-sheetDetent", "medium"], "Save"),
                                          ("large", ["-open", "1", "-sheetDetent", "large"], "Save"), ("own", ["-foldSheet", "1"], "Done")] {
            let app = launch("sheet", arguments)
            let wide = app.buttons[button].firstMatch
            XCTAssertTrue(wide.waitForExistence(timeout: 10), "shut, the \(name) sheet did not open")
            try hinge.shot("0-shut-sheet-\(name)")
            let screen = app.windows.firstMatch.frame, left = wide.frame.minX, right = screen.maxX - wide.frame.maxX
            if name == "large" {
                XCTAssertGreaterThan(right, left + 1, "at full height, \(button) should keep clear of the clock's strip")
            } else {
                XCTAssertEqual(left, right, accuracy: 1, "\(name): \(button) has \(left) points on its left and \(right) on its right")
            }
            if app.buttons["Close"].firstMatch.exists { closeEnds[name] = app.buttons["Close"].firstMatch.frame.maxX }
            app.terminate()
        }
        XCTAssertLessThan(try XCTUnwrap(closeEnds["large"]), try XCTUnwrap(closeEnds["medium"]), "at full height, Close should stand beside the clock")
    }

    /// On the shut Duo, a sheet pulled up from below the clock to beside it keeps its words wrapped as they were, and they
    /// slide clear of the clock. They wrapped again in one step as it arrived (#648).
    func testAShutDuosSheetKeepsItsWordsAsItIsPulledUp() throws {
        try hinge.set(.closed)
        for (detents, kind) in [("both", "kit"), ("custom", "kit"), ("grows", "kit"), ("both", "own"), ("grows", "own")] {
            let own = kind == "own", button = own ? "Done" : "Save", name = "\(kind)-\(detents)"
            let app = launch("sheet", [own ? "-foldSheet" : "-open", "1", "-sheetDetent", detents, "-sheetRecord", "1"])
            let save = app.buttons[button].firstMatch, places = app.descendants(matching: .any).matching(identifier: "sheet.places").firstMatch
            XCTAssertTrue(save.waitForExistence(timeout: 10), "\(name): the sheet did not open")
            func seen() -> [(x: Int, width: Int)] {
                (places.value as? String ?? "").split(separator: "|").map { $0.split(separator: " ").compactMap { Int($0) } }
                    .filter { $0.count == 2 }.map { ($0[0], $0[1]) }
            }
            func sides() -> (left: CGFloat, right: CGFloat) {
                (save.frame.minX, app.windows.firstMatch.frame.maxX - save.frame.maxX)
            }
            // Its second height comes two seconds after it opens, and the sheet narrows then, before anyone pulls it.
            if detents == "grows" { sleep(3) }
            let before = detents == "grows" ? max(0, seen().count - 1) : 0
            let low = sides(), words = app.staticTexts[own ? "Its header and actions are the app's. In a book it rests on one page." : "Pick where this recipe lives."].firstMatch, top = words.frame.minY
            try hinge.shot("0-shut-pulled-\(name)-low")
            XCTAssertEqual(low.left, low.right, accuracy: 1, "\(name), below the clock: \(button) has \(low.left) points on its left and \(low.right) on its right")
            let from = words.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 40 - top)), withVelocity: .slow, thenHoldForDuration: 0.2)
            sleep(2)
            try hinge.shot("0-shut-pulled-\(name)-high")
            let high = sides(), all = Array(seen().dropFirst(before))
            print("[sheet-pulled] \(name): description from \(top) to \(words.frame.minY), \(button)'s sides \(low) then \(high), rows drawn at \(all)")
            XCTAssertLessThan(words.frame.minY, top - 100, "\(name): the sheet was not pulled up")
            XCTAssertGreaterThan(high.right, high.left + 1, "\(name), at full height: \(button) should keep clear of the clock's strip")
            let widths = Set(all.map(\.width)), first = all.first?.x ?? 0, last = all.last?.x ?? 0
            XCTAssertLessThanOrEqual((widths.max() ?? .max) - (widths.min() ?? 0), 1, "\(name): the words wrapped again: \(all)")
            XCTAssertTrue(all.contains { $0.x < first - 2 && $0.x > last + 2 }, "\(name): the words did not slide, they jumped: \(all)")
            app.terminate()
        }
    }

    /// On the shut Duo a sheet that fits its content shows all of it, as it opens and after the keyboard goes. The naming
    /// sheet cut the bottom off its field, with room to spare under its button (#621).
    func testAShutDuosFittedSheetShowsItsWholeField() throws {
        try hinge.set(.closed)
        let app = launch("sheet", ["-sheetKeyboard", "1", "-sheetFocus", "0"])
        try hinge.shot("0-shut-naming-opened")
        expectAWholeField(app, "opened")
        let field = app.descendants(matching: .any).matching(identifier: "sheet.name").firstMatch
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "no keyboard")
        sleep(2)
        let from = field.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 1.3))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 330)), withVelocity: 600, thenHoldForDuration: 0.1)
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "the keyboard is still up")
        sleep(2)
        try hinge.shot("0-shut-naming-keyboard-gone")
        expectAWholeField(app, "keyboard gone")
        app.terminate()
    }

    /// On the shut Duo with the keyboard up, the whole answer comes into view after each send. The chat stopped at your own
    /// message, the answer below it, because the message box grew as it sent (Housesitter on 1.19.0, 2026-12-25).
    func testEachAnswerComesIntoView() throws {
        try hinge.set(.closed)
        let app = launch("sheet", ["-foldSheet", "chat"])
        let box = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Message Ouro' AND elementType IN {49, 52}")).firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 10), "the chat did not open")
        let title = app.navigationBars.firstMatch
        for turn in 1...10 {
            box.tap()
            box.typeText("tell me in full what you did")
            app.buttons["Send"].firstMatch.tap()
            let end = app.staticTexts["That is the end of answer \(turn)."].firstMatch
            XCTAssertTrue(end.waitForExistence(timeout: 20), "answer \(turn) never came")
            sleep(2)
            let jump = app.buttons["Jump to latest"].exists
            print("[send] \(turn): the answer ends at \(end.frame.maxY), the title ends at \(title.frame.maxY), the message box starts at \(box.frame.minY), Jump to latest \(jump ? "shows" : "is gone")")
            if jump || end.frame.maxY > box.frame.minY || end.frame.minY < title.frame.maxY { attach(app, "answer \(turn) out of view") }
            XCTAssertLessThanOrEqual(end.frame.maxY, box.frame.minY, "answer \(turn) ends below the message box's top")
            XCTAssertGreaterThanOrEqual(end.frame.minY, title.frame.maxY, "answer \(turn) ends above the list's top")
            XCTAssertFalse(jump, "answer \(turn): the chat left its end")
        }
    }

    /// Scroll up while the chat is on its way to what you sent, and the answer doesn't pull you back.
    func testScrollingUpAfterASendStaysThere() throws {
        try hinge.set(.closed)
        let app = launch("sheet", ["-foldSheet", "chat", "-answerAfter", "8"])
        let box = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Message Ouro' AND elementType IN {49, 52}")).firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 10), "the chat did not open")
        let title = app.navigationBars.firstMatch
        for turn in 1...5 {
            box.tap()
            box.typeText("tell me in full what you did")
            let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: box.frame.midX, dy: title.frame.maxY + 40))
            let send = app.buttons["Send"].firstMatch
            send.tap()
            // Scrolling hides the keyboard, which gives the list 270 points more: a shorter drag ends where the chat does.
            from.press(forDuration: 0, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 420)), withVelocity: .fast, thenHoldForDuration: 0)
            XCTAssertTrue(app.buttons["Jump to latest"].firstMatch.waitForExistence(timeout: 4), "turn \(turn): the drag never left the chat's end, so this shows nothing")
            let end = app.staticTexts["That is the end of answer \(turn)."].firstMatch
            XCTAssertTrue(end.waitForExistence(timeout: 20), "answer \(turn) never came")
            sleep(2)
            let jump = app.buttons["Jump to latest"].firstMatch
            print("[scroll-up] \(turn): the answer ends at \(end.frame.maxY), the message box starts at \(box.frame.minY), Jump to latest \(jump.exists ? "shows" : "is gone")")
            XCTAssertTrue(jump.exists, "answer \(turn) pulled the chat back to its end")
            XCTAssertGreaterThan(end.frame.maxY, box.frame.minY, "answer \(turn) came into view though you had scrolled up")
            if jump.exists { jump.tap(); sleep(1) }
        }
    }

    func testEachComponentFollowsTheFold() throws {
        // Open flat: the inner screen is wide and folds down the middle, a book.
        try hinge.set(.open)
        try hinge.shot("1-book")
        for page in ["items", "cards"] {
            let app = launch(page, ["-open", "1", "-foldPane", "1"])
            let book = posture(app)
            XCTAssertEqual(book.name, "book", "open flat, the Duo should read as a book")
            attach(app, "book \(page) in the leading page")
            var controls: [XCUIElementSnapshot] = []
            func walk(_ e: XCUIElementSnapshot) {
                if [.button, .staticText, .switch, .textField].contains(e.elementType), e.identifier != "fold.posture" { controls.append(e) }
                e.children.forEach(walk)
            }
            walk(try app.snapshot())
            XCTAssertFalse(controls.isEmpty, "\(page): nothing found")
            for c in controls where c.frame.width > 0 {
                XCTAssertLessThanOrEqual(c.frame.maxX, book.from + 0.5, "\(page): \"\(c.label)\" reaches past the fold (\(c.frame))")
            }
            GalleryPageClaims.named(page)?.voiceOver(app)
            XCTContext.runActivity(named: "\(page) audit in a book's leading page") { _ in
                // The probe is drawn nearly clear on purpose, for the test to read; the page's own excuses apply as in
                // ComponentClaimTests.
                let excused = GalleryPageClaims.named(page)?.excuse(app)
                let excuse: (XCUIAccessibilityAuditIssue) -> Bool = { $0.element?.identifier == "fold.posture" || excused?($0) == true }
                // On the open Duo (Xcode 27.1), the audit judges contrast on a picture of the front screen, which is black
                // (#178). The window's own picture shows the inner screen, so the words' contrast is measured on that.
                var types = XCUIAccessibilityAuditType.all
                if Self.screenshotIsBlack() {
                    types.remove(.contrast)
                    checkContrast(app, page: page, of: controls)
                }
                do { try app.ouroAccessibilityAudit(for: types, excuse: excuse) } catch { XCTFail("\(page) in a book: \(error)") }
            }
            app.terminate()
        }

        // A sheet in a book rests on one page, never across the fold: fitted to its content, and asking for full
        // height, when it takes the page's height and reaches the top half. Its action is in reach, and Close closes it.
        for detent in ["fitted", "large"] {
            let flat = launch("sheet", ["-open", "1"] + (detent == "large" ? ["-sheetDetent", "large"] : []))
            let book = posture(flat)
            XCTAssertEqual(book.name, "book", "open flat, the Duo should read as a book")
            let drawn = sheet(flat)
            let opened = drawn.waitForExistence(timeout: 10)
            try hinge.shot("1-book-sheet-\(detent)")
            XCTAssertTrue(opened, "in a book, the \(detent) sheet did not open")
            attach(flat, "book sheet, \(detent)")
            let frame = drawn.frame
            XCTAssertTrue(frame.maxX <= book.from + 0.5 || frame.minX >= book.to - 0.5,
                          "in a book, the \(detent) sheet should rest on one page, not across the fold (\(frame), fold \(book.from) to \(book.to))")
            XCTAssertLessThanOrEqual(frame.maxY, flat.windows.firstMatch.frame.maxY + 0.5, "the \(detent) sheet runs off the page's bottom (\(frame))")
            if detent == "large" {
                XCTAssertLessThan(frame.minY, flat.windows.firstMatch.frame.midY, "open flat, a full-height sheet takes its page's height")
            }
            XCTAssertTrue(flat.buttons["Save"].firstMatch.isHittable, "\(detent): the sheet's action is out of reach on its page")
            XCTAssertEqual(try ComponentClaimTests.stops(GalleryTreeReader(), flat),
                           ["button Weeknights", "button Sunday bakes", "button Party food", "button Save", "button Close"],
                           "in a book, VoiceOver should reach everything in the \(detent) sheet, Close last")
            flat.buttons[OuroSheetMetrics.closeIdentifier].firstMatch.tap()
            XCTAssertTrue(drawn.waitForNonExistence(timeout: 5), "in a book, Close should close the \(detent) sheet")
            flat.terminate()
        }

        // A sheet of the app's own design (`.ouroFoldSheet`) rests on one page of a book too, and its Done closes it.
        let own = launch("sheet", ["-foldSheet", "1"])
        let ownBook = posture(own)
        let card = own.descendants(matching: .any).matching(identifier: "fold.sheet.own.card").firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "in a book, the app's own sheet did not open")
        attach(own, "book sheet of the app's own")
        XCTAssertTrue(card.frame.maxX <= ownBook.from + 0.5 || card.frame.minX >= ownBook.to - 0.5,
                      "in a book, the app's own sheet should rest on one page, not across the fold (\(card.frame), fold \(ownBook.from) to \(ownBook.to))")
        XCTAssertLessThanOrEqual(card.frame.maxY, own.windows.firstMatch.frame.maxY + 0.5, "the app's own sheet runs off the page's bottom (\(card.frame))")
        let ownClose = own.buttons[OuroSheetMetrics.closeIdentifier].firstMatch
        try hinge.shot("1-book-sheet-own")
        XCTAssertTrue(ownClose.isHittable, "in a book, the app's own sheet should have a Close button in reach")
        XCTAssertTrue(ownClose.frame.maxX <= ownBook.from + 0.5 || ownClose.frame.minX >= ownBook.to - 0.5, "the own sheet's Close sits across the fold (\(ownClose.frame))")
        XCTAssertEqual(try ComponentClaimTests.stops(GalleryTreeReader(), own), ["textbox Menu name", "button Done", "button Close"], "in a book, VoiceOver should read the app's own sheet, then Close")
        own.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5), "in a book, Done should close the app's own sheet")
        own.terminate()
        // Only a fold after which iOS kept the keys for itself earns another go: what the page loses fails at once.
        // scripts/ci-ui-infra.sh reads the failure's words to rerun the job once on a fresh Mac: change both together.
        var goes = 1
        while try !anOpenSheetSurvivesTheFold(go: goes) {
            goes += 1
            guard goes <= 3 else { XCTFail("iOS kept the keys from the app after a fold, 3 times (#460)"); break }
        }

        // Turned a quarter and bent: held tall with the fold across the middle, a tabletop.
        try hinge.rotateRight()
        try hinge.set(.partiallyOpen)
        try hinge.shot("2-tabletop")
        for detent in ["large", "fitted"] {
            let app = launch("sheet", ["-open", "1"] + (detent == "large" ? ["-sheetDetent", "large"] : []))
            let tabletop = posture(app)
            XCTAssertEqual(tabletop.name, "tabletop", "turned and bent, the Duo should read as a tabletop")
            let drawn = sheet(app)
            XCTAssertTrue(drawn.waitForExistence(timeout: 10))
            attach(app, "tabletop sheet, \(detent)")
            XCTAssertGreaterThanOrEqual(drawn.frame.minY, tabletop.to - 0.5, "held as a tabletop, the \(detent) sheet should rest below the fold (\(drawn.frame), fold to \(tabletop.to))")
            XCTAssertTrue(app.buttons["Save"].firstMatch.isHittable, "\(detent): the sheet's action is out of reach below the fold")
            app.terminate()
        }

        // Back as it was: flat, then three more quarter turns.
        try hinge.set(.open)
        for _ in 0..<3 { try hinge.rotateRight() }
    }

    /// With `-foldLayouts 1` the gallery draws tabs when shut, a split view in a book and a plain page between, so the
    /// page and its sheet are built again at each. What they keep (`OuroKeptState`) is still there, and there is never
    /// more than one sheet: not at the end, and not on the way. False if iOS kept the keys from the app, so that what is
    /// typed can't be checked.
    private func anOpenSheetSurvivesTheFold(go: Int) throws -> Bool {
        let app = launch("sheet", ["-foldLayouts", "1", "-foldSheet", "1", "-caretIn", "Suppers for| six"])
        let field = app.textFields["fold.sheet.own.name"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "in a book, the app's own sheet did not open")
        field.tap()
        field.typeText("Suppers for six")
        // A slow simulator shows the words late, and the caret moves only once they are in: "a" typed sooner lands at the end.
        XCTAssertTrue(ComponentClaimTests.waitUntil(20) { field.value as? String == "Suppers for six" }, "the typed words never reached the field")
        // The caret goes mid-word (`-caretIn`), and each letter typed after a fold lands where it was.
        field.typeText("a")
        var typed = "Suppers fora six"
        _ = ComponentClaimTests.waitUntil(5) { field.value as? String == typed }
        XCTAssertEqual(field.value as? String, typed, "the caret should start mid-word")
        for (posture, letter, then) in [(OuroDuoHinge.Posture.closed, "b", "Suppers forab six"), (.open, "c", "Suppers forabc six")] {
            var looks: [Int] = []
            try hinge.set(posture) { looks.append(app.textFields.matching(identifier: "fold.sheet.own.name").count) }
            XCTContext.runActivity(named: "\(posture): sheets at each look, \(looks)") { _ in }
            XCTAssertGreaterThan(looks.count, 3, "\(posture): too few looks to say how many sheets there were")
            XCTAssertLessThanOrEqual(looks.max() ?? 0, 1, "\(posture): the sheet was on screen more than once (\(looks))")
            let kept = field.waitForExistence(timeout: 20)
            try hinge.shot("1-book-sheet-kept-\(posture)" + (go > 1 ? "-go-\(go)" : ""))
            XCTAssertTrue(kept, "\(posture): the open sheet should survive the fold")
            XCTAssertEqual(kept ? field.value as? String : nil, typed, "\(posture): what was typed should survive the fold")
            guard try hinge.appHasKeys("bot.ouro.hx.gallery") else {
                // `duo-tour.yml` puts this line in the job's summary, so that a rise in how often is seen.
                print("iOS kept the keys from the app after a fold: \(posture), go \(go) (#460)")
                app.terminate()
                try hinge.set(.open)
                return false
            }
            let focused = app.textFields.matching(NSPredicate(format: "identifier == 'fold.sheet.own.name' AND hasKeyboardFocus == true")).firstMatch
            XCTAssertTrue(focused.waitForExistence(timeout: 10), "\(posture): the field should still have the keyboard")
            withoutTheLongWait(app) { focused.typeText(letter) }
            typed = then
            _ = ComponentClaimTests.waitUntil(5) { focused.value as? String == typed }
            XCTAssertEqual(focused.value as? String, typed, "\(posture): the caret should be where it was")
        }
        let book = self.posture(app)
        XCTAssertEqual(book.name, "book")
        XCTAssertLessThanOrEqual(field.frame.maxX, book.from + 0.5, "opened with the sheet up, it should rest on one page (\(field.frame), fold from \(book.from))")
        // Shut again, the sheet closes and another opens: no sheet a layout left behind is in the way.
        try hinge.set(.closed)
        let feel = OuroFeel(app)
        feel.tap(app.buttons["Done"].firstMatch)
        XCTAssertTrue(field.waitForNonExistence(timeout: 10), "shut again, the sheet should close")
        feel.tap(app.buttons["sheet.open"].firstMatch)
        XCTAssertTrue(app.buttons["Save"].firstMatch.waitForExistence(timeout: 10), "after the folds, the next sheet should open")
        app.terminate()
        try hinge.set(.open)
        return true
    }

    /// After a fold that builds a screen with tabs, XCTest can wait 60 seconds before each key press and 60 after it, for
    /// animations that never end (#793). A Release build, where Feel's internals are shut to tests, keeps the wait.
    private func withoutTheLongWait(_ app: XCUIApplication, _ act: () -> Void) {
        #if DEBUG
        OuroFeel(app).withoutAnimationWait(act)
        #else
        act()
        #endif
    }

    /// Every word of `controls` that shows whole and isn't off reads at 4.5:1 or more in the window's picture.
    private func checkContrast(_ app: XCUIApplication, page: String, of controls: [any XCUIElementSnapshot]) {
        #if DEBUG
        // The measure itself first. Words too faint to read must fail it and legible ones pass, on the page and on a
        // badge's own fill, where the white past its corners or darker words beside them must not carry them.
        func sample(_ words: UIColor, on fill: UIColor = .white, border: UIColor? = nil, beside: String = "") -> Double {
            let box = CGRect(x: 0, y: 0, width: beside.isEmpty ? 45 : 90, height: 24)
            let image = UIGraphicsImageRenderer(bounds: box).image { drawn in
                UIColor.white.setFill()
                drawn.fill(box)
                fill.setFill()
                UIBezierPath(roundedRect: box, cornerRadius: 12).fill()
                border?.setStroke()
                if border != nil { UIBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 11.5).stroke() }
                let font = UIFont.systemFont(ofSize: 12, weight: .medium)
                ("New" as NSString).draw(at: CGPoint(x: 9, y: 5), withAttributes: [.font: font, .foregroundColor: words])
                (beside as NSString).draw(at: CGPoint(x: 45, y: 5), withAttributes: [.font: font, .foregroundColor: UIColor.black])
            }
            return ComponentClaimTests.faintestInkContrast(image, in: box)
        }
        let tint = UIColor(red: 0xdb / 255, green: 0xea / 255, blue: 0xf8 / 255, alpha: 1)
        let faint = UIColor(red: 0x12 / 255, green: 0x71 / 255, blue: 0xd0 / 255, alpha: 1)
        let legible = UIColor(red: 0, green: 0x5a / 255, blue: 0xb4 / 255, alpha: 1)
        for (what, ratio) in [("on the page", sample(UIColor(white: 0.6, alpha: 1))), ("on a badge", sample(faint, on: tint)),
                              ("in a border", sample(UIColor(white: 0.6, alpha: 1), border: .black)),
                              ("beside darker words", sample(faint, on: tint, beside: "Mine"))] {
            XCTAssertLessThan(ratio, 4.5, "faint words \(what) pass, so this shows nothing")
        }
        XCTAssertGreaterThanOrEqual(sample(UIColor(white: 0.3, alpha: 1)), 4.5, "legible words fail, so this shows nothing")
        XCTAssertGreaterThanOrEqual(sample(legible, on: tint), 4.5, "a legible badge fails, so this shows nothing")

        let window = app.windows.firstMatch.frame
        guard let picture = OuroFeel(app).picture(), window.width > 0 else {
            return XCTFail("\(page): the Duo's window gave no picture, so contrast is not checked")
        }
        let image = UIImage(cgImage: picture, scale: CGFloat(picture.width) / window.width, orientation: .up)
        let measured = XCTAttachment(image: image)
        measured.name = "\(page), the picture its contrast is measured on"
        measured.lifetime = .keepAlways
        add(measured)
        let words = controls.filter { !$0.label.isEmpty && $0.isEnabled && [.button, .staticText].contains($0.elementType) && !$0.frame.isEmpty && window.contains($0.frame) }
        XCTAssertGreaterThan(words.count, 3, "\(page): too few words to check")
        for word in words {
            let contrast = ComponentClaimTests.faintestInkContrast(image, in: word.frame)
            print("[duo-contrast] \(page): \"\(word.label)\" \((contrast * 10).rounded() / 10):1")
            XCTAssertGreaterThanOrEqual(contrast, 4.5, "\(page) in a book: \"\(word.label)\" is hard to read at \(contrast):1 (\(word.frame))")
        }
        #else
        XCTFail("\(page): contrast on the Duo is checked only in a Debug build")
        #endif
    }

    /// Whether XCUITest's screenshot of the screen is black throughout: drawn at 16x16, no pixel above 8 of 255.
    static func screenshotIsBlack() -> Bool {
        guard let image = XCUIScreen.main.screenshot().image.cgImage else { return false }
        var bytes = [UInt8](repeating: 0, count: 16 * 16)
        guard let context = CGContext(data: &bytes, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 16,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: 16, height: 16))
        return bytes.allSatisfy { $0 <= 8 }
    }
}
