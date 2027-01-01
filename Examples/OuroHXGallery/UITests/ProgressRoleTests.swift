#if os(macOS)
import XCTest

@MainActor
final class ProgressRoleTests: XCTestCase {
    func testProgressBarsHaveTheirOwnRole() {
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-page", "loading", "-scheme", "light", "-anchor", "bottom"]
        app.launch()
        defer { app.terminate() }

        let samples: [(name: String, role: XCUIElement.ElementType)] = [
            ("Uploading photos", .progressIndicator),
            ("Preparing your cookbook", .activityIndicator),
        ]
        for (name, role) in samples {
            let bars = app.descendants(matching: role).matching(NSPredicate(format: "label == %@", name))
            let bar = bars.firstMatch
            guard bar.waitForExistence(timeout: 30) else {
                return XCTFail("\(name): the bar has no progress role at the bottom of the page\n\(app.debugDescription)")
            }
            XCTAssertEqual(bars.count, 1, "\(name): the bar must read once")
            XCTAssertGreaterThan(bar.frame.width, 0)
            XCTAssertGreaterThan(bar.frame.height, 0)
        }
    }
}
#endif
