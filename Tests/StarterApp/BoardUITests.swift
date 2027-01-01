import OuroFeel
import XCTest

/// "Got an idea?" in an app from the starter, with nothing added by hand. `scripts/starter-app.sh` puts this beside the app's own tests.
@MainActor
final class BoardUITests: XCTestCase {
    private let patience: TimeInterval = 60

    private func shows(_ app: XCUIApplication, _ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    private func proof(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        (shot.name, shot.lifetime) = (name, .keepAlways)
        add(shot)
    }

    private func openTheBoard() -> (app: XCUIApplication, paper: XCUIElement) {
        let app = XCUIApplication()
        app.launch()
        let feel = OuroFeel(app)
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: patience))
        proof(app, "1-home")
        let way = feel.hasAWayToSendAnIdea(through: ["Settings"])
        XCTAssertTrue(way.passed, way.text)
        proof(app, "2-settings")
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Got an idea?'")).firstMatch.tap()
        let kinds = [XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue]
        let paper = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Your idea' AND elementType IN %@", kinds)).firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: patience), "there's nothing to write on")
        proof(app, "3-board")
        return (app, paper)
    }

    func testTheRowOpensTheBoard() {
        continueAfterFailure = false
        _ = openTheBoard()
    }

    /// Writes to the live service, on the board for made-up ideas, so only a run that asks for it does this.
    func testAnIdeaIsSentAndTakenDown() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["STARTER_SENDS_AN_IDEA"] == "yes", "it writes to the live service")
        continueAfterFailure = false
        let (app, paper) = openTheBoard()
        paper.tap()
        paper.typeText("a made-up idea from the starter")
        XCTAssertTrue(shows(app, "Cloudflare's AI reads it first.").waitForExistence(timeout: patience), "it doesn't say whose AI reads it")
        proof(app, "4-written")
        let send = app.buttons["Send"].firstMatch
        for _ in 0..<5 where !send.isHittable { app.swipeUp() }
        send.tap()
        XCTAssertTrue(app.staticTexts["Yours"].waitForExistence(timeout: patience), "it isn't under Yours")
        proof(app, "5-sent")
        let down = app.buttons["Take it down"].firstMatch
        XCTAssertTrue(down.waitForExistence(timeout: patience))
        for _ in 0..<5 where !down.isHittable { app.swipeUp() }
        down.tap()
        XCTAssertTrue(app.staticTexts["Yours"].waitForNonExistence(timeout: patience), "it wasn't taken down")
        proof(app, "6-taken-down")
    }
}
