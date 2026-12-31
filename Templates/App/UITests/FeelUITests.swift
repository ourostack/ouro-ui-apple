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
        let paper = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Your idea' AND elementType IN %@",
                                                                         [XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue]))
        // The paper, or the line in its place while the board is behind with its answers.
        let up = paper.firstMatch.waitForExistence(timeout: 60)
            || app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'shut for now'")).firstMatch.exists
        XCTAssertTrue(up, "the board never came up")
        // Tells only: it has whatever made-up ideas are on the board that day.
        for result in feel.look(on: "ideas") { feel.record(result) }
    }
}
