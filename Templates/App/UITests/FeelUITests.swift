import OuroFeel
import XCTest

/// Ouro Feel on every screen. Add each new screen here.
@MainActor
final class FeelUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    func testEveryScreen() {
        let app = XCUIApplication()
        app.launch()
        let feel = OuroFeel(app)
        feel.expect(feel.nothingOpensUnasked())
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 60), "the first screen never came up")
        feel.expect(feel.look(on: "home"))
        // Tells, and never fails the test. It leaves Settings open.
        feel.record(feel.hasAWayToSendAnIdea(through: ["Settings"]))
        feel.expect(feel.look(on: "settings"))
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Got an idea?'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Everyone can see your idea, without your name."].waitForExistence(timeout: 60), "the board never came up")
        feel.expect(feel.look(on: "ideas"))
    }
}
