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
        // A row is one button; what is in it is pressed on its own.
        let maya = app.buttons["Maya"]
        XCTAssertEqual(maya.value as? String, "6 minutes ago", "screen: the row doesn't say its line")
        app.buttons["Like"].tap()
        XCTAssertTrue(app.staticTexts["3 likes"].waitForExistence(timeout: 4), "screen: the button in the row did nothing")
        XCTAssertEqual(maya.value as? String, "6 minutes ago", "screen: the button in the row opened the row")
        app.staticTexts["3 likes"].tap()
        let isOpen = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Open'"), object: maya)
        XCTAssertEqual(XCTWaiter().wait(for: [isOpen], timeout: 4), .completed, "screen: a tap on the badge in the row didn't open it")
    }

    /// A busy button hides its words behind the spinner, and the audit measures them as if they showed. `BusyButtonTests`
    /// measures the spinner itself, in every tone and variant.
    ///
    /// The row's emoji sits in a fixed 40-point tile, as an avatar's initials do (`AvatarsPageClaims.excuse`), and its colours are
    /// the emoji's own. It is hidden from VoiceOver, but XCUITest lists hidden elements too, so the audit judges it as text.
    /// `ItemFitTests` checks that it stays in its tile at the largest text size, and `aRowsMediaAddsNothingToRead` that nobody hears it.
    @MainActor override class func excuse(_ app: XCUIApplication) -> ((XCUIAccessibilityAuditIssue) -> Bool)? {
        { issue in
            switch issue.element?.label {
            case "Saving": issue.auditType == .contrast
            case "🐸": [.contrast, .dynamicType, .textClipped].contains(issue.auditType)
            default: false
            }
        }
    }
}
