import OuroFeel
import XCTest

/// `feel.tap` on a system menu, on the lane that has iOS 27 (CI's Duo job): an open menu there never stops animating, and
/// XCTest waited 60 seconds for it after opening one and again before picking (#640).
@MainActor
final class FeelMenuTests: XCTestCase {
    func testAMenuOpensAndPicksWithoutTheLongWait() {
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-page", "forms", "-scheme", "light"]
        app.launch()
        let feel = OuroFeel(app)
        let course = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Course'")).firstMatch
        XCTAssertTrue(course.waitForExistence(timeout: 30), app.debugDescription)
        let start = Date()
        feel.tap(course)
        feel.tap(app.buttons["Starter"].firstMatch)
        let picked = NSPredicate(format: "label CONTAINS 'Starter' OR value CONTAINS 'Starter'")
        let chosen = XCTNSPredicateExpectation(predicate: picked, object: course)
        XCTAssertEqual(XCTWaiter.wait(for: [chosen], timeout: 10), .completed, app.debugDescription)
        let took = Date().timeIntervalSince(start)
        print("Opened the menu and picked from it in \(String(format: "%.1f", took)) s")
        // One of XCTest's waits is 60 seconds, so a slow runner passes and a single wait fails.
        XCTAssertLessThan(took, 60, "opening a menu and picking from it waited for animations that never end")
    }
}
