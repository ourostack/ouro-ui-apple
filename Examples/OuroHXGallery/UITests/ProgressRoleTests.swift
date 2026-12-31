#if os(macOS)
import XCTest

@MainActor
final class ProgressRoleTests: XCTestCase {
    func testProgressBarsHaveTheirOwnRole() {
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-page", "loading", "-scheme", "light"]
        app.launch()
        defer { app.terminate() }

        let scroll = app.scrollViews.firstMatch
        guard scroll.waitForExistence(timeout: 30) else {
            return XCTFail("The loading page never showed its scroll view")
        }
        for name in ["Uploading photos", "Preparing your cookbook"] {
            let bars = app.progressIndicators.matching(NSPredicate(format: "label == %@", name))
            let bar = bars.firstMatch
            for _ in 0..<6 {
                if bar.waitForExistence(timeout: 1) { break }
                scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                    .scroll(byDeltaX: 0, deltaY: -200)
            }
            guard bar.waitForExistence(timeout: 5) else {
                return XCTFail("\(name): the bar has no progress role after scrolling the page")
            }
            XCTAssertEqual(bars.count, 1, "\(name): the bar must read once")
            XCTAssertGreaterThan(bar.frame.width, 0)
            XCTAssertGreaterThan(bar.frame.height, 0)
        }
    }
}
#endif
