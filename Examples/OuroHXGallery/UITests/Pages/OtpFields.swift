import UIKit
import XCTest

final class OtpFieldsPageClaims: GalleryPageClaims {
    override class var page: String { "otpfields" }

    @MainActor override class func voiceOver(_ app: XCUIApplication) {
        for name in ["Sign-in code", "Pairing code"] {
            XCTAssertTrue(app.textFields.matching(NSPredicate(format: "label == %@", name)).firstMatch.exists, "otpfields: no field named \(name)")
        }
    }

    /// The text field page's excuse: a one-line field scrolls sideways, which the audit reads as clipped.
    @MainActor override class func excuse(_ app: XCUIApplication) -> ((XCUIAccessibilityAuditIssue) -> Bool)? {
        TextFieldsPageClaims.excuse(app)
    }
}

@MainActor
final class OtpFieldTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    func testACodeIsCleanedAsItIsTypedOrPastedAndCompletesOnce() {
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-page", "otpfields", "-scheme", "light"]
        app.launch()
        let field = app.textFields.matching(NSPredicate(format: "label == %@", "Sign-in code")).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20))

        field.tap()
        field.typeText("12a34")
        expect(field, "1234")
        XCTAssertTrue(app.staticTexts["Checked 0 times"].exists)
        field.typeText("56")
        expect(field, "123456")
        XCTAssertTrue(app.staticTexts["Checked once"].waitForExistence(timeout: 5), "the last digit did not complete the code")
        field.typeText("7")
        expect(field, "123456")
        XCTAssertTrue(app.staticTexts["Checked once"].exists, "a seventh digit completed the code again")
        keep(app, "one-time code, typed")

        app.buttons["Send a new code"].tap()
        let focused = app.textFields.matching(NSPredicate(format: "hasKeyboardFocus == true AND label == %@", "Sign-in code")).firstMatch
        XCTAssertTrue(focused.waitForExistence(timeout: 5), "the app could not give the field the keyboard")
        XCTAssertFalse((field.value as? String ?? "").contains("1"), "the field kept a code the app cleared")
        XCTAssertTrue(app.staticTexts["Checked once"].exists, "clearing the code completed it")

        UIPasteboard.general.string = "654 321"
        let paste = app.menuItems["Paste"].firstMatch
        for _ in 0..<3 where !paste.exists {
            field.press(forDuration: 1.2)
            _ = paste.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(paste.exists, "no Paste in the field's menu")
        paste.tap()
        expect(field, "654321")
        XCTAssertTrue(app.staticTexts["Checked 2 times"].waitForExistence(timeout: 5), "a pasted code did not complete once")
        keep(app, "one-time code, pasted")
    }

    private func expect(_ field: XCUIElement, _ code: String, line: UInt = #line) {
        let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", code), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [shown], timeout: 5), .completed, "the field shows \(field.value ?? "nothing"), not \(code)", line: line)
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
