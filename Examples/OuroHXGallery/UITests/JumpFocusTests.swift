#if os(macOS)
import XCTest

/// Pressing "Jump to latest" removes it, and so does scrolling to the end, so someone working from the keyboard goes on from
/// the newest message (core's `message-list.spec.json`, #585): Tab reaches what follows the conversation, not the top of the
/// window. `.github/workflows/gallery-mac-presses.yml` runs it with the Mac's keyboard navigation on and off.
@MainActor
final class JumpFocusTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testSpaceOnJumpToLatestMovesTheFocusToTheEndOfTheConversation() {
        let app = launch()
        defer { app.terminate() }
        box(app).click()
        scroll(app, up: true)
        tabToJump(app)
        app.typeKey(XCUIKeyboardKey.space.rawValue, modifierFlags: [])
        expectGoneWithFocusAtTheEnd(app)
    }

    func testScrollingToTheEndKeepsTheFocusOfTheButtonItRemoves() {
        let app = launch()
        defer { app.terminate() }
        box(app).click()
        scroll(app, up: true)
        tabToJump(app)
        scroll(app, up: false)
        expectGoneWithFocusAtTheEnd(app)
    }

    /// A click takes no focus, so it moves none: someone typing goes on typing.
    func testAClickOnJumpToLatestLeavesTheFocusWhereItWas() {
        let app = launch()
        defer { app.terminate() }
        XCTAssertTrue(box(app).isHittable, "the message box is off the window, so a click misses it")
        box(app).click()
        scroll(app, up: true)
        jump(app).click()
        XCTAssertTrue(jump(app).waitForNonExistence(timeout: 5), "a click did not take the reader to the end")
        app.typeText("Still here")
        XCTAssertTrue(shows("Still here", app), "a click moved the focus out of the message box; it is on \(focused(app))")
    }

    /// The space around the words is part of the box: a click there puts you in it, as a click on the words does (#606).
    func testAClickOnTheSpaceAroundTheWordsPutsYouInTheMessageBox() {
        let app = launch()
        defer { app.terminate() }
        // The words' line is 16 points high in a box of 48, so 14 above its middle is inside the box and off the words.
        box(app).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 0, dy: -14)).click()
        app.typeText("In the box")
        XCTAssertTrue(shows("In the box", app), "the click did not reach the message box, \(box(app).frame); the focus is on \(focused(app))")
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-page", "chat", "-scheme", "light", "-chatHeight", "200", "-focusReadout", "1"]
        app.launch()
        XCTAssertTrue(box(app).waitForExistence(timeout: 30), "the Chat page never showed its message box")
        return app
    }

    private func jump(_ app: XCUIApplication) -> XCUIElement { app.buttons["Jump to latest"] }
    private func box(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Message Ouro' AND elementType IN %@", [XCUIElement.ElementType.textField, .textView].map(\.rawValue))).firstMatch
    }

    private func shows(_ text: String, _ app: XCUIApplication) -> Bool {
        XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", text), object: box(app))], timeout: 5) == .completed
    }

    private func scroll(_ app: XCUIApplication, up: Bool) {
        // Over the list: just above the message box, whatever is scrolled into view there.
        let spot = box(app).coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 40, dy: -120))
        for _ in 0..<8 where jump(app).exists != up { spot.scroll(byDeltaX: 0, deltaY: up ? 150 : -400); _ = jump(app).waitForExistence(timeout: 1) }
        if up { XCTAssertTrue(jump(app).exists, "scrolling up never brought \"Jump to latest\"") }
    }

    /// From the message box, which the scroll leaves the keyboard in. Tab from a message instead goes through the rest of
    /// them, which scrolls to the end, where there is no "Jump to latest" to reach.
    private func tabToJump(_ app: XCUIApplication) {
        var walked = [focusedName(in: app)]
        while walked.last != "Jump to latest", walked.count <= 40 {
            app.typeKey(XCUIKeyboardKey.tab.rawValue, modifierFlags: [])
            walked.append(focusedName(in: app))
        }
        XCTAssertEqual(walked.last, "Jump to latest", "forty Tabs never reached it: \(walked)")
    }

    private func expectGoneWithFocusAtTheEnd(_ app: XCUIApplication) {
        XCTAssertTrue(jump(app).waitForNonExistence(timeout: 5), "\"Jump to latest\" stayed")
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = "focus-at-the-end"
        shot.lifetime = .keepAlways
        add(shot)
        print("focus after the jump: \(focused(app))")
        let end = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'ouro.message-list.end' AND hasKeyboardFocus == 1")).firstMatch
        XCTAssertTrue(end.waitForExistence(timeout: 5), "the focus is not at the end of the messages but on \(focused(app))")
        app.typeKey(XCUIKeyboardKey.tab.rawValue, modifierFlags: [])
        app.typeText("Next")
        XCTAssertTrue(shows("Next", app), "Tab after the jump did not go on to the message box; the focus is on \(focused(app))")
        XCTAssertFalse(jump(app).exists, "moving the focus scrolled away from the end")
    }

    private func focused(_ app: XCUIApplication) -> String { focusedName(in: app) }
}
#endif
