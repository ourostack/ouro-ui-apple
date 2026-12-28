import OuroFeel
import OuroHXTesting
import XCTest

/// `feel.tap` on the More menu iOS puts in a crowded bar, on an iPhone Duo folded shut (CI's Duo job). While a bar's menu is
/// open on iOS 27, XCTest waits 60 seconds for animations that never end, after the tap that opens it and again after the
/// one that picks from it (#640).
@MainActor
final class FeelMenuTests: XCTestCase {
    func testTheMoreMenuOpensAndPicksWithoutTheLongWait() throws {
        guard ProcessInfo.processInfo.environment["OURO_DUO_POSTURE_DIR"] != nil else {
            throw XCTSkip("Needs an iPhone Duo and ouro-devicehub serve; CI's Duo job runs it.")
        }
        try OuroDuoHinge().set(.closed)
        let app = XCUIApplication()
        app.launchArguments = ["-crowdedBar", "1"]
        app.launch()
        let feel = OuroFeel(app)
        let more = app.buttons["BottomOverflowBarButtonItem"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 30), "no More menu in the bar: \(app.debugDescription)")
        let start = Date()
        feel.tap(more)
        feel.tap(app.buttons["Button 8"].firstMatch)
        let picked = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Pressed: Button 8'"), object: app.staticTexts["bar.pressed"])
        XCTAssertEqual(XCTWaiter.wait(for: [picked], timeout: 10), .completed, app.debugDescription)
        let took = Date().timeIntervalSince(start)
        print("Opened the More menu and picked from it in \(String(format: "%.1f", took)) s")
        // One of XCTest's waits is 60 seconds, so a slow runner passes and a single wait fails.
        XCTAssertLessThan(took, 60, "opening the More menu and picking from it waited for animations that never end")
    }

    func testZOrdinaryTapsControl() throws {
        guard ProcessInfo.processInfo.environment["OURO_DUO_POSTURE_DIR"] != nil else {
            throw XCTSkip("Needs an iPhone Duo and ouro-devicehub serve; CI's Duo job runs it.")
        }
        try OuroDuoHinge().set(.closed)
        let app = XCUIApplication()
        app.launchArguments = ["-crowdedBar", "1"]
        app.launch()
        let more = app.buttons["BottomOverflowBarButtonItem"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 30), "no More menu in the bar: \(app.debugDescription)")
        let start = Date()
        more.tap()
        app.buttons["Button 8"].firstMatch.tap()
        let picked = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Pressed: Button 8'"), object: app.staticTexts["bar.pressed"])
        XCTAssertEqual(XCTWaiter.wait(for: [picked], timeout: 10), .completed, app.debugDescription)
        let took = Date().timeIntervalSince(start)
        print("CONTROL opened the More menu and picked from it in \(String(format: "%.1f", took)) s")
        // One of XCTest's waits is 60 seconds, so a slow runner passes and a single wait fails.
        XCTAssertLessThan(took, 60, "opening the More menu and picking from it waited for animations that never end")
    }
}
