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
            print("SLIDE-TEST \(name): window \(app.windows.firstMatch.frame) Close \(close.frame) Save \(app.buttons["Save"].firstMatch.frame)")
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
        XCTFail("PROBE: failing on purpose, so the film is kept")
    }
}
