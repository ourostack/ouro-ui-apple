import OuroHX
import OuroHXTesting
import XCTest

final class TabsPageClaims: GalleryPageClaims {
    override class var page: String { "tabs" }

    @MainActor override class func voiceOver(_ app: XCUIApplication) {
        // A tab is a button, the selected one selected; pressing another shows its panel.
        let method = app.buttons["Method"]
        XCTAssertTrue(method.exists, "tabs: no Method tab")
        XCTAssertTrue(app.buttons["Ingredients"].isSelected, "tabs: the first tab is not selected")
        method.tap()
        XCTAssertTrue(method.isSelected, "tabs: pressing a tab does not select it")
        XCTAssertTrue(app.staticTexts["Boil, drain, toss."].exists, "tabs: the panel did not change")
    }

    /// The disabled tab is faded as web fades it; WCAG 1.4.3 exempts text in an inactive control.
    @MainActor override class func excuse(_ app: XCUIApplication) -> ((XCUIAccessibilityAuditIssue) -> Bool)? {
        { issue in issue.auditType == .contrast && (issue.element.map { !$0.isEnabled } ?? false) }
    }
}
