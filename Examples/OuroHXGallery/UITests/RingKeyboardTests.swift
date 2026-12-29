#if os(macOS)
import XCTest

@MainActor
final class RingKeyboardTests: XCTestCase {
    func testArrowKeysChooseAValue() throws {
        guard ProcessInfo.processInfo.environment["OURO_KEYBOARD_NAVIGATION"] == "1" else {
            throw XCTSkip("Keyboard navigation is not enabled on this runner")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-page", "ring", "-scheme", "light"]
        app.launch()
        defer { app.terminate() }
        let ring = app.descendants(matching: .any)["ring.size"]
        XCTAssertTrue(ring.waitForExistence(timeout: 30))
        let focused = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@ AND hasKeyboardFocus == 1", "ring.size")).firstMatch
        for _ in 0..<20 where !focused.exists { app.typeKey(XCUIKeyboardKey.tab.rawValue, modifierFlags: []) }
        XCTAssertTrue(focused.exists)
        app.typeKey(XCUIKeyboardKey.upArrow.rawValue, modifierFlags: [])
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Medium"), object: ring)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed)
    }
}
#endif
