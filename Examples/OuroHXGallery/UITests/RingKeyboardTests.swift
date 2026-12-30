#if os(macOS)
import XCTest

/// The arrow keys, Home and End, a click and a drag each pick a size on the Mac gallery's Ring page, whatever the Mac's keyboard
/// navigation setting is. `.github/workflows/gallery-mac-presses.yml` runs it with the setting on and off.
@MainActor
final class RingKeyboardTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testArrowKeysChooseAValue() {
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-page", "ring", "-scheme", "light", "-focusReadout", "1"]
        app.launch()
        defer { app.terminate() }
        let ring = app.descendants(matching: .any)["ring.size"]
        XCTAssertTrue(ring.waitForExistence(timeout: 30))
        expect("Small", ring, app, after: "the page opened")
        for _ in 0..<20 where focusedName(in: app) != "Size" { app.typeKey(XCUIKeyboardKey.tab.rawValue, modifierFlags: []) }
        XCTAssertEqual(focusedName(in: app), "Size", "Tab never reached the ring")
        for (key, name, size) in [(XCUIKeyboardKey.downArrow, "Down", "Medium"), (.rightArrow, "Right", "Large"),
                                  (.upArrow, "Up", "Medium"), (.leftArrow, "Left", "Small"),
                                  (.end, "End", "Extra large"), (.downArrow, "Down, round the ring", "Small"),
                                  (.upArrow, "Up, round the ring", "Extra large"), (.home, "Home", "Small")] {
            app.typeKey(key.rawValue, modifierFlags: [])
            expect(size, ring, app, after: name)
        }
    }

    /// The unit tests' window takes no click on macOS 26 (`RingWindowTests`), so a real one is made here.
    func testAClickAndADragEachChooseAValue() {
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-page", "ring", "-scheme", "light", "-focusReadout", "1"]
        app.launch()
        defer { app.terminate() }
        let ring = app.descendants(matching: .any)["ring.size"]
        XCTAssertTrue(ring.waitForExistence(timeout: 30))
        expect("Small", ring, app, after: "the page opened")
        // The circle is 280 points across, at the bottom of the ring.
        func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            ring.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1)).withOffset(CGVector(dx: x, dy: y - 140))
        }
        point(95, 0).click()
        expect("Medium", ring, app, after: "a click on the thing on the right")
        point(95, 0).click(forDuration: 0.1, thenDragTo: point(0, -95), withVelocity: .slow, thenHoldForDuration: 0.5)
        expect("Large", ring, app, after: "a drag from the right to the top")
    }

    private func expect(_ size: String, _ ring: XCUIElement, _ app: XCUIApplication, after what: String) {
        // On a Mac the ring is a slider, whose value XCUITest gives as a number: the size's place in the list. Its name is the
        // value's description, which XCUITest doesn't give; RingWindowTests reads that.
        let place = ["Small", "Medium", "Large", "Extra large"].firstIndex(of: size).map(Double.init)
        let says = NSPredicate { ring, _ in (ring as? XCUIElement)?.value.flatMap { Double("\($0)") } == place }
        let chosen = XCTNSPredicateExpectation(predicate: says, object: ring)
        guard XCTWaiter.wait(for: [chosen], timeout: 5) != .completed else { return }
        XCTFail("after \(what) the ring says \(String(describing: ring.value)), not \(size); the focus is on \(focusedName(in: app))")
    }
}
#endif
