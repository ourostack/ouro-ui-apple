import UIKit
import XCTest

/// Controls over four pictures that fill an iPad's screen (`-immersiveQuarters 1`), each way it is held.
@MainActor
final class ImmersiveControlsFramesTests: XCTestCase {
    /// The two at the top stand below the status bar, though the system tells some of them nothing about it (#766), and
    /// the two at the foot gain no space for a bar that isn't theirs.
    func testEveryQuarterOfAnIPadKeepsItsControlsClearOfTheStatusBar() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "The status bar is reported in the wrong place on an iPad only")
        defer { XCUIDevice.shared.orientation = .portrait }
        for (held, side) in [("upright", UIDeviceOrientation.portrait), ("on its left", .landscapeLeft), ("on its right", .landscapeRight),
                             ("upside down", .portraitUpsideDown)] {
            XCUIDevice.shared.orientation = side
            let app = XCUIApplication()
            app.launchArguments = ["-immersiveQuarters", "1"]
            app.launch()
            defer { app.terminate() }
            for place in ["top-left", "top-right", "foot-left", "foot-right"] {
                let close = app.buttons["immersive.quarter.\(place).close"], picture = app.descendants(matching: .any)["immersive.quarter.\(place)"]
                guard close.waitForExistence(timeout: 30), picture.exists else {
                    XCTFail("\(held): \(place) has no picture with a Close button")
                    continue
                }
                if side.isLandscape { XCTAssertGreaterThan(app.frame.width, app.frame.height, "\(held): the window didn't turn") }
                let gap = close.frame.minY - picture.frame.minY
                if place.hasPrefix("top") {
                    XCTAssertEqual(picture.frame.minY, 0, accuracy: 0.5, "\(held): \(place) doesn't reach the screen's top")
                    // The bar is 32 points tall on a 13-inch iPad Pro, and the controls stand 8 below it.
                    XCTAssertEqual(gap, 40, accuracy: 1, "\(held): \(place)'s Close isn't 8 points below the status bar")
                } else {
                    XCTAssertEqual(gap, 8, accuracy: 1, "\(held): \(place)'s Close isn't 8 points below its picture's top")
                }
            }
        }
    }
}
