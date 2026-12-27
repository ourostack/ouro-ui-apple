import OuroFeel
import OuroFeelCore
import XCTest

@MainActor
final class MoreMenuProbe: XCTestCase {
    private let file = "/tmp/ouro640-animations.txt"

    private func say(_ text: String) { print("[probe640] " + text.replacingOccurrences(of: "\n", with: "\n[probe640] ")) }

    private func timed(_ what: String, _ step: () -> Void) {
        let start = Date()
        step()
        say("\(what): \(String(format: "%.1f", Date().timeIntervalSince(start))) s")
    }

    private func walk(_ name: String, plain: Bool, animations: Bool) {
        let app = XCUIApplication()
        app.launchArguments = ["-page", "more", "-bug", "0", "-plain", plain ? "1" : "0"]
        app.launchEnvironment["PROBE_ANIMATIONS"] = file
        app.launch()
        let feel = OuroFeel(app)
        feel.record(feel.wordsAreForPeople())
        say("== \(name)")
        let more = app.buttons[plain ? "more.plain" : "BottomOverflowBarButtonItem"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 20), app.debugDescription)
        say("switch exists: \(app.responds(to: NSSelectorFromString("setIdleAnimationWaitEnabled:")))")
        Thread.sleep(forTimeInterval: 3)
        say("before:\n" + ((try? String(contentsOfFile: file, encoding: .utf8)) ?? "no file"))
        if !animations { app.setValue(false, forKey: "idleAnimationWaitEnabled") }
        timed("open") { more.tap() }
        Thread.sleep(forTimeInterval: 5)
        say("open:\n" + ((try? String(contentsOfFile: file, encoding: .utf8)) ?? "no file"))
        say(app.debugDescription)
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.lifetime = .keepAlways; shot.name = name; add(shot)
        let chefs = app.buttons.matching(NSPredicate(format: "label == 'Chefs'")).firstMatch
        XCTAssertTrue(chefs.waitForExistence(timeout: 10))
        timed("pick") { chefs.tap() }
        if !animations { app.setValue(true, forKey: "idleAnimationWaitEnabled") }
        XCTAssertTrue(app.staticTexts["opened: Chefs"].waitForExistence(timeout: 10))
        timed("tap after") { app.staticTexts["opened: Chefs"].tap() }
        app.terminate()
    }

    func testOrdinary() { walk("overflow, ordinary", plain: false, animations: true) }
    func testNoAnimationWait() { walk("overflow, no animation wait", plain: false, animations: false) }
    func testPlainMenu() { walk("plain menu, ordinary", plain: true, animations: true) }
}
