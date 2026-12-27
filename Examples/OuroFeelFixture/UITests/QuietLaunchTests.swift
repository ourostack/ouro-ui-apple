import OuroFeel
import XCTest

/// An app launched by a test that links Ouro Feel starts without Xcode's copy of its log, which could hold up its main
/// thread on a busy Mac (#559). Nothing here asks for it: `Sources/OuroFeelLaunch` does, when the test bundle loads.
@MainActor
final class QuietLaunchTests: XCTestCase {
    func testEveryLaunchLeavesOutXcodesCopyOfTheLog() {
        let app = XCUIApplication()
        app.launchEnvironment["OURO_FEEL_KEPT"] = "1"
        app.launch()
        XCTAssertEqual(app.launchEnvironment["OS_ACTIVITY_DT_MODE"], "NO", "the app went out with Xcode's copy of its log on")
        XCTAssertEqual(app.launchEnvironment["OURO_FEEL_KEPT"], "1", "the test's own environment is kept")
    }
}
