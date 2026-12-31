import OuroFeel
import OuroFeelCore
import OuroHXTesting
import XCTest

/// `feel.tap` on the More menu iOS puts in a crowded bar, on an iPhone Duo folded shut (CI's Duo job). On iOS 27, on
/// a screen with tabs, XCTest waits 60 seconds for animations that never end, after the tap that opens such a menu and again
/// after the one that picks from it (#640).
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

    /// Ouro Feel really leaves the app on a Duo, where Home does nothing (#803): the gallery says it went to the background.
    func testFeelLeavesTheAppOnADuo() throws {
        guard ProcessInfo.processInfo.environment["OURO_DUO_POSTURE_DIR"] != nil else {
            throw XCTSkip("Needs an iPhone Duo and ouro-devicehub serve; CI's Duo job runs it.")
        }
        let hinge = try OuroDuoHinge()
        for pose in [OuroDuoHinge.Posture.closed, .open] {
            try hinge.set(pose)
            let app = XCUIApplication()
            app.launchArguments = ["-crowdedBar", "1"]
            app.launch()
            let left = app.staticTexts["bar.left"]
            XCTAssertTrue(left.waitForExistence(timeout: 30), app.debugDescription)
            XCTAssertEqual(left.label, "Left: 0")
            let result = OuroFeel(app).place(across: [.background], read: { app.staticTexts["bar.pressed"].label })
            XCTAssertTrue(result.passed, "\(pose.rawValue): \(result.text)")
            XCTAssertEqual(left.label, "Left: 1", "\(pose.rawValue): the app never went to the background")
            app.terminate()
        }
        try hinge.set(.closed)
    }
}
