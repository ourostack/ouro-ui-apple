import OuroHX
import OuroHXTesting
import XCTest

final class NavigationPageClaims: GalleryPageClaims {
    override class var page: String { "navigation" }

    @MainActor override class func voiceOver(_ app: XCUIApplication) {
        // A badge is read after the label, and the open conversation is selected.
        XCTAssertTrue(app.buttons["Inbox, 12"].exists, "navigation: the badge is not read after the label")
        XCTAssertTrue(app.buttons["Ana Lind, unread, 9:41 AM, Lunch?"].isSelected, "navigation: the open conversation is not selected")
        let ben = app.buttons["Ben Okoye, Yesterday, See you then"]
        ben.tap()
        XCTAssertTrue(ben.isSelected, "navigation: pressing a conversation does not open it")
    }

    /// Conversation rows draw `OuroAvatar` initials (`AL`, `BO`, `CP`) in a fixed-size tile (see
    /// `AvatarsPageClaims.excuse`). VoiceOver never reads them; the row button carries the full spoken name.
    @MainActor override class func excuse(_ app: XCUIApplication) -> ((XCUIAccessibilityAuditIssue) -> Bool)? {
        { issue in issue.auditType == .dynamicType && (issue.element.map { $0.label.range(of: "^[A-Z]{1,2}$", options: .regularExpression) != nil } ?? false) }
    }
}
