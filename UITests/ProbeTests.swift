import XCTest

/// It reports what it sees, as lines that start with PROBE, and fails only when it couldn't look.
@MainActor final class ProbeTests: XCTestCase {
    private let app = XCUIApplication()
    private func say(_ s: String) { print("PROBE \(name.split(separator: " ").last ?? "") \(s)") }
    private func text(_ id: String) -> String { app.staticTexts[id].firstMatch.label }
    private func picture(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }
    private func launch(_ args: [String]) {
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = args; app.launch()
        XCTAssert(app.wait(for: .runningForeground, timeout: 60)); sleep(3)
    }
    private func rows() -> [String: CGRect] {
        var all: [String: CGRect] = [:]
        for part in text("frames").split(separator: " ") {
            let halves = part.split(separator: ":"); let n = halves[1].split(separator: ",").compactMap { Double($0) }
            all[String(halves[0])] = CGRect(x: n[0], y: n[1], width: n[2], height: n[3])
        }
        return all
    }
    private func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }

    func testRowsTakeATapAnywhere() throws {
        launch(["-page", "rows"])
        XCTAssert(app.staticTexts["frames"].waitForExistence(timeout: 20))
        let frames = rows(); say("rows \(text("frames"))"); picture("rows")
        for b in app.buttons.allElementsBoundByIndex { say("button '\(b.label)' value '\(b.value as? String ?? "")' \(b.frame)") }
        for name in ["icon", "plain", "picture", "boxed"] {
            guard let f = frames[name] else { XCTFail("no \(name)"); continue }
            let places: [(String, CGFloat, CGFloat)] = [
                ("words", f.midX, f.midY), ("4 below the top", f.midX, f.minY + 4), ("4 above the bottom", f.midX, f.maxY - 4),
                ("icon or picture", f.minX + 24, f.midY), ("its corner", f.minX + 6, f.minY + 6), ("beside the media", f.minX + 60, f.minY + 5), ("the right edge", f.maxX - 4, f.midY)]
            for (what, x, y) in places {
                let before = text("presses"); at(x, y).tap(); usleep(500_000); let after = text("presses")
                say("\(name), \(what): \(before == after ? "NOTHING" : after)")
            }
        }
        let before = text("presses"); app.buttons["Save"].firstMatch.tap(); usleep(500_000); say("Save itself: \(before) -> \(text("presses"))")
        let f = frames["still"]!; let b2 = text("presses"); at(f.midX, f.midY).tap(); usleep(500_000); say("still row: \(b2 == text("presses") ? "NOTHING" : "PRESSED")")
    }

    func testRowHeld() throws {
        launch(["-page", "rows"])
        XCTAssert(app.staticTexts["frames"].waitForExistence(timeout: 20))
        let f = rows()["icon"]!; say("hold starts \(f)")
        at(f.midX, f.midY).press(forDuration: 8); say("hold ends \(text("presses"))")
        if UIDevice.current.userInterfaceIdiom == .pad { app.buttons.matching(NSPredicate(format: "label CONTAINS 'Braised'")).firstMatch.hover(); sleep(1); picture("hovered") }
    }

    private func turns(_ args: [String]) {
        launch(args)
        for (name, way) in [("upright", UIDeviceOrientation.portrait), ("on its side, one way", .landscapeLeft), ("on its side, the other way", .landscapeRight), ("upside down", .portraitUpsideDown)] {
            XCUIDevice.shared.orientation = way; sleep(3)
            say("\(args.dropFirst().joined(separator: " ")) | \(name) | \(text("bar"))")
            for side in ["left", "right"] where app.buttons["Close \(side)"].exists {
                let b = app.buttons["Close \(side)"]; let before = text("presses")
                at(b.frame.midX, b.frame.midY).tap(); usleep(500_000)
                let middle = text("presses") != before; let then = text("presses")
                at(b.frame.midX, b.frame.minY + 6).tap(); usleep(500_000)
                say("   Close \(side) \(b.frame) middle \(middle ? "pressed" : "NOTHING"), its top edge \(text("presses") != then ? "pressed" : "NOTHING")")
            }
            picture("\(args.joined(separator: " ")) \(name)")
        }
        XCUIDevice.shared.orientation = .portrait
    }
    func testHalves() { turns(["-page", "halves"]) }
    func testHalvesThatReadTheSafeArea() { turns(["-page", "halves", "-readsSafeArea", "YES"]) }
    func testWhole() { turns(["-page", "whole"]) }

    private func board(_ side: String, _ extra: [String] = []) {
        launch(["-page", "ideas", "-side", side] + extra)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Got an idea?'")).firstMatch
        XCTAssert(row.waitForExistence(timeout: 20)); say("\(side) row: '\(row.label)'")
        row.tap(); sleep(3)
    }
    private func audit(_ what: String) throws {
        var n = 0
        try app.performAccessibilityAudit(for: [.contrast, .hitRegion, .sufficientElementDescription, .trait]) { issue in
            MainActor.assumeIsolated { n += 1; self.say("audit \(what): \(issue.compactDescription) | \(issue.element?.label ?? "?") \(issue.element?.frame ?? .zero)") }
            return true
        }
        say("audit \(what): \(n) issues")
    }
    func testBoardAnswered() throws {
        for turn in [UIDeviceOrientation.portrait, .landscapeLeft] {
            board("answered"); XCUIDevice.shared.orientation = turn; sleep(2); picture("answered \(turn.rawValue)")
            for t in app.staticTexts.allElementsBoundByIndex { say("  text '\(t.label.prefix(60))' \(t.frame)") }
            try audit("answered \(turn.rawValue)")
        }
    }
    func testBoardAsked() throws { board("asked"); picture("asked"); try audit("asked") }
    func testTakeBack() {
        for side in ["wanted", "nobody", "answered"] {
            board(side); for _ in 0..<3 { app.swipeUp() }
            say("'\(side)': Take back my ideas \(app.buttons["Take back my ideas"].exists ? "SHOWS" : "isn't there")"); picture("take back \(side)")
        }
    }
    func testNewIsSeen() {
        launch(["-page", "ideas", "-side", "new"])
        sleep(3); say("new: line there \(app.staticTexts["New: the timer"].exists), \(text("log"))"); picture("new")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Got an idea?'")).firstMatch.tap(); sleep(2); app.navigationBars.buttons.firstMatch.tap(); sleep(2)
        say("new, after the board and back: line there \(app.staticTexts["New: the timer"].exists), \(text("log"))")
    }
}
