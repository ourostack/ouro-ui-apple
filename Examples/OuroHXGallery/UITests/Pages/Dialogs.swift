import OuroHX
import OuroHXTesting
import XCTest

final class DialogsPageClaims: GalleryPageClaims {
    override class var page: String { "dialogs" }

    @MainActor override class func voiceOver(_ app: XCUIApplication) {
        // A confirmation names the action, and Cancel closes it without doing it.
        app.buttons["Delete recipe"].tap()
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 5), "dialogs: the confirm button is not named for its action")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Delete recipe"].waitForExistence(timeout: 5), "dialogs: Cancel did not close the dialog")
        XCTAssertFalse(app.staticTexts["Recipe deleted."].exists, "dialogs: Cancel ran the action")
    }
}
