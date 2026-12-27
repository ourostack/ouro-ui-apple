#if os(macOS)
import XCTest

/// Pressing "Jump to latest" removes it, and so does scrolling to the end, so someone working from the keyboard goes on from
/// the newest message (core's `message-list.spec.json`, #585): Tab reaches what follows the conversation, not the top of the
/// window. It needs keyboard navigation, a setting of the whole Mac, so it runs only where
/// `.github/workflows/gallery-mac-presses.yml` turned it on.
@MainActor
final class JumpFocusTests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        guard ProcessInfo.processInfo.environment["OURO_KEYBOARD_NAVIGATION"] == "1" else {
            throw XCTSkip("Keyboard navigation is off: the Mac lane turns it on and sets OURO_KEYBOARD_NAVIGATION=1")
        }
    }

    func testSteps() {
        continueAfterFailure = true
        for keep in ["NO", "YES"] {
            for off in [0.0, -14.0] {
                for steps in ["type", "scroll,type", "scroll,jump,type", "type,scroll,jump,type"] {
                    let app = XCUIApplication()
                    app.launchArguments = ["-theme", "pearl", "-page", "chat", "-scheme", "light", "-chatHeight", "200", "-probeKeep", keep]
                    app.launch()
                    guard box(app).waitForExistence(timeout: 30) else { print("TRACE no box"); continue }
                    print("TRACE == keep \(keep) off \(off) \(steps) box \(box(app).frame) before: \(focused(app))")
                    box(app).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 0, dy: off)).click()
                    print("TRACE    click: \(focused(app))")
                    for s in steps.split(separator: ",") {
                        switch s {
                        case "scroll": scroll(app, up: true)
                        case "jump": jump(app).click(); _ = jump(app).waitForNonExistence(timeout: 5)
                        default: app.typeText("ab")
                        }
                        Thread.sleep(forTimeInterval: 0.7)
                        print("TRACE    \(s): \(focused(app)) value \(String(describing: box(app).value))")
                    }
                    app.terminate()
                }
            }
        }
    }

    func testSpaceOnJumpToLatestMovesTheFocusToTheEndOfTheConversation() {
        let app = launch()
        defer { app.terminate() }
        scroll(app, up: true)
        tabToJump(app)
        app.typeKey(XCUIKeyboardKey.space.rawValue, modifierFlags: [])
        expectGoneWithFocusAtTheEnd(app)
    }

    func testScrollingToTheEndKeepsTheFocusOfTheButtonItRemoves() {
        let app = launch()
        defer { app.terminate() }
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
        app.launchArguments = ["-theme", "pearl", "-page", "chat", "-scheme", "light", "-chatHeight", "200"]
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

    private func tabToJump(_ app: XCUIApplication) {
        let onJump = app.buttons.matching(NSPredicate(format: "label == 'Jump to latest' AND hasKeyboardFocus == 1")).firstMatch
        for _ in 0..<40 where !onJump.exists { app.typeKey(XCUIKeyboardKey.tab.rawValue, modifierFlags: []) }
        XCTAssertTrue(onJump.exists, "forty Tabs never reached \"Jump to latest\"; the focus is on \(focused(app))")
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

    private func focused(_ app: XCUIApplication) -> String {
        let all = app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == 1")).allElementsBoundByIndex
        return all.isEmpty ? "nothing" : all.map { "\($0.elementType.rawValue) \"\($0.label)\" \($0.identifier)" }.joined(separator: ", ")
    }
}
#endif
