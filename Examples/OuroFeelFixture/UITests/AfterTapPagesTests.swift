import OuroFeel
import XCTest

@MainActor
final class AfterTapPagesTests: XCTestCase {
    /// The build with the faults as the main job, and the one without them as a first run, so one report shows both.
    func testSaveBeforeAndAfterTheTap() {
        for (bug, name) in [("1", "Main job"), ("0", "First run")] {
            let app = XCUIApplication()
            app.launchArguments = ["-page", "after-tap", "-bug", bug]
            app.launch()
            let feel = OuroFeel(app)
            feel.expect(feel.savePage("\(name) 1: Pick one"))
            app.buttons["after.send"].tap()
            XCTAssertTrue(app.buttons["Not now"].waitForExistence(timeout: 10))
            feel.expect(feel.savePage("\(name) 2: Sent"))
            app.terminate()
        }
    }
}
