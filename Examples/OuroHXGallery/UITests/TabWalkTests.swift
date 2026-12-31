#if os(macOS)
import XCTest

/// Tab reaches every enabled control of a gallery page in the page's order, wraps, and Shift+Tab walks back, whatever the
/// Mac's keyboard navigation setting is (#305). `.github/workflows/gallery-mac-presses.yml` runs it with the setting on and off.
@MainActor
final class TabWalkTests: XCTestCase {
    /// The Forms page's enabled controls, in order. "Archived", between the second and the third, is disabled.
    static let controls = ["Nightly backups", "Wi-Fi", "Course", "Diet", "Decrease servings", "Increase servings"]

    override func setUp() { continueAfterFailure = false }

    func testTabWalksAPagesControlsInOrderAndBack() {
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-page", "forms", "-scheme", "light", "-focusReadout", "1"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.buttons["Increase servings"].waitForExistence(timeout: 30), "the Forms page never showed")

        // The gallery's own menus come first, and how many of them take Tab is the Mac's setting's to say.
        var walked = 0
        while focused(app) != Self.controls[0], walked < 12 { tab(app); walked += 1 }
        expect(Self.controls, app) { tab(app) }
        tab(app)
        walked = 0
        while focused(app) != Self.controls[0], walked < 12 { tab(app); walked += 1 }
        XCTAssertEqual(focused(app), Self.controls[0], "Tab past the last control never came round to the first")
        for _ in Self.controls.dropFirst() { tab(app) }
        expect(Self.controls.reversed(), app) { app.typeKey(XCUIKeyboardKey.tab.rawValue, modifierFlags: .shift) }
    }

    private func tab(_ app: XCUIApplication) { app.typeKey(XCUIKeyboardKey.tab.rawValue, modifierFlags: []) }

    /// Focus is on each of `names` in turn, with one `step` between two.
    private func expect(_ names: [String], _ app: XCUIApplication, step: () -> Void) {
        var seen = [focused(app)]
        for _ in names.dropFirst() { step(); seen.append(focused(app)) }
        XCTAssertEqual(seen, names)
    }

    /// The control with the keyboard, by the name the page gives it, or what else has it.
    private func focused(_ app: XCUIApplication) -> String {
        let name = focusedName(in: app)
        return Self.controls.first { name.hasPrefix($0) } ?? "not one of the page's: \(name)"
    }
}

/// The name of what the app says has the keyboard, as VoiceOver hears it. Launch with `-focusReadout 1` (the gallery's
/// `FocusReadout`, which says why this isn't `hasKeyboardFocus`).
@MainActor func focusedName(in app: XCUIApplication) -> String {
    // The readout asks the app every 0.05 seconds, so a key just pressed is in it after this.
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
    let readout = app.staticTexts["gallery.focused"].firstMatch
    guard readout.exists else { return "no readout" }
    if let words = readout.value as? String, !words.isEmpty { return words }
    return readout.label.isEmpty ? "an empty readout: \(readout.debugDescription)" : readout.label
}
#endif
