import OuroHXTesting
import XCTest

final class UpdateSurfacePageClaims: GalleryPageClaims {
    override class var page: String { "update" }

    @MainActor override class func voiceOver(_ app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["Updates have not been checked yet."].exists)
        XCTAssertTrue(app.staticTexts["Current, 1.3"].exists)
        XCTAssertTrue(app.staticTexts["Channel, Beta"].exists)
        XCTAssertTrue(app.staticTexts["Checked 9:41 AM"].exists)
        XCTAssertTrue(app.buttons["Go back to 2.0"].exists)
        XCTAssertTrue(app.buttons["View release notes"].exists)
        app.buttons["Check for updates"].tap()
        XCTAssertTrue(app.staticTexts["Update 1.4 is available."].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["What's new in 1.4"].exists)
        app.buttons["Download update"].tap()
        XCTAssertTrue(app.buttons["Relaunch to update"].waitForExistence(timeout: 10))
        app.buttons["Relaunch to update"].tap()
        XCTAssertTrue(app.staticTexts["Updated to 1.4 on this launch."].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["The update check or install failed."].exists)
        app.buttons["Try again"].tap()
        XCTAssertTrue(app.staticTexts["Couldn't check for updates."].waitForExistence(timeout: 10))
    }
}
