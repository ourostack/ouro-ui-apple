import XCTest

@MainActor
final class ItemPressTests: XCTestCase {
    func testPaddingMediaAndSeparateAction() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-page", "items", "-scheme", "light", "-item-press-test"]
        app.launch()
        defer { app.terminate() }

        let icon = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Icon row'")).firstMatch
        let picture = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Picture row'")).firstMatch
        let disabled = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Disabled row'")).firstMatch
        let rows = app.staticTexts["item.row.count"]
        let actions = app.staticTexts["item.action.count"]
        XCTAssertTrue(icon.waitForExistence(timeout: 30))
        XCTAssertTrue(picture.exists)
        XCTAssertTrue(disabled.exists)

        func tap(_ point: CGPoint) {
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y)).tap()
        }
        func expect(_ rowCount: Int, _ actionCount: Int) {
            XCTAssertEqual(rows.label, "Row presses: \(rowCount)")
            XCTAssertEqual(actions.label, "Action presses: \(actionCount)")
        }

        tap(CGPoint(x: icon.frame.midX, y: icon.frame.minY - 6))
        expect(1, 0)
        tap(CGPoint(x: icon.frame.midX, y: icon.frame.maxY + 6))
        expect(2, 0)
        tap(CGPoint(x: icon.frame.minX - 36, y: icon.frame.midY))
        expect(3, 0)
        icon.tap()
        expect(4, 0)
        app.buttons["Separate action"].tap()
        expect(4, 1)
        tap(CGPoint(x: picture.frame.minX - 48, y: picture.frame.midY))
        expect(5, 1)
        tap(CGPoint(x: disabled.frame.midX, y: disabled.frame.minY - 6))
        expect(5, 1)
    }
}
