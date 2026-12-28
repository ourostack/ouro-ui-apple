import OuroFeel
import XCTest

@MainActor final class TapTests: XCTestCase {
    func testATappedAnswerOpensTheChat() {
        continueAfterFailure = true
        let app = XCUIApplication(), sample = "http://127.0.0.1:4173"
        app.launchArguments = ["-fresh", "YES", "-looked", "YES", "-kvms", "(\"\(sample)\")", "-tailnet", "(\"http://127.0.0.1:9\")"]
        app.launch()
        let ask = app.buttons["Ask Housesitter"].firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 60))
        ask.tap()
        let kinds = [XCUIElement.ElementType.textView, .textField].map(\.rawValue)
        let box = app.descendants(matching: .any).matching(NSPredicate(format: "elementType IN %@", kinds)).firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 20))
        box.tap()
        box.typeText("hello")
        app.buttons["Send"].firstMatch.tap()
        app.launchArguments = []
        let feel = OuroFeel(app)
        feel.expect(feel.notificationOpens(in: "bot.ouro.housesitter", payload: ["kind": "answer"], landing: box))
    }
}
