#if os(macOS)
import XCTest

@MainActor
final class ProgressRoleTests: XCTestCase {
    func testProgressBarsHaveTheirOwnRole() {
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-page", "loading", "-scheme", "light"]
        app.launch()
        defer { app.terminate() }

        for name in ["Uploading photos", "Preparing your cookbook"] {
            let bars = app.progressIndicators.matching(NSPredicate(format: "label == %@", name))
            let bar = bars.firstMatch
            XCTAssertTrue(bar.waitForExistence(timeout: 30), "\(name): the bar has no progress role")
            XCTAssertEqual(bars.count, 1, "\(name): the bar must read once")
            XCTAssertGreaterThan(bar.frame.width, 0)
            XCTAssertGreaterThan(bar.frame.height, 0)
        }
    }
}
#endif
