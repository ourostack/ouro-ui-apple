import OuroFeel
import XCTest

@MainActor
final class SayAndCrashTests: XCTestCase {
    func testAsOuroFeelLaunchesIt() { say("feel", asking: nil) }
    func testWithTheCopyAskedFor() { say("copy", asking: "YES") }

    private func say(_ name: String, asking: String?) {
        let app = XCUIApplication()
        app.launchEnvironment["PROOF"] = name
        if let asking { app.launchEnvironment["OS_ACTIVITY_DT_MODE"] = asking }
        app.launch()
        _ = app.wait(for: .notRunning, timeout: 60)
    }
}
