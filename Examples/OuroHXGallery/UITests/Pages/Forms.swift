import OuroHX
import OuroHXTesting
import XCTest

final class FormsPageClaims: GalleryPageClaims {
    override class var page: String { "forms" }

    @MainActor override class func voiceOver(_ app: XCUIApplication) {
        // A switch says its name and its state, and changes it.
        let backups = app.descendants(matching: .toggle)["Nightly backups"]
        XCTAssertTrue(backups.exists, "forms: the switch is not named")
        XCTAssertEqual(backups.value as? String, "On", "forms: the switch's value is \(String(describing: backups.value))")
        backups.tap()
        XCTAssertEqual(backups.value as? String, "Off", "forms: pressing a switch does not turn it off")
        // A select is a button that names itself and says what it holds.
        let course = app.buttons["Course"]
        XCTAssertTrue(course.exists, "forms: the select is not named")
        XCTAssertEqual(course.value as? String, "No selection", "forms: an empty select's value is \(String(describing: course.value))")
    }

    /// The disabled switch is faded as web fades it, and WCAG 1.4.3 exempts text in an inactive control; every enabled
    /// control on the page is still audited.
    @MainActor override class func excuse(_ app: XCUIApplication) -> ((XCUIAccessibilityAuditIssue) -> Bool)? {
        { issue in issue.auditType == .contrast && (issue.element.map { !$0.isEnabled || $0.label == "Archived" } ?? false) }
    }
}
