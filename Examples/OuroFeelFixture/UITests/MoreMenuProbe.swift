import OuroFeel
import OuroFeelCore
import OuroHXTesting
import XCTest

@MainActor
final class MoreMenuProbe: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        if ProcessInfo.processInfo.environment["OURO_DUO_POSTURE_DIR"] != nil { try OuroDuoHinge().set(.closed) }
    }

    private func timed<T>(_ what: String, _ step: () -> T) -> T {
        let start = Date()
        defer { print("[probe640] \(what): \(String(format: "%.1f", Date().timeIntervalSince(start))) s") }
        return step()
    }

    private func walk(_ name: String, plain: Bool, fixed: Bool) {
        let app = XCUIApplication()
        app.launchArguments = ["-page", "more", "-bug", "0", "-plain", plain ? "1" : "0"]
        app.launch()
        let feel = OuroFeel(app)
        let more = app.buttons[plain ? "more.plain" : "BottomOverflowBarButtonItem"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 20), app.debugDescription)
        timed("\(name) open") { if fixed { feel.tap(more) } else { more.tap() } }
        let item = app.buttons.matching(NSPredicate(format: "label == %@", plain ? "Chefs" : "Extra 5")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 10), app.debugDescription)
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.lifetime = .keepAlways; shot.name = name; add(shot)
        timed("\(name) pick") { if fixed { feel.tap(item) } else { item.tap() } }
        let opened = app.staticTexts["more.opened"]
        XCTAssertTrue(NSPredicate(format: "label != 'opened: none'").evaluate(with: opened) || {
            Thread.sleep(forTimeInterval: 3); return opened.label != "opened: none" }(), app.debugDescription)
        timed("\(name) tap after") { opened.tap() }
        app.terminate()
    }

    func testAFixedOverflow() { walk("overflow, feel.tap", plain: false, fixed: true) }
    func testBFixedPlain() { walk("plain, feel.tap", plain: true, fixed: true) }
    func testCOverlays() {
        let app = XCUIApplication()
        app.launchArguments = ["-page", "menu"]
        app.launch()
        let feel = OuroFeel(app)
        let result = timed("feel.overlays") { feel.overlays([.button("menu.open", overlay: "Imports", pick: "Chefs")]) }
        print("[probe640] " + result.text)
        XCTAssertTrue(result.passed, result.text)
    }
    func testDWalk() {
        let app = XCUIApplication()
        app.launchArguments = ["-page", "menu"]
        app.launch()
        let feel = OuroFeel(app)
        let result = timed("feel.wayBack") { feel.wayBack(from: [.launch], follow: FeelFollow(prefixes: ["menu."]), depth: 1) }
        print("[probe640] " + result.text)
    }
    func testDOrdinaryPlain() { walk("plain, ordinary", plain: true, fixed: false) }
    func testEOrdinaryOverflow() { walk("overflow, ordinary", plain: false, fixed: false) }
}
