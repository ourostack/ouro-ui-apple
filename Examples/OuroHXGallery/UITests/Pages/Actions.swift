import XCTest

final class ActionsPageClaims: GalleryPageClaims {
    override class var page: String { "actions" }

    /// The generated button speaks its default label, and the page's list of calls has its title.
    @MainActor override class func voiceOver(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["Add to list"].firstMatch.exists, "actions: no button named \"Add to list\"")
        XCTAssertTrue(app.staticTexts["Calls"].firstMatch.exists, "actions: no title \"Calls\"")
    }
}
