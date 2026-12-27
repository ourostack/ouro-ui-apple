import OuroFeel
import OuroFeelCore
import OuroHXTesting
import XCTest

@MainActor func say(_ s: String) { print("SEE| " + s.replacingOccurrences(of: "\n", with: "\nSEE|   ")) }

@MainActor class Base: XCTestCase {
    override func setUp() async throws { continueAfterFailure = true }
    func open(_ page: String, _ more: [String] = []) -> XCUIApplication {
        let app = XCUIApplication(); app.launchArguments = ["-page", page] + more; app.launch(); return app
    }
    func keep(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "SEE-" + name; a.lifetime = .keepAlways; add(a)
    }
    func any(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    func tell(_ what: String, _ r: FeelResult) { say("\(what): \(r.passed ? "PASSED" : "FAILED") \(r.summary)\n\(r.text)") }
    /// A shell loop on the Mac does what this file says (host.sh).
    func host(_ what: String) { try? what.write(toFile: "/tmp/see619-ask", atomically: true, encoding: .utf8) }
}

/// #507
final class PinnedLook: Base {
    func testPinned() {
        for more in [["-style", "cut"], ["-style", "cut", "-dark", "1"], ["-style", "cut", "-edge", "bottom"], ["-style", "clear"], ["-style", "lone"]] {
            let app = open("pinned", more), feel = OuroFeel(app), page = any(app, "page")
            for (i, pull) in [0.0, 0.11, 0.13, 0.17].enumerated() {
                if pull > 0 {
                    page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).press(forDuration: 0.05, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6 - pull)), withVelocity: .slow, thenHoldForDuration: 0.3)
                    sleep(1)
                }
                let name = "pinned " + more.joined(separator: " ") + " scroll\(i)"
                tell(name, feel.clearOfChrome()); keep(name.replacingOccurrences(of: " ", with: ""))
            }
        }
    }
}

/// #552
final class LinksLook: Base {
    func testLinks() {
        for (kind, short) in [("words", "0"), ("many", "17"), ("many", "30"), ("many", "60"), ("one", "17"), ("one", "60"), ("together", "17"), ("together", "60"), ("lopsided", "0")] {
            for size in ["medium", "large"] {
                let app = open("links", ["-kind", kind, "-short", short]), feel = OuroFeel(app)
                any(app, "open").tap(); sleep(2)
                if size == "large" { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.52)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05))); sleep(2) }
                say("links window \(app.frame) " + app.links.allElementsBoundByIndex.map { "\(Int($0.frame.minX))-\(Int($0.frame.maxX))" }.joined(separator: " "))
                tell("links \(kind) short=\(short) \(size)", feel.sheetSitsEven()); keep("links-\(kind)-\(short)-\(size)")
                if kind != "words" { break }
            }
        }
    }
}

/// #554
final class GrabLook: Base {
    func testHandle() {
        for (name, more) in [("pulled-up", []), ("large-only", ["-only", "large"]), ("own-close", ["-only", "large", "-own", "1"])] as [(String, [String])] {
            let app = open("grab", more), feel = OuroFeel(app)
            any(app, "open").tap(); sleep(2)
            if more.isEmpty { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.52)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05))); sleep(2) }
            say("handle: " + app.buttons.allElementsBoundByIndex.map { "\($0.label) \($0.frame)" }.joined(separator: "; "))
            tell("handle \(name)", feel.clearOfChrome()); keep("handle-\(name)")
            for r in feel.look() where !r.passed { tell("handle \(name) look", r) }
        }
    }
}

/// #549. Each case says what every check answers.
final class ReadLook: Base {
    func checks(_ what: String, _ feel: OuroFeel) {
        let began = Date()
        tell("read \(what) targets", feel.targetsBigEnough()); tell("read \(what) window", feel.insideWindow())
        tell("read \(what) chrome", feel.clearOfChrome()); tell("read \(what) sheet", feel.sheetSitsEven())
        say("read \(what) took \(Int(Date().timeIntervalSince(began))) s")
    }
    func testA_fine() { let app = open("buttons"); checks("fine", OuroFeel(app)) }
    /// The app has gone, so nothing can be read.
    func testB_gone() { let app = open("buttons"), feel = OuroFeel(app); app.terminate(); checks("gone", feel) }
    /// The app is gone at the first read and back soon after.
    func testC_backSoon() {
        for wait in ["0.5", "2", "5"] {
            let app = open("buttons"), feel = OuroFeel(app); app.terminate(); host("relaunch \(wait)")
            tell("read back after \(wait) s targets", feel.targetsBigEnough()); sleep(6)
        }
    }
    /// The app itself hangs: always its fault.
    func testD_hangs() {
        let app = open("buttons", ["-hold", "36"]), feel = OuroFeel(app)
        any(app, "hold").tap(); sleep(3); let began = Date()
        tell("read hang targets", feel.targetsBigEnough()); say("read hang took \(Int(Date().timeIntervalSince(began))) s"); sleep(5)
    }
    /// The Mac stops the whole app for 36 s, then lets it go on.
    func testE_stopped() {
        let app = open("buttons"), feel = OuroFeel(app); host("stop 36"); sleep(2); let began = Date()
        tell("read stopped targets", feel.targetsBigEnough()); say("read stopped took \(Int(Date().timeIntervalSince(began))) s"); sleep(5)
    }
}

/// #556, on a shut Duo. #467, on an open one.
final class DuoSheets: Base {
    func up(_ kind: String) -> XCUIApplication { let app = open("sheets"); any(app, "open." + kind).tap(); sleep(2); return app }
    func drag(_ app: XCUIApplication, _ from: CGFloat, _ to: CGFloat, slow: Bool = false) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to)), withVelocity: slow ? 150 : .default, thenHoldForDuration: slow ? 0.5 : 0)
    }
    func told(_ name: String, _ app: XCUIApplication) { sleep(2); let r = any(app, "rec"); say("sheet \(name): \(r.exists ? r.label : "no record on screen")") }
    func close(_ app: XCUIApplication) { app.buttons["Close"].firstMatch.tap() }
    func testClosing() throws {
        let hinge = try OuroDuoHinge(); try hinge.set(.closed)
        for kind in ["ouro-large", "fold-large", "ouro-both"] {
            var app = up(kind)
            if kind == "ouro-both" { drag(app, 0.52, 0.03); sleep(2) }
            let w = app.windows.firstMatch.frame, t = any(app, "s.title").frame
            say("sheet \(kind) rest: window \(w.size) title \(t)"); try hinge.shot(kind + "-rest")
            close(app); told("\(kind) button", app)
            app = up(kind); if kind == "ouro-both" { drag(app, 0.52, 0.03); sleep(2) }
            drag(app, 0.06, 0.95); told("\(kind) pulled", app)
            app = up(kind); if kind == "ouro-both" { drag(app, 0.52, 0.03); sleep(2) }
            drag(app, 0.06, 0.28, slow: true); sleep(2); say("sheet \(kind) let go: title \(any(app, "s.title").frame)"); close(app); told("\(kind) pulled a little then button", app)
        }
        var app = up("ouro-large"); any(app, "s.field").tap(); app.typeText("Soup"); sleep(1); close(app); told("ouro-large typing then button", app)
        app = up("ouro-large"); say("sheet turning shut: title \(any(app, "s.title").frame) window \(app.frame.size)")
        try hinge.set(.open); sleep(1); say("sheet turning opened: title \(any(app, "s.title").frame) window \(app.frame.size)"); try hinge.shot("ouro-large-opened")
        try hinge.set(.closed); sleep(1); say("sheet turning shut again: title \(any(app, "s.title").frame) window \(app.frame.size)"); close(app); told("ouro-large opened, shut, button", app)
    }
}
final class DuoClock: Base {
    func testCorners() throws {
        let hinge = try OuroDuoHinge(); try hinge.set(.open)
        for turn in 0..<4 {
            if turn > 0 { try hinge.rotateRight() }
            for at in ["tl", "tr", "bl", "br", "scroll", "sheet"] {
                let app = open("corner", ["-at", at]); sleep(2)
                if at == "tl" { try hinge.shot("turn\(turn)-tl") }
                if at == "tr" { try hinge.shot("turn\(turn)-tr") }
                if at == "scroll" { app.swipeUp(velocity: .slow); sleep(1); try hinge.shot("turn\(turn)-scroll") }
                let l = any(app, "corner")
                say("clock turn\(turn) \(at) window \(app.frame.size) label \(l.exists ? "\(l.frame)" : "none")")
                tell("clock turn\(turn) \(at)", OuroFeel(app).clearOfChrome())
            }
        }
        try hinge.rotateRight(); try hinge.set(.closed)
    }
}
/// #526. Runs first by name. Two real failures, then Xcode's own noise, as in the reported log.
final class DuoAFails: Base {
    func testFirstFailure() { XCTFail("the first failure, which the log must show") }
    func testSecondFailure() { XCTAssertEqual(1, 2, "the second failure, which the log must show") }
    func testThenNoise() { for i in 0..<90 { print("2026-12-27 12:00:00.000 xcodebuild[1:1] IDESchemeActionSDKRecord: decoding error = invalidDigitCount(\(94000 + i))") } }
}

/// #558, for feel-phones.yml. MODE says what the first Mac's first go does; a fresh Mac always passes.
final class PhoneCheck: Base {
    func minutes(_ n: Double) { let end = Date(timeIntervalSinceNow: n * 60); while Date() < end { print("still going \(Date())"); sleep(30) } }
    func stall() { record(XCTIssue(type: .assertionFailure, compactDescription: "Failed to resolve query: Timed out while evaluating UI query.")) }
    func testA_good() { let app = open("buttons"), feel = OuroFeel(app); feel.expect(feel.insideWindow()) }
    func testB_stalls() {
        let env = (try? String(contentsOfFile: "/tmp/see619-mode", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "none"
        let second = FileManager.default.fileExists(atPath: "/tmp/see619-went"); FileManager.default.createFile(atPath: "/tmp/see619-went", contents: Data())
        let app = open("buttons"); XCTAssertTrue(app.buttons["b.Soup"].waitForExistence(timeout: 20))
        say("phone mode=\(env) second=\(second)")
        switch (env, second) {
        case ("late", _): minutes(26); stall()                       // too little time left for another go
        case ("cut", false), ("short", false): minutes(0.5); stall()  // time for another
        case ("cut", true): minutes(45)                              // the second go outlasts the step
        default: break
        }
    }
}
