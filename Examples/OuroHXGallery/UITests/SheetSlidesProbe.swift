import OuroHXTesting
import XCTest

/// PROBE, never merge: a full-height sheet opening, dragged and closing on a shut iPhone Duo. It fails at its end on
/// purpose, because Xcode keeps the film of a failed test only.
@MainActor final class SheetSlidesProbe: XCTestCase {
    func testSlides() throws {
        continueAfterFailure = true
        let hinge = try OuroDuoHinge()
        try hinge.set(.closed)
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-page", "sheet", "-scheme", "light", "-sheetDetent", "large",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        app.launch()
        let open = app.buttons["sheet.open"].firstMatch, close = app.buttons["Close"].firstMatch
        func show(_ name: String) {
            XCTAssertTrue(open.waitForExistence(timeout: 20))
            sleep(2)
            print("SLIDE-TEST \(name): open at \(Date())")
            open.tap()
            XCTAssertTrue(close.waitForExistence(timeout: 10), "\(name): the sheet did not open")
            sleep(2)
        }
        func pull(_ points: CGFloat, _ speed: XCUIGestureVelocity) {
            let start = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 90, dy: close.frame.midY))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: points)), withVelocity: speed, thenHoldForDuration: 0.6)
        }
        show("closed by its button")
        try hinge.shot("at-rest")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 10))
        show("pulled a little, then let go")
        pull(110, 150)
        sleep(2)
        print("SLIDE-TEST after the small pull: still open \(close.exists), Save \(app.buttons["Save"].firstMatch.exists ? "\(app.buttons["Save"].firstMatch.frame)" : "-")")
        try hinge.shot("after-a-small-pull")
        if !close.exists { show("pulled away, after the small pull closed it") }
        pull(520, 300)
        sleep(2)
        print("SLIDE-TEST after the long pull: still open \(close.exists)")
        app.terminate()
        // No detent, a field with focus: the keyboard lifts the sheet. Its button then says whether the sides are even.
        app.launchArguments = ["-theme", "pearl", "-page", "sheet", "-scheme", "light",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        app.launch()
        show("lifted by the keyboard")
        let keyboard = app.keyboards.firstMatch, action = app.buttons["Create cookbook"].firstMatch
        func say(_ when: String) {
            print("SLIDE-TEST \(when): keyboard \(keyboard.exists ? "\(keyboard.frame)" : "-"), Close \(close.frame), action \(action.exists ? "\(action.frame)" : "-")")
        }
        if !keyboard.waitForExistence(timeout: 10) { app.descendants(matching: .any)["sheet.name"].firstMatch.tap(); _ = keyboard.waitForExistence(timeout: 10) }
        sleep(2)
        say("keyboard up")
        try hinge.shot("keyboard-up")
        // Command-K hides and shows the simulator's keyboard only from its own menu, so the gesture that puts it down is used.
        let from = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 120, dy: keyboard.exists ? keyboard.frame.minY - 20 : 300))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 330)), withVelocity: 600, thenHoldForDuration: 0.1)
        sleep(3)
        say("after dragging the keyboard down")
        try hinge.shot("keyboard-down")
        XCTFail("PROBE: failing on purpose, so the film is kept")
    }
}
