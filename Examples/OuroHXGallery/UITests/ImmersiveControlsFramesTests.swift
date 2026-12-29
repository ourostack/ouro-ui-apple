import UIKit
import XCTest

@MainActor
final class ImmersiveControlsFramesTests: XCTestCase {
    func testLandscapeIPadHalvesKeepClearOfStatusBar() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "This test needs an iPad")
        let device = XCUIDevice.shared
        defer { device.orientation = .portrait }
        for orientation in [UIDeviceOrientation.landscapeLeft, .landscapeRight] {
            device.orientation = orientation
            let app = XCUIApplication()
            app.launchArguments = ["-immersiveHalves", "1"]
            app.launch()
            let left = app.buttons["immersive.half.left"]
            let right = app.buttons["immersive.half.right"]
            XCTAssertTrue(left.waitForExistence(timeout: 10))
            XCTAssertTrue(right.waitForExistence(timeout: 10))
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 10))
            XCTAssertGreaterThan(window.frame.width, window.frame.height)
            for button in [left, right] {
                XCTAssertGreaterThanOrEqual(button.frame.minY, window.frame.minY + 32, "\(orientation): \(button.identifier)")
            }
            app.terminate()
        }
    }
}
