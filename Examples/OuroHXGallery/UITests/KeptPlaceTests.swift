import OuroHX
import XCTest

/// With `-swapLayouts 1` the gallery's Swap button moves the page from tabs to a navigation stack and back, as an app
/// does when an iPad window gets wider or an iPhone Duo is opened. The Duo itself is FoldPostureTests'.
@MainActor
final class KeptPlaceTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func launch(_ page: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-page", page, "-scheme", "light", "-swapLayouts", "1"]
        app.launch()
        XCTAssertTrue(app.buttons["gallery.swap"].waitForExistence(timeout: 20))
        return app
    }

    /// Typing goes on where it was, mid-word, in each layout.
    func testTheCaretStaysWhereItWasWhenTheLayoutIsSwapped() {
        let app = launch("textfields")
        let field = app.textFields["Email, required"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        for _ in ".com" { field.typeKey(.leftArrow, modifierFlags: []) }
        field.typeText("a")
        XCTAssertEqual(field.value as? String, "cook@examplea.com", "the caret should start mid-word")
        for (letter, value) in [("b", "cook@exampleab.com"), ("c", "cook@exampleabc.com")] {
            app.buttons["gallery.swap"].tap()
            let focused = app.textFields.matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
            XCTAssertTrue(focused.waitForExistence(timeout: 10), "\(letter): no field has the keyboard after the swap")
            XCTAssertEqual(focused.label, field.label)
            focused.typeText(letter)
            XCTAssertEqual(focused.value as? String, value, "typed after the swap, \(letter) should land at the caret")
        }
    }

    func testThePageStaysWhereItWasScrolledWhenTheLayoutIsSwapped() throws {
        let app = launch("items")
        app.swipeUp(velocity: .slow)
        sleep(2)
        let height = app.windows.firstMatch.frame.height
        // Words near the top of the page, clear of both layouts' bars.
        let words = try XCTUnwrap(app.staticTexts.allElementsBoundByIndex.first { $0.frame.minY > height * 0.25 && $0.frame.maxY < height * 0.6 && !$0.label.isEmpty })
        let (label, start) = (words.label, words.frame.minY)
        let nth = app.staticTexts.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex.firstIndex { $0.frame.minY == start } ?? 0
        func now() -> CGFloat { app.staticTexts.matching(NSPredicate(format: "label == %@", label)).element(boundBy: nth).frame.minY }
        app.buttons["gallery.swap"].tap()
        sleep(2)
        // The two layouts' bars differ in height, by no more than a large title.
        XCTAssertEqual(now(), start, accuracy: 110, "\"\(label)\" moved when the layout was swapped")
        app.buttons["gallery.swap"].tap()
        sleep(2)
        XCTAssertEqual(now(), start, accuracy: 8, "\"\(label)\" is not back where it was")
    }
}
