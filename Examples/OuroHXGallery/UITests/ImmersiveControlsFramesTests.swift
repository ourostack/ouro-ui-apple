import UIKit
import XCTest

/// Controls over four pictures that fill an iPad's screen (`-immersiveQuarters 1`), turned each way.
@MainActor
final class ImmersiveControlsFramesTests: XCTestCase {
    /// The two at the top stand under the status bar however the iPad is held, though the system tells some or all of
    /// them nothing about it (#766), and the two at the foot gain no space for a bar that isn't theirs. It turns while the
    /// pictures are up, and once more to where it began.
    func testEveryQuarterOfAnIPadKeepsItsControlsClearOfTheStatusBar() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Only an iPad's status bar is read from its window")
        defer { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-immersiveQuarters", "1"]
        app.launch()
        XCTAssertTrue(app.buttons["immersive.quarter.foot-right.close"].waitForExistence(timeout: 30), "the four pictures didn't open")
        for (held, side) in [("upright", UIDeviceOrientation.portrait), ("on one side", .landscapeLeft), ("upside down", .portraitUpsideDown),
                             ("on the other side", .landscapeRight), ("upright again", .portrait)] {
            XCUIDevice.shared.orientation = side
            XCTAssertTrue(becomes(within: 15) { (app.frame.width > app.frame.height) == side.isLandscape }, "\(held): the window didn't turn")
            for place in ["top-left", "top-right", "foot-left", "foot-right"] {
                let close = app.buttons["immersive.quarter.\(place).close"], picture = app.descendants(matching: .any)["immersive.quarter.\(place)"]
                // The bar is 32 points tall on a 13-inch iPad Pro. A picture's own top gives 8.
                let expected: CGFloat = place.hasPrefix("top") ? 32 : 8
                XCTAssertTrue(becomes(within: 5) { abs(close.frame.minY - picture.frame.minY - expected) <= 1 },
                              "\(held): \(place)'s Close is \(close.frame) in a picture at \(picture.frame), not \(expected) points down it")
                if place.hasPrefix("top") { XCTAssertEqual(picture.frame.minY, 0, accuracy: 0.5, "\(held): \(place) doesn't reach the screen's top") }
            }
        }
    }

    /// Whether `condition` holds before `seconds` are up, looked at every quarter of a second.
    private func becomes(within seconds: TimeInterval, _ condition: () -> Bool) -> Bool {
        let end = Date.now.addingTimeInterval(seconds)
        while !condition() {
            if Date.now > end { return false }
            RunLoop.current.run(until: Date.now.addingTimeInterval(0.25))
        }
        return true
    }
}
