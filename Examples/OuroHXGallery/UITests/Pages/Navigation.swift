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
}
