import OuroHXTesting
import XCTest

/// PROBE, never merge: a short sheet the keyboard lifts beside a shut iPhone Duo's clock, and then lets down again.
@MainActor final class SheetSlidesProbe: XCTestCase {
    func testSlides() throws {
        continueAfterFailure = true
        let hinge = try OuroDuoHinge()
        try hinge.set(.closed)
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-page", "sheet", "-scheme", "light", "-sheetKeyboard", "1",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        app.launch()
        let keyboard = app.keyboards.firstMatch, action = app.buttons["Create cookbook"].firstMatch
        let field = app.descendants(matching: .any)["sheet.name"].firstMatch
        func say(_ when: String) throws {
            print("SLIDE-TEST \(when): keyboard \(keyboard.exists ? "\(keyboard.frame)" : "-"), field \(field.exists ? "\(field.frame)" : "-"), action \(action.exists ? "\(action.frame)" : "-")")
            try hinge.shot(when.replacingOccurrences(of: " ", with: "-"))
        }
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        if !keyboard.waitForExistence(timeout: 10) { field.tap(); _ = keyboard.waitForExistence(timeout: 10) }
        sleep(2)
        try say("keyboard up")
        let from = field.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 1.3))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 330)), withVelocity: 600, thenHoldForDuration: 0.1)
        sleep(3)
        try say("after dragging down")
        if keyboard.exists { keyboard.buttons.matching(NSPredicate(format: "label IN {'return', 'Return', 'Done', 'done'}")).firstMatch.tap(); sleep(3); try say("after return") }
        XCTFail("PROBE: failing on purpose, so the film is kept")
    }
}
