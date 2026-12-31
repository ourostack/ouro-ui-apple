import OuroHXTesting
import XCTest

final class AppScreenPageClaims: GalleryPageClaims {
    override class var page: String { "screen" }

    @MainActor override class func voiceOver(_ app: XCUIApplication) {
        for name in ["Add 2 photos", "Delete 3 photos", "Send", "Remind me later", "Skip"] {
            XCTAssertTrue(app.buttons[name].isEnabled, "screen: no button named \"\(name)\" to press")
        }
        app.buttons["Add 2 photos"].tap()
        XCTAssertTrue(app.buttons["Delete 5 photos"].waitForExistence(timeout: 4), "screen: a press didn't change the screen")
        app.buttons["Send"].tap()
        XCTAssertTrue(app.buttons["Sent"].waitForExistence(timeout: 4), "screen: a press didn't change the button")
        XCTAssertFalse(app.buttons["Sent"].isEnabled, "screen: the button the app turned off can still be pressed")
    }

    /// A busy button hides its words behind the spinner, and the audit measures them as if they showed. `BusyButtonTests`
    /// measures the spinner itself, in every tone and variant.
    @MainActor override class func excuse(_ app: XCUIApplication) -> ((XCUIAccessibilityAuditIssue) -> Bool)? {
        { $0.auditType == .contrast && $0.element?.label == "Saving" }
    }
}
