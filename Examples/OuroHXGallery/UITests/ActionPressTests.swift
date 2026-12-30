#if os(macOS)
import OuroFeel
#endif
import XCTest

/// Button's press event (core's `button.spec.json` 1.1.0): one generated button, pressed by a pointer, by the keyboard
/// and through the accessibility tree, makes one identical call, and only the call's record of how the press arrived
/// differs. The button is `AddShoppingListItemButton`, from core's generated `OuroActions.swift` (the gallery's
/// Actions page), and the page lists each call `OuroActions.called` hears, with the input the handler got.
///
/// XCUITest has no accessibility activate, so for that press the test asks the gallery to make the call VoiceOver makes
/// on the button's element in its accessibility tree: `accessibilityActivate()` on iOS, AXPress on macOS
/// (`ActionsRecord`, asked by a Darwin notification). The iOS gallery's UI tests run it, and so does the Mac gallery's
/// (`.github/workflows/gallery-mac-presses.yml`), which also turns on keyboard navigation for the Space press.
@MainActor
final class ActionPressTests: XCTestCase {
    /// What every press calls: the action, the input as the handler got it, and the person's door.
    static let call = #"add_shopping_list_item {"name":"Oat milk","quantity":1,"unit":"carton"}, person"#

    /// How each press arrived, in the test's order. Outside macOS a hardware keyboard's press records pointer: SwiftUI's
    /// Button action doesn't say what pressed it (Apple's deviation in `button.spec.json` 1.1.0).
    #if os(macOS)
    static let origins = ["pointer", "keyboard", "assistive-technology"]
    #else
    static let origins = ["pointer", "pointer", "assistive-technology"]
    #endif

    override func setUp() { continueAfterFailure = false }

    #if os(macOS)
    /// Nothing of the gallery's sits under its window's close, minimize and zoom buttons, and Ouro Feel finds them.
    func testContentKeepsClearOfTheWindowControls() throws {
        let (app, _) = try launch()
        defer { app.terminate() }
        let feel = OuroFeel(app)
        let result = feel.clearOfChrome()
        XCTAssertFalse(result.findings.contains { $0.note }, "the window's own buttons were not found: \(result.text)")
        XCTAssertFalse(result.detections.contains { $0.what.contains("window controls") }, result.text)
    }

    /// macOS draws a window's title over the toolbar and gives it beside the toolbar, not in it (#826). Where it is isn't the
    /// app's doing, whatever else the title bar shows, and the app's own words there still fail, even when they say the same.
    func testTheWindowsOwnTitleIsNotTheAppsWords() {
        continueAfterFailure = true
        for kind in ["plain", "subtitle", "edited", "untitled", "buttonless", "full", "full-foot", "full-foot-subtitle"] {
            for own in ["", "-covered", "-covered-tall"] where own != "-covered-tall" || ["plain", "subtitle"].contains(kind) {
                let app = XCUIApplication(), name = kind + own
                app.launchArguments = ["-titledWindow", name]
                app.launch()
                XCTAssertTrue(app.staticTexts["titled.body"].waitForExistence(timeout: 30), "\(name): the window never opened")
                // Full screen slides in.
                if kind.hasPrefix("full") { _ = app.buttons["none"].waitForExistence(timeout: 3) }
                let window = app.windows.containing(.staticText, identifier: "titled.body").firstMatch.debugDescription
                let results = OuroFeel(app).look()
                let found = results.flatMap(\.detections).map(\.what), said = "\(name): \(results.map(\.text))\n\(window)"
                if own.isEmpty {
                    XCTAssertTrue(results.allSatisfy(\.passed), said)
                } else {
                    // The tall one has no identifier, as the title has none, so its size says which of the two was found.
                    var words = "\"titled.covered\""
                    if own == "-covered-tall" {
                        let bar = app.toolbars.firstMatch.frame
                        let label = app.staticTexts.allElementsBoundByIndex.map(\.frame).first { $0.width < 100 && abs($0.height - bar.height) <= 1 }
                        XCTAssertNotNil(label, "\(name): no label as tall as the toolbar\n\(window)")
                        words = "\"Kitchen\" is under the bar by \(Int((label?.width ?? 0).rounded()))×"
                    }
                    XCTAssertEqual(found.map { $0.contains(words) }, [true], said)
                }
                app.terminate()
            }
        }
    }

    /// With a sheet open, only the sheet is judged: a Mac keeps the page behind it in the tree, and that page's list and cut
    /// words counted against the sheet. The sheet's own cut words still fail.
    func testAnOpenSheetIsJudgedAndNotThePageBehindIt() {
        continueAfterFailure = true
        for (kind, cut) in [("sheet", nil), ("sheet-cut", "titled.sheet.cut")] {
            let app = XCUIApplication()
            app.launchArguments = ["-titledWindow", kind]
            app.launch()
            XCTAssertTrue(app.textFields["titled.field"].waitForExistence(timeout: 30), "\(kind): the sheet never opened")
            // It slides in.
            _ = app.buttons["none"].waitForExistence(timeout: 2)
            XCTAssertTrue(app.staticTexts["titled.behind"].exists, "\(kind): the page behind left the tree, so this proves nothing")
            let results = OuroFeel(app).look(), said = "\(kind): \(results.map(\.text))\n\(app.debugDescription)"
            let found = results.flatMap(\.detections).map(\.what)
            XCTAssertEqual(found.map { what in cut.map(what.contains) ?? false }, cut == nil ? [] : [true], said)
            XCTAssertFalse(results.flatMap(\.findings).contains { $0.what.contains("no close, minimize or zoom") }, said)
            let picture = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
            picture.name = "titled-\(kind).png"
            picture.lifetime = .keepAlways
            add(picture)
            app.terminate()
        }
    }
    #endif

    /// A pointer, the button's shortcut (Command-K) and the accessibility tree's activate press it, one after another.
    func testOnePressThreeWaysMakesOneIdenticalCall() throws {
        let (app, button) = try launch()
        defer { app.terminate() }

        let byPointer = try call(1, in: app) {
            #if os(macOS)
            button.click()
            #else
            button.tap()
            #endif
        }
        let byKeyboard = try call(2, in: app) { app.typeKey("k", modifierFlags: .command) }
        let byAssistiveTechnology = try call(3, in: app) {
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                                 CFNotificationName("bot.ouro.hx.gallery.actions.activate" as CFString), nil, nil, true)
        }

        let calls = [byPointer, byKeyboard, byAssistiveTechnology]
        XCTAssertEqual(calls.map(\.call), [Self.call, Self.call, Self.call], "every press made the same call")
        XCTAssertEqual(calls.map(\.origin), Self.origins, "each call says how its press arrived")
        // A press is one call: nothing came after the third.
        XCTAssertFalse(app.staticTexts["actions.call.4"].waitForExistence(timeout: 1), "a press made more than one call")
    }

    #if os(macOS)
    /// A person who works the Mac from the keyboard tabs to the button and presses Space (keyboard navigation, in System
    /// Settings' Keyboard pane). That press is the keyboard too, and makes the same call. Keyboard navigation is a
    /// setting of the whole Mac, so this runs only where the Mac lane turned it on and says so (`OURO_KEYBOARD_NAVIGATION`).
    func testSpaceOnTheFocusedButtonIsTheKeyboard() throws {
        guard ProcessInfo.processInfo.environment["OURO_KEYBOARD_NAVIGATION"] == "1" else {
            throw XCTSkip("Keyboard navigation is off: the Mac lane turns it on and sets OURO_KEYBOARD_NAVIGATION=1")
        }
        let (app, button) = try launch()
        defer { app.terminate() }
        // Tab to it: past the gallery's theme and page menus.
        let focused = app.buttons.matching(NSPredicate(format: "identifier == %@ AND hasKeyboardFocus == 1", "actions.add")).firstMatch
        for _ in 0..<10 where !focused.exists { app.typeKey(XCUIKeyboardKey.tab.rawValue, modifierFlags: []) }
        XCTAssertTrue(focused.exists, "ten Tabs never moved keyboard focus to \(button)")

        let bySpace = try call(1, in: app) { app.typeKey(XCUIKeyboardKey.space.rawValue, modifierFlags: []) }
        XCTAssertEqual(bySpace.call, Self.call, "Space made the same call as every other press")
        XCTAssertEqual(bySpace.origin, "keyboard", "Space on the focused button is the keyboard")
        XCTAssertFalse(app.staticTexts["actions.call.2"].waitForExistence(timeout: 1), "Space made more than one call")
    }
    #endif

    /// The gallery on its Actions page, and the page's button.
    private func launch() throws -> (XCUIApplication, XCUIElement) {
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-page", "actions", "-scheme", "light"]
        app.launch()
        let button = app.buttons["actions.add"]
        guard button.waitForExistence(timeout: 30) else { throw Failure(description: "the Actions page never showed its button") }
        return (app, button)
    }

    /// The `n`th call the page lists, made by `press`, split into the call and how its press arrived. A simulator can put
    /// the gallery behind the home screen as the tap lands, or lose a key on iPad (#327). So it presses again while the
    /// page lists no call (XCUITest's tap first brings the gallery back); a press that made two would leave a call too
    /// many at the end.
    private func call(_ n: Int, in app: XCUIApplication, by press: () -> Void) throws -> (call: String, origin: String) {
        let row = app.staticTexts["actions.call.\(n)"]
        for _ in 1...3 where !row.exists {
            press()
            _ = row.waitForExistence(timeout: 15)
        }
        guard row.exists else {
            let rows = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'actions.call.'")).allElementsBoundByIndex
            throw Failure(description: "press \(n) made no call; the page lists \(rows.map(Self.text))")
        }
        let text = Self.text(row)
        guard let comma = text.range(of: ", ", options: .backwards) else {
            throw Failure(description: "call \(n) reads \"\(text)\", with no origin")
        }
        return (String(text[..<comma.lowerBound]), String(text[comma.upperBound...]))
    }

    /// A text's words: its label on iOS, its value on macOS.
    private static func text(_ element: XCUIElement) -> String {
        if let value = element.value as? String, !value.isEmpty { return value }
        return element.label
    }

    struct Failure: Error, CustomStringConvertible {
        let description: String
    }
}
