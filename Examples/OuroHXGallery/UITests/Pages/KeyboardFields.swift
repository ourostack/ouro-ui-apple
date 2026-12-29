import OuroFeel
import XCTest

final class KeyboardFieldsPageClaims: GalleryPageClaims {
    override class var page: String { "keyboardfields" }

    @MainActor override class func voiceOver(_ app: XCUIApplication) {
        for name in ["Email", "Servings"] {
            XCTAssertTrue(app.textFields.matching(NSPredicate(format: "label == %@", name)).firstMatch.exists, "keyboardfields: no field named \(name)")
        }
    }

    /// The text field page's excuse: a one-line field scrolls sideways, which the audit reads as clipped.
    @MainActor override class func excuse(_ app: XCUIApplication) -> ((XCUIAccessibilityAuditIssue) -> Bool)? {
        TextFieldsPageClaims.excuse(app)
    }
}

@MainActor
final class KeyboardFieldTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = true }

    /// #765: on a page that scrolls, the field being typed in is all above the keyboard, its box and its description or
    /// error too, at the default text size and a larger one.
    func testAFieldLowOnAPageIsAllAboveTheKeyboard() {
        for size in [nil, "UICTContentSizeCategoryAccessibilityL"] as [String?] {
            for name in ["Email", "Servings"] {
                let what = "\(name) at \(size ?? "the default size")"
                let app = XCUIApplication()
                app.launchArguments = ["-theme", "pearl", "-page", "keyboardfields", "-scheme", "light"]
                if let size { app.launchArguments += ["-UIPreferredContentSizeCategoryName", size] }
                app.launch()
                let field = app.textFields.matching(NSPredicate(format: "label == %@", name)).firstMatch
                XCTAssertTrue(field.waitForExistence(timeout: 20), "\(what): no field")
                field.tap()
                let keyboard = app.keyboards.firstMatch
                XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "\(what): the keyboard is not up")
                // Without this element the check has nothing to judge, and would pass whatever is covered.
                let painted = app.descendants(matching: .any).matching(NSPredicate(format: "value BEGINSWITH %@", "ouro.painted.field ")).firstMatch
                XCTAssertTrue(painted.waitForExistence(timeout: 10), "\(what): the focused field does not say what it paints")
                var last = "", still = 0
                for _ in 0..<16 where still < 2 {
                    let now = painted.value as? String ?? ""
                    still = now == last ? still + 1 : 0
                    last = now
                    Thread.sleep(forTimeInterval: 0.3)
                }
                let shot = XCTAttachment(screenshot: app.screenshot())
                shot.name = "keyboard, \(what)"
                shot.lifetime = .keepAlways
                add(shot)
                print("READING \(what): keyboard \(keyboard.frame) painted \(painted.value ?? "none") label \(painted.label)")
                for line in app.debugDescription.split(separator: "\n") where line.contains("Keyboard") || line.contains("SystemInput") || line.contains("Window") { print("READING \(what): \(line)") }
                let feel = OuroFeel(app)
                feel.expect(feel.clearOfChrome())
            }
        }
    }
}
