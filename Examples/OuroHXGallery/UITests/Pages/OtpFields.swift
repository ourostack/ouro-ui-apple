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

        // Before anything else has the keyboard, so only the app can have given it.
        app.buttons["Send a new code"].tap()
        let focused = app.textFields.matching(NSPredicate(format: "hasKeyboardFocus == true AND label == %@", "Sign-in code")).firstMatch
        XCTAssertTrue(focused.waitForExistence(timeout: 5), "the app could not give the field the keyboard")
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

        closePad(app)
        app.buttons["Send a new code"].tap()
        XCTAssertFalse((field.value as? String ?? "").contains("1"), "the field kept a code the app cleared")
        XCTAssertTrue(app.staticTexts["Checked once"].exists, "clearing the code completed it")

        paste("654 321", into: field, app)
        expect(field, "654321")
        XCTAssertTrue(app.staticTexts["Checked 2 times"].waitForExistence(timeout: 5), "a pasted code did not complete once")
        keep(app, "one-time code, pasted")

        closePad(app)
        app.buttons["Fill in the code"].tap()
        expect(field, "246810")
        XCTAssertTrue(app.staticTexts["Checked 2 times"].exists, "a code the app set completed it")

        // The app clears this one as it completes: typed, then pasted, where the app's text is empty before and after.
        let pairing = app.textFields.matching(NSPredicate(format: "label == %@", "Pairing code")).firstMatch
        closePad(app)
        pairing.tap()
        pairing.typeText(XCUIKeyboardKey.delete.rawValue + "9")
        XCTAssertTrue(app.staticTexts["Checked 3 times"].waitForExistence(timeout: 5), "a corrected code did not complete once")
        paste("5 6 7 8", into: pairing, app)
        XCTAssertTrue(app.staticTexts["Checked 4 times"].waitForExistence(timeout: 5), "a code pasted after a wrong one did not complete once")
        XCTAssertFalse((pairing.value as? String ?? "").contains("5"), "the field kept a code the app cleared as it completed")
    }

    /// Letters typed between the digits, and a code the app clears as it completes while the next one is being typed, 60 times
    /// each: before #977 was fixed, a digit was lost in some of them. Then a code the app keeps a moment late, which completes once.
    func testNoDigitIsLostWhileTheFieldIsCleaned() {
        for name in ["Type letters between the digits", "Type two wrong codes", "Type a code kept late"] {
            let app = XCUIApplication()
            app.launchArguments = ["-theme", "pearl", "-page", "otpfields", "-scheme", "light", "-typist", "1"]
            app.launch()
            let button = app.buttons[name]
            XCTAssertTrue(button.waitForExistence(timeout: 20))
            button.tap()
            let result = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Wrong ' AND label CONTAINS ' of '")).firstMatch
            XCTAssertTrue(result.waitForExistence(timeout: 180), "\(name): it never finished")
            XCTAssertTrue(result.label.hasPrefix("Wrong 0 of "), "\(name): \(result.label)")
        }
    }

    /// The code fields behind a sheet are still in its window, and leave what is typed in the sheet alone.
    func testACodeFieldBehindASheetLeavesItsFieldsAlone() {
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-page", "otpfields", "-scheme", "light", "-covered", "1"]
        app.launch()
        let open = app.buttons["Pair a speaker"]
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        open.tap()
        for (label, keys) in [("Name", "Ann 12"), ("Pairing code", "3a4")] {
            let field = app.textFields.matching(NSPredicate(format: "label == %@", label)).firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap()
            field.typeText(keys)
            expect(field, label == "Name" ? "Ann 12" : "34")
        }
        XCTAssertTrue(app.staticTexts["Behind: nothing"].exists, "a code field behind the sheet took what was typed in the sheet")
    }

    /// An iPad's number pad is a popover, so the first tap beside it only closes it, in any app.
    private func closePad(_ app: XCUIApplication) {
        let pad = app.popovers.firstMatch
        guard pad.exists else { return }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
        XCTAssertTrue(pad.waitForNonExistence(timeout: 5), "a tap beside the number pad did not close it")
    }

    private func paste(_ words: String, into field: XCUIElement, _ app: XCUIApplication) {
        UIPasteboard.general.string = words
        let paste = app.menuItems["Paste"].firstMatch
        for _ in 0..<3 where !paste.exists {
            closePad(app)
            field.press(forDuration: 1.2)
            _ = paste.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(paste.exists, "no Paste in the field's menu")
        paste.tap()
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
