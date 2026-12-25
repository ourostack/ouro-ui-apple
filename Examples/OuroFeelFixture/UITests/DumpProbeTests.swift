import XCTest
@MainActor final class DumpProbeTests: XCTestCase {
    func testDump() throws {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for kind in ["none", "sheet", "uikit", "cover", "alert", "dialog", "popover", "permission"] {
            let app = XCUIApplication()
            app.launchArguments = ["-page", "unasked", "-bug", kind == "none" ? "0" : "1", "-kind", kind]
            app.launch(); sleep(5)
            print("<<<DUMP \(kind)\n\(app.debugDescription)\nSPRINGBOARD alerts \(springboard.alerts.count)\nDUMP>>>")
            app.terminate()
        }
    }
}
