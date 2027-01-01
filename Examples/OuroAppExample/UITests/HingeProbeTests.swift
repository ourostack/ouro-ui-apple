import OuroHXTesting
import XCTest

/// TEMPORARY (#1039).
@MainActor final class HingeProbeTests: XCTestCase {
    func testOrder() throws {
        let hinge = try OuroDuoHinge()
        let app = XCUIApplication()
        app.launchEnvironment["EXAMPLE_PAGE"] = "probe"
        for pose in [OuroDuoHinge.Posture.closed, .partiallyOpen, .open] {
            try hinge.set(pose)
            for _ in 1...3 {
                app.launch()
                XCTAssertTrue(app.staticTexts["probe"].waitForExistence(timeout: 30))
                sleep(2)
                print("PROBE-LAUNCH \(pose): \(app.staticTexts["probe"].label)")
                if pose != .closed { app.terminate() }
            }
            app.terminate()
        }
        app.launch()
        for pose in [OuroDuoHinge.Posture.closed, .open] {
            try hinge.set(pose)
            app.activate()
            sleep(2)
            print("PROBE-MOVED \(pose): \(app.staticTexts["probe"].label)")
        }
    }
}
