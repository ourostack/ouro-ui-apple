import OuroHX
import OuroHXTesting
import UIKit
import XCTest

/// Core's keyboard and focus claims (`keyboard.operable`, `focus.order`, `focus.returns`, claim set 0.10.0), on the
/// running gallery with a hardware keyboard and with VoiceOver. On iOS, without Full Keyboard Access, Tab moves only
/// between text inputs, so the order of every other control is the order VoiceOver reads, which core's rule says Tab
/// follows. The Mac's checks wait for Tab to reach every control there (ouro-ui-apple#305).
extension ComponentClaimTests {
    /// Claim keyboard.operable: Escape closes what it opened. With a hardware keyboard and nothing focused, Escape
    /// closes the sheet, the dialog, the confirm dialog without running its action, and the select's menu without
    /// choosing (`pressEscape(_:closing:)`). Each opens in a launch of its own (`launchForKeys`), so one left open
    /// fails alone and the rest still run.
    func testEscapeClosesTheSheetTheDialogsAndTheSelect() {
        var app = launchForKeys("sheet")
        app.buttons["sheet.open"].tap()
        let close = app.buttons[OuroSheetMetrics.closeIdentifier]
        XCTAssertTrue(close.waitForExistence(timeout: 5), "sheet: \"Save to cookbook\" did not open it")
        XCTAssertTrue(Self.pressEscape(app, closing: close), "sheet: Escape did not close it")

        app = launchForKeys("dialogs")
        app.buttons["Rename recipe"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5), "dialog: \"Rename recipe\" did not open it")
        XCTAssertTrue(Self.pressEscape(app, closing: app.buttons["Done"]), "dialog: Escape did not close it")

        app = launchForKeys("dialogs")
        app.buttons["Delete recipe"].tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5), "confirm dialog: \"Delete recipe\" did not open it")
        XCTAssertTrue(Self.pressEscape(app, closing: app.buttons["Cancel"]), "confirm dialog: Escape did not close it")
        XCTAssertFalse(app.staticTexts["Recipe deleted."].exists, "confirm dialog: Escape ran its action")

        // From iOS 27, about one launch in seven opens a menu that ignores every Command-period, a plain SwiftUI Menu's too
        // (#429). A select that never closes fails; iOS's odd launch is only said.
        let closed = (1...(Self.beforeiOS27 ? 1 : 3)).contains { go in
            let closed = escapeClosesTheSelect()
            if !closed { print("iOS's menu ignored Escape, launch \(go) (#429)") }
            return closed
        }
        // Before iOS 27, iOS's own menu stayed open after every Command-period XCUITest pressed on CI's runner: on
        // iPad in every run, and on iPhone in one run of six, the spare press included
        // (docs/decisions/2026-12-14-keyboard-and-focus.md, decision 4).
        let menuMayStayOpen = XCTExpectedFailure.Options()
        menuMayStayOpen.isStrict = false
        menuMayStayOpen.isEnabled = Self.beforeiOS27
        XCTExpectFailure("iOS 26.5's menu ignores Command-period from XCUITest on CI's runner", options: menuMayStayOpen) {
            XCTAssertTrue(closed, "select: Escape did not close its menu")
        }
    }

    /// Claim keyboard.operable, with two dialogs on one view: Escape closes the one on top, and Escape again closes the one
    /// under it. In v1.28.0 the second Escape did nothing on iPad and iPhone.
    func testEscapeClosesADialogAndThenTheOneUnderIt() {
        let app = launchForKeys("dialogs", extra: ["-dialogOverDialog", "1"])
        app.buttons["Rename recipe"].tap()
        XCTAssertTrue(app.buttons["Delete instead"].waitForExistence(timeout: 5), "\"Rename recipe\" did not open its dialog")
        app.buttons["Delete instead"].tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5), "\"Delete instead\" did not open the confirmation")
        XCTAssertTrue(Self.pressEscape(app, closing: app.buttons["Cancel"]), "Escape did not close the confirmation on top")
        XCTAssertTrue(app.buttons["Done"].exists, "one Escape closed the dialog underneath too")
        XCTAssertTrue(Self.pressEscape(app, closing: app.buttons["Done"]), "the second Escape did not close the dialog underneath")
    }

    /// Opens the select's menu in a launch of its own and presses Escape: whether the menu closed. Escape chooses nothing.
    private func escapeClosesTheSelect() -> Bool {
        let app = launchForKeys("forms")
        let course = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Course'")).firstMatch
        let before = course.value as? String
        course.tap()
        // The menu's option is a button; once chosen, the select also shows "Starter" as text.
        let starter = app.buttons.matching(NSPredicate(format: "label == 'Starter'")).firstMatch
        XCTAssertTrue(starter.waitForExistence(timeout: 5), "select: \"Course\" did not open its menu")
        let closed = Self.pressEscape(app, closing: starter)
        XCTAssertEqual(course.value as? String, before, "select: Escape chose an option")
        return closed
    }

    /// Presses Escape as Command-period, once. Command-period is the key Apple's guidelines give to cancel beside
    /// Escape, and iOS hands it to the app's Escape shortcut (`.keyboardShortcut(.cancelAction)`). XCUITest's own Escape
    /// (`typeKey(.escape)`) never reached the app: on iOS 26.5 and 27.2 simulators it closed neither a sheet nor iOS's
    /// own menu, where Command-period closed both, and on GitHub's macOS 26 runner it left a dialog open four times in
    /// one launch, where Command-period closed it four times
    /// (https://github.com/ourostack/ouro-ui-apple/actions/runs/49347224650).
    static func pressEscape(_ app: XCUIApplication) {
        app.typeKey(".", modifierFlags: .command)
    }

    /// Presses Escape (`pressEscape(_:)`) until `element` is gone, at most three presses four seconds apart, and says
    /// whether it went. On GitHub's macOS 26 runner a dialog that missed one Command-period closed on the next
    /// (https://github.com/ourostack/ouro-ui-apple/actions/runs/49366936540), so a press that closes nothing is pressed
    /// again.
    static func pressEscape(_ app: XCUIApplication, closing element: XCUIElement) -> Bool {
        for _ in 1...3 {
            pressEscape(app)
            if element.waitForNonExistence(timeout: 4) { return true }
        }
        return false
    }

    /// Whether this runs before iOS 27, where iOS 26.5's menu didn't always answer XCUITest's Command-period on CI's
    /// runner (docs/decisions/2026-12-14-keyboard-and-focus.md, decision 4).
    static var beforeiOS27: Bool {
        if #available(iOS 27, *) { return false }
        return true
    }

    /// Launches `page` with nothing open for a test that presses hardware keys, then presses Command-period once. After
    /// the first launch of a run, the simulator delivers a launch's first press without its modifier: `backboardd`'s log
    /// shows the period reach the app and the Command key not, in every such launch of three runs on GitHub's macOS 26
    /// runner (iOS 26.5, #457). An iPhone menu open when its launch lost that press ignored every Command-period after
    /// it (https://github.com/ourostack/ouro-ui-apple/actions/runs/49366936540). With nothing open, the gallery has
    /// nothing Command-period presses, so this press only stands in for the lost one.
    func launchForKeys(_ page: String, extra: [String] = []) -> XCUIApplication {
        let app = launch(page, open: false, extra: extra)
        Self.pressEscape(app)
        return app
    }

    /// Claim focus.order: the controls of each spec case the gallery draws, in the order VoiceOver moves through them
    /// (`GalleryTreeReader`, the reading theme.same-tree compares), are the case's `focusOrder`, its slots filled with
    /// what the gallery puts in them. The sheet's and the dialog's Close comes last, after the content and the footer.
    /// Cases from ouro-ui-core's `standard/hx/components/*.spec.json` at 1a1258d.
    func testTheSheetAndTheDialogsReadTheirSpecsFocusOrder() throws {
        let reader = try GalleryTreeReader()
        // sheet, save-to-cookbook: content (the gallery's three cookbooks), footer (Save), Close.
        var app = launch("sheet")
        XCTAssertEqual(try Self.stops(reader, app), ["button Weeknights", "button Sunday bakes", "button Party food", "button Save", "button Close"], "sheet: its controls are not in save-to-cookbook's focusOrder")

        app = launch("dialogs", open: false)
        // dialog, edit-recipe: content (the gallery's is words, no stop), footer (Done), Close.
        app.buttons["Rename recipe"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5), "dialog: \"Rename recipe\" did not open it")
        XCTAssertEqual(try Self.stops(reader, app), ["button Done", "button Close"], "dialog: its controls are not in edit-recipe's focusOrder")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForNonExistence(timeout: Self.closeBudget))
        // confirm-dialog, delete-recipe: Cancel, then the action.
        app.buttons["Delete recipe"].tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5), "confirm dialog: \"Delete recipe\" did not open it")
        XCTAssertEqual(try Self.stops(reader, app), ["button Cancel", "button Delete"], "confirm dialog: its controls are not in delete-recipe's focusOrder")

        // text-field, password: the input, then Show password, its own stop.
        app = launch("textfields", open: false)
        let fields = try Self.stops(reader, app)
        let password = fields.firstIndex(of: "textbox Password")
        XCTAssertNotNil(password, "text fields: no Password input in \(fields)")
        if let password {
            XCTAssertEqual(Array(fields[password...].prefix(2)), ["textbox Password", "button Show password"], "text field: its controls are not in password's focusOrder")
        }
    }

    /// Claim focus.order: Tab follows what a screen reader reads, and Shift+Tab goes back through it. On iOS Tab moves
    /// between text inputs, so on the text fields page Tab from the first goes through every enabled one in the order
    /// VoiceOver reads them and round to the first again, and Shift+Tab goes the other way; the disabled one is no
    /// stop. It checks the order the gallery's fields took focus in (`-focusLog 1`), not what each press did: on iPad a
    /// simulated press can leave focus where it was or, on a slow runner, move it twice (#337). The round is
    /// judged from wherever the first move lands, because the simulator can keep a modifier's first press to itself: in
    /// both failures of #454 and #457 the app got the Tab and never the Shift, and it got every Shift after that.
    func testTabAndShiftTabWalkTheFieldsInReadingOrder() throws {
        for (name, modifiers) in [("Tab", []), ("Shift+Tab", .shift)] as [(String, XCUIElement.KeyModifierFlags)] {
            let app = launchForKeys("textfields", extra: ["-focusLog", "1"])
            let fields = try Self.textInputs(app)
            XCTAssertGreaterThanOrEqual(fields.count, 2, "text fields: fewer than two enabled inputs to Tab between: \(fields)")
            guard let first = fields.first else { return }
            let log = app.staticTexts["gallery.focus-log"]
            func walked() -> [String] { log.label.replacingOccurrences(of: "Focused: ", with: "").components(separatedBy: " > ") }
            app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", first)).firstMatch.tap()
            XCTAssertTrue(Self.waitUntil(5) { walked() == [first] }, "text fields: tapping \"\(first)\" did not focus it")
            // The tapped field, then a round from wherever the first move landed.
            for _ in 1...(5 * fields.count) where walked().count < fields.count + 2 {
                app.typeKey(XCUIKeyboardKey.tab, modifierFlags: modifiers)
            }
            XCTAssertTrue(Self.waitUntil(5) { walked().count >= fields.count + 2 }, "\(name) moved only through \(walked())")
            let round = Array(walked().dropFirst().prefix(fields.count + 1))
            let ring = modifiers == .shift ? Array(fields.reversed()) : fields
            let from = ring.firstIndex(of: round.first ?? "") ?? 0
            XCTAssertEqual(round, Array(ring[from...] + ring[...from]), "\(name) did not go through the inputs in order and round to where it began")
        }
    }

    /// Claim focus.returns: when the sheet, the dialog or the confirm dialog closes, however it closes (its close
    /// button, its action, Escape), VoiceOver is back on the button that opened it, and when OuroSelect's menu closes,
    /// by Escape or a choice, back on the select. Run with VoiceOver on (`GalleryVoiceOver`, iOS 27): a tap moves VoiceOver to a
    /// control and a double tap presses it, as a VoiceOver user does. Before `OuroFocusReturn`, VoiceOver was at the
    /// top of the screen after each of the three closed (iOS 27.2 simulator).
    func testFocusReturnsToWhatOpenedIt() throws {
        let voiceOver = try GalleryVoiceOver.start(for: self)
        var app = launchForKeys("sheet")
        let opener = app.buttons["sheet.open"]
        for (how, close) in [("its close button", "Close"), ("Escape", nil), ("its action", "Save")] {
            voiceOver.press(opener)
            XCTAssertTrue(app.buttons[OuroSheetMetrics.closeIdentifier].waitForExistence(timeout: 5), "sheet: \"Save to cookbook\" did not open it")
            if let close { voiceOver.press(app.buttons[close]) } else { _ = Self.pressEscape(app, closing: app.buttons[OuroSheetMetrics.closeIdentifier]) }
            XCTAssertTrue(app.buttons[OuroSheetMetrics.closeIdentifier].waitForNonExistence(timeout: Self.closeBudget), "sheet: \(how) did not close it")
            voiceOver.expectOn("Save to cookbook", "sheet, closed by \(how)")
        }

        app = launchForKeys("dialogs")
        for (opener, open, how, close) in [
            ("Rename recipe", "Done", "its close button", "Close"), ("Rename recipe", "Done", "its action", "Done"),
            ("Rename recipe", "Done", "Escape", nil), ("Delete recipe", "Cancel", "Cancel", "Cancel"),
            ("Delete recipe", "Cancel", "Escape", nil), ("Delete recipe", "Cancel", "its action", "Delete"),
        ] as [(String, String, String, String?)] {
            voiceOver.press(app.buttons[opener])
            XCTAssertTrue(app.buttons[open].waitForExistence(timeout: 5), "\"\(opener)\" did not open its dialog")
            if let close { voiceOver.press(app.buttons[close]) } else { _ = Self.pressEscape(app, closing: app.buttons[open]) }
            XCTAssertTrue(app.buttons[open].waitForNonExistence(timeout: Self.closeBudget), "\(opener)'s dialog: \(how) did not close it")
            voiceOver.expectOn(opener, "\(opener)'s dialog, closed by \(how)")
        }

        app = launchForKeys("forms")
        let course = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Course'")).firstMatch
        // The menu's option is a button; once chosen, the select also shows "Starter" as text.
        let starter = app.buttons.matching(NSPredicate(format: "label == 'Starter'")).firstMatch
        for how in ["a choice", "Escape"] {
            voiceOver.press(course)
            XCTAssertTrue(starter.waitForExistence(timeout: 5), "select: \"Course\" did not open its menu")
            if how == "Escape" {
                // On an iOS 27.2 simulator with VoiceOver on, a plain SwiftUI Menu ignores Command-period as often as the
                // select's (#348; docs/decisions/2026-12-14-keyboard-and-focus.md, decision 5). With the menu still open,
                // focus has nowhere to return to yet.
                let menuMayStayOpen = XCTExpectedFailure.Options()
                menuMayStayOpen.isStrict = false
                let closed = XCTExpectFailure("iOS 27.2's menu can ignore Command-period from XCUITest under VoiceOver", options: menuMayStayOpen) {
                    let closed = Self.pressEscape(app, closing: starter)
                    XCTAssertTrue(closed, "select: Escape did not close its menu")
                    return closed
                }
                if !closed { continue }
            } else {
                voiceOver.press(starter)
                XCTAssertTrue(starter.waitForNonExistence(timeout: Self.closeBudget), "select: a choice did not close its menu")
                XCTAssertEqual(course.value as? String, "Starter", "select: a double tap on \"Starter\" did not choose it")
            }
            voiceOver.expectOn("Course", "select, closed by \(how)")
        }
    }

    /// The controls VoiceOver moves to, in its order, as "role name": the tree's stops less its words, pictures and
    /// groups, with XCUITest's text inputs called core's "textbox".
    static func stops(_ reader: GalleryTreeReader, _ app: XCUIApplication) throws -> [String] {
        let controls: [String: String] = [
            "button": "button", "link": "link", "textField": "textbox", "secureTextField": "textbox", "textView": "textbox",
            "searchField": "textbox", "switch": "switch", "toggle": "switch", "slider": "slider", "stepper": "stepper",
            "segmentedControl": "segmentedControl", "checkBox": "checkbox", "radioButton": "radio", "popUpButton": "button",
            "menuButton": "button", "tab": "tab", "cell": "cell",
        ]
        var stops: [(Int, String)] = []
        func walk(_ node: OuroSameTree.Node) {
            if let focus = node.focus, let role = controls[node.role] { stops.append((focus, "\(role) \(node.name)")) }
            node.children?.forEach(walk)
        }
        try reader.nodes(app.snapshot()).forEach(walk)
        return stops.sorted { $0.0 < $1.0 }.map(\.1)
    }

    /// The enabled text inputs on screen, by label, in the order VoiceOver reads them; the gallery's own chrome left out.
    static func textInputs(_ app: XCUIApplication) throws -> [String] {
        let types: Set<XCUIElement.ElementType> = [.textField, .secureTextField, .textView, .searchField]
        var found: [String] = []
        func walk(_ e: XCUIElementSnapshot) {
            if GalleryTreeReader.leftOut(e) { return }
            if types.contains(e.elementType), e.isEnabled { found.append(e.label) }
            e.children.forEach(walk)
        }
        walk(try app.snapshot())
        return found
    }

    /// Whether `condition` came true within `seconds`, checked every quarter second.
    static func waitUntil(_ seconds: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        repeat {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.25)
        } while Date() < deadline
        return condition()
    }
}

/// VoiceOver, driven from a UI test through XCUITest's `XCUIDevice.voiceOverService` (`XCUIVoiceOverService`), which
/// Xcode 27 declares for iOS 27. It is called by name, as WebDriverAgent calls XCUITest, so the gallery's UI tests
/// still build with Xcode 26, whose SDK lacks it, and a test that needs it skips on an older iOS.
@MainActor
struct GalleryVoiceOver {
    private typealias Toggle = @convention(c) (AnyObject, Selector, UnsafeMutablePointer<NSError?>?) -> Bool
    private typealias Speech = @convention(c) (AnyObject, Selector, UnsafeMutablePointer<NSError?>?) -> AnyObject?

    struct Unavailable: Error, CustomStringConvertible {
        let description: String
    }

    /// XCUITest's VoiceOver service, or nil before iOS 27 or with an XCUITest that has none.
    static var current: NSObject? {
        guard #available(iOS 27, *), (XCUIDevice.shared as NSObject).responds(to: NSSelectorFromString("voiceOverService")) else { return nil }
        return (XCUIDevice.shared as NSObject).value(forKey: "voiceOverService") as? NSObject
    }

    private let service: NSObject

    /// Turns VoiceOver on for the rest of `test`, and off again when it ends, passed or failed, so no later test runs
    /// with it. Skips the test before iOS 27.
    static func start(for test: XCTestCase) throws -> GalleryVoiceOver {
        guard let service = current else { throw XCTSkip("Driving VoiceOver from a UI test needs iOS 27's XCUIVoiceOverService") }
        let voiceOver = GalleryVoiceOver(service: service)
        test.addTeardownBlock { @MainActor in
            if let service = GalleryVoiceOver.current { try? GalleryVoiceOver(service: service).toggle("disableAndReturnError:") }
        }
        try voiceOver.toggle("enableAndReturnError:")
        // VoiceOver takes a moment to start reading.
        Thread.sleep(forTimeInterval: 2)
        return voiceOver
    }

    private func toggle(_ name: String) throws {
        let selector = NSSelectorFromString(name)
        guard let implementation = service.method(for: selector) else { throw Unavailable(description: "XCUIVoiceOverService has no \(name)") }
        var error: NSError?
        guard unsafeBitCast(implementation, to: Toggle.self)(service, selector, &error) else {
            throw Unavailable(description: "XCUIVoiceOverService \(name) failed: \(String(describing: error))")
        }
    }

    /// What VoiceOver says for the element it is on, or "" when it says nothing.
    func speech() -> String {
        let selector = NSSelectorFromString("currentSpeechAndReturnError:")
        guard let implementation = service.method(for: selector) else { return "" }
        var error: NSError?
        let output = unsafeBitCast(implementation, to: Speech.self)(service, selector, &error)
        return (output?.value(forKey: "utterance") as? String) ?? ""
    }

    /// Moves VoiceOver to `element` with a tap, and presses it with a double tap once VoiceOver is on it. It taps up to
    /// three times: on an iOS 27.2 iPad simulator, a few seconds after Command-period closed a dialog, VoiceOver once
    /// left the control just tapped and said "Keyboard visible", which nothing in the gallery says.
    func press(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let label = element.label
        let landed = (1...3).contains { _ in
            element.tap()
            return ComponentClaimTests.waitUntil(3) { speech().hasPrefix(label) }
        }
        if !landed {
            XCTFail("VoiceOver did not move to \"\(label)\" on three taps; it says \"\(speech())\"", file: file, line: line)
        }
        element.doubleTap()
    }

    /// Fails unless VoiceOver comes to rest on an element whose words start with `label` within five seconds.
    func expectOn(_ label: String, _ context: String, file: StaticString = #filePath, line: UInt = #line) {
        if !ComponentClaimTests.waitUntil(5, { speech().hasPrefix(label) }) {
            XCTFail("\(context): VoiceOver is not back on \"\(label)\"; it says \"\(speech())\"", file: file, line: line)
        }
    }
}
