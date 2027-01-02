import OuroHX
import OuroHXTesting
import UIKit
import XCTest

/// A dialog too tall for the screen can be read and answered, and no toast covers what it asks (#894). The gallery
/// presents these from its root (`-rootDialog`), as an app does.
@MainActor
final class TallDialogTests: XCTestCase {
    private static let largest = "UICTContentSizeCategoryAccessibilityXXXL"

    override func setUp() { continueAfterFailure = true }
    override func tearDown() async throws { await MainActor.run { XCUIDevice.shared.orientation = .portrait } }

    /// Upright and on its side, at the default and the largest text size: all of a dialog can be scrolled into view, and
    /// its last button works from there.
    func testAllOfATallDialogCanBeReachedOnAPhoneOnItsSide() {
        for kind in ["long", "confirm"] {
            for size in [nil, Self.largest] {
                for sideways in [false, true] {
                    let name = Self.name(kind, size, sideways)
                    let app = launch(kind, size: size, sideways: sideways)
                    checkAllIsReached(in: app, kind, name)
                    let last = app.buttons[kind == "confirm" ? "Delete" : "Save"].firstMatch
                    bring(last, in: app)
                    last.tap()
                    XCTAssertTrue(app.staticTexts[kind == "confirm" ? "Deleted" : "Saved"].waitForExistence(timeout: 10), "\(name): the last button did nothing")
                    app.terminate()
                }
            }
        }
    }

    /// With the keyboard up too, the field being typed in stays in sight and everything else can be scrolled to.
    func testAllOfATallDialogCanBeReachedWithTheKeyboardUp() {
        for size in [nil, Self.largest] {
            for sideways in [false, true] {
                let name = Self.name("typing", size, sideways)
                let app = launch("long", size: size, sideways: sideways)
                let field = app.textFields["Note"]
                bring(field, in: app)
                field.tap()
                field.typeText("Stir")
                XCTAssertTrue(waitUntil(5) { self.isClear(field, in: app) }, "\(name): the field being typed in is out of sight: \(hidden(field, in: app) ?? "in sight by now")")
                attach(app, name)
                checkAllIsReached(in: app, "long", name, typing: true)
                app.terminate()
            }
        }
    }

    /// Where there is least room, every button of a dialog works, not only its last.
    func testEveryButtonOfATallDialogWorks() {
        for (kind, button, answer) in [("long", "Close", "Closed"), ("long", "Discard", "Discarded"), ("confirm", "Cancel", nil), ("nestedLong", "Cancel", nil), ("nestedLong", "Delete", "Note deleted")] as [(String, String, String?)] {
            let app = launch(kind, size: Self.largest, sideways: true, toasts: kind == "nestedLong" ? 1 : 0)
            let name = Self.name("\(button) in \(kind)", Self.largest, true)
            if kind == "nestedLong" {
                let opener = app.buttons["Delete note"].firstMatch
                bring(opener, in: app)
                opener.tap()
                XCTAssertTrue(app.staticTexts["Delete this note?"].waitForExistence(timeout: 10), "the confirmation never opened")
                sleep(1)
                if button == "Delete" { checkAllIsReached(in: app, kind, name) }
            }
            let control = app.buttons[button].firstMatch
            bring(control, in: app)
            control.tap()
            if let answer {
                XCTAssertTrue(app.staticTexts[answer].waitForExistence(timeout: 10), "\(name): it did nothing")
            } else {
                XCTAssertTrue(waitUntil(10) { !control.exists }, "\(name): it closed nothing")
            }
            app.terminate()
        }
    }

    /// A dialog over a short sheet has only that sheet's room.
    func testAllOfADialogOverAShortSheetCanBeReached() {
        for size in [nil, Self.largest] {
            let name = Self.name("confirm over a short sheet", size, false)
            for toasts in [0, 1] {
                let app = launch("sheet", size: size, sideways: false, toasts: toasts)
                checkAllIsReached(in: app, "confirm", "\(name), \(toasts) toasts")
                let delete = app.buttons["Delete"].firstMatch
                bring(delete, in: app)
                delete.tap()
                XCTAssertTrue(app.staticTexts["Deleted"].waitForExistence(timeout: 10), "\(name): the last button did nothing")
                app.terminate()
            }
        }
    }

    /// One asked from inside an Ouro sheet has all of that sheet, not only its scrolling body, and stays clear of its toasts.
    func testAllOfADialogInsideAShortOuroSheetCanBeReached() {
        for size in [nil, Self.largest] {
            let name = Self.name("confirm inside a short Ouro sheet", size, false)
            for toasts in [0, 1] {
                // Cancel is pressed once, where there is least room.
                for button in size != nil && toasts > 0 ? ["Cancel", "Delete"] : ["Delete"] {
                    let app = launch("ouroSheet", size: size, sideways: false, toasts: toasts)
                    if toasts > 0 {
                        let toast = app.staticTexts["Recipe moved"].firstMatch
                        XCTAssertTrue(toast.exists, "\(name): no toast shows")
                        if size == nil, UIDevice.current.userInterfaceIdiom == .phone { XCTAssertGreaterThan(toast.frame.minY, app.windows.firstMatch.frame.midY, "\(name): the toast isn't on the sheet") }
                    }
                    if button == "Delete" { checkAllIsReached(in: app, "confirm", "\(name), \(toasts) toasts") }
                    let control = app.buttons[button].firstMatch
                    bring(control, in: app)
                    control.tap()
                    if button == "Cancel" {
                        XCTAssertTrue(waitUntil(10) { !control.exists }, "\(name): Cancel closed nothing")
                    } else {
                        XCTAssertTrue(app.staticTexts["Deleted"].waitForExistence(timeout: 10), "\(name): Delete did nothing")
                    }
                    app.terminate()
                }
            }
        }
    }

    /// A dialog that fits looks just as its panel does with nothing to limit it, to within the half pixel its scroll
    /// view rounds away.
    func testADialogThatFitsLooksAsItsPanelDoes() throws {
        for (kind, sideways) in [("short", false), ("confirm", false), ("confirm", true)] {
            let name = Self.name("\(kind), fits", nil, sideways)
            var seen: [(area: CGRect, picture: UIImage, screen: CGSize)] = []
            for kind in [kind, kind + "Panel"] {
                let app = launch(kind, size: nil, sideways: sideways)
                let all = parts(kind, in: app)
                let screen = app.windows.firstMatch.frame
                let end = all.map(\.1.frame.maxY).reduce(0, max) + OuroDialogMetrics.padding + 12
                let top = all[0].1.frame.minY - OuroDialogMetrics.padding - 12
                let area = CGRect(x: 0, y: top, width: screen.width, height: end - top)
                attach(app, "\(name), \(kind)")
                seen.append((area, app.windows.firstMatch.screenshot().image, screen.size))
                app.terminate()
            }
            XCTAssertEqual(seen[0].area.minY, seen[1].area.minY, accuracy: 0.34, "\(name): it isn't where its panel is")
            XCTAssertEqual(seen[0].area.height, seen[1].area.height, accuracy: 0.34, "\(name): it isn't as tall as its panel")
            let area = seen[0].area.integral
            let (dialog, panel) = (try XCTUnwrap(Pixels(seen[0].picture, area, of: seen[0].screen)), try XCTUnwrap(Pixels(seen[1].picture, area, of: seen[1].screen)))
            XCTAssertLessThan(max(dialog.different(from: panel), panel.different(from: dialog)), 0.001, "\(name): it doesn't look as its panel does")
        }
    }

    /// A dialog that fits is as tall as its parts and in the middle of the screen, as before dialogs scrolled.
    func testADialogThatFitsIsOnlyAsTallAsItsParts() {
        for kind in ["short", "confirm"] {
            let app = launch(kind, size: nil, sideways: false)
            let all = parts(kind, in: app)
            let buttons = [all[all.count - 2].1.frame, all[all.count - 1].1.frame]
            let title = all[0].1.frame, words = all[all.count - 3].1.frame, screen = app.windows.firstMatch.frame
            let end = buttons.map(\.maxY).reduce(0, max)
            attach(app, Self.name("\(kind), fits", nil, false))
            // The middle of the room between the clock and the home bar is up to 24 points from the screen's.
            XCTAssertEqual((title.minY + end) / 2, screen.midY, accuracy: 24, "\(kind): it isn't in the middle")
            let gap = buttons.map(\.minY).reduce(screen.maxY, min) - words.maxY
            XCTAssertTrue((8...32).contains(gap), "\(kind): \(gap) points between its words and its buttons")
            app.terminate()
        }
    }

    /// A field of many lines in a dialog that fits still scrolls.
    func testAnEditorInADialogThatFitsScrolls() {
        let app = launch("editor", size: nil, sideways: false)
        let editor = app.textViews["rootDialog.editor"]
        XCTAssertTrue(editor.exists, "no editor")
        let before = editor.screenshot().pngRepresentation
        let middle = editor.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -80)), withVelocity: .slow, thenHoldForDuration: 0.2)
        // Long enough for the scroll indicator to fade.
        sleep(3)
        XCTAssertNotEqual(before, editor.screenshot().pngRepresentation, "the editor's words did not move")
    }

    /// In a dialog opened from a sheet at the largest size, an editor still scrolls, and typing leaves the sheet behind
    /// where it was, with the button that opened the dialog there to go back to.
    func testADialogWithFieldsLeavesItsSheetWhereItWas() {
        let app = launch("sheetNote", size: Self.largest, sideways: false)
        let opener = app.buttons["Edit"].firstMatch
        let before = opener.frame
        XCTAssertTrue(app.windows.firstMatch.frame.contains(before), "the button is out of sight before anything happens, at \(before)")
        opener.tap()
        let field = app.textFields["Note"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the dialog never opened")
        sleep(1)
        let editor = app.textViews["rootDialog.editor"]
        for _ in 0..<20 where !editor.isHittable { drag(app, by: -60) }
        let words = editor.screenshot().pngRepresentation
        let middle = editor.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -60)), withVelocity: .slow, thenHoldForDuration: 0.2)
        let place = editor.frame
        sleep(3)
        XCTAssertEqual(editor.frame, place, "the dialog was still moving")
        XCTAssertNotEqual(words, editor.screenshot().pngRepresentation, "the editor's words did not move")
        bring(field, in: app)
        field.tap()
        field.typeText("Stir")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "no keyboard came, so this shows nothing about it")
        attach(app, "typing in a dialog in a sheet, largest, upright")
        let save = app.buttons["Save"].firstMatch
        bring(save, in: app)
        save.tap()
        XCTAssertTrue(waitUntil(10) { !field.exists && !app.keyboards.firstMatch.exists }, "the dialog or the keyboard stayed")
        sleep(1)
        attach(app, "back in the sheet, largest, upright")
        XCTAssertEqual(opener.frame.minY, before.minY, accuracy: 2, "the sheet moved while the dialog was over it")
    }

    /// A field being typed in at the end of a sheet is still in sight after a question over the sheet has closed, with
    /// the toast that came meanwhile.
    func testASheetsFieldStaysInSightAfterAQuestionAndAToast() {
        for size in [nil, Self.largest] {
            let name = Self.name("a sheet's field after a question", size, false)
            let app = launch("sheetNote", size: size, sideways: false)
            let field = app.textFields["Name"]
            // `bring` drags where a dialog is, which on an iPad is outside the sheet.
            let sheet = app.scrollViews.containing(NSPredicate(format: "label == %@", "Ask")).firstMatch
            for _ in 0..<15 where !isClear(field, in: app) { sheet.swipeUp(velocity: .slow) }
            XCTAssertTrue(isClear(field, in: app), "\(name): the sheet never scrolled to its field, at \(field.frame)")
            field.tap()
            field.typeText("Stew")
            XCTAssertTrue(waitUntil(5) { self.isClear(field, in: app) }, "\(name): the field is out of sight before anything happens, at \(field.frame)")
            app.buttons["Ask"].firstMatch.tap()
            let cancel = app.buttons["Cancel"].firstMatch
            XCTAssertTrue(cancel.waitForExistence(timeout: 10), "\(name): the question never opened")
            XCTAssertTrue(app.staticTexts["Recipe moved"].waitForExistence(timeout: 10), "\(name): no toast came")
            sleep(1)
            XCTAssertTrue(app.keyboards.firstMatch.exists, "\(name): the keyboard went, so this shows nothing about it")
            attach(app, "\(name), open")
            XCTAssertNil(hidden(cancel, in: app), "\(name): Cancel is out of sight")
            cancel.tap()
            XCTAssertTrue(waitUntil(10) { !cancel.exists }, "\(name): Cancel closed nothing")
            let clear = waitUntil(3) { self.isClear(field, in: app) }
            attach(app, name)
            XCTAssertTrue(clear, "\(name): the field being typed in is out of sight: \(hidden(field, in: app) ?? "in sight by now")")
            app.terminate()
        }
    }

    /// A toast that comes while a dialog is open covers none of it either. One the dialog moved out of sight waits, and
    /// is there to read once the dialog has closed.
    func testAToastThatComesWhileADialogIsOpen() {
        for (kind, sideways) in [("confirm", true), ("long", true), ("long", false)] {
            let name = Self.name("\(kind) under a late toast", Self.largest, sideways)
            let app = launch(kind, size: Self.largest, sideways: sideways, late: 2, tallToast: !sideways)
            if kind == "long" {
                let field = app.textFields["Note"]
                bring(field, in: app)
                field.tap()
                field.typeText("Stir")
            }
            // Wholly off the screen it can't be found, so a toast that moved away is looked for once the dialog closes.
            let found = movedToast(in: app).waitForExistence(timeout: 10)
            sleep(1)
            // An iPad has room for both, so the toast stays in sight there and goes in its own time.
            // Upright on a phone, it goes behind the clock before it leaves the screen.
            let away = (sideways || UIDevice.current.userInterfaceIdiom == .phone) && toastTop(in: app) < (sideways ? 0 : 50)
            if UIDevice.current.userInterfaceIdiom == .phone, kind == "long" { XCTAssertTrue(away, "\(name): the toast never moved away, so this shows nothing about it") }
            XCTAssertTrue(found || (kind == "long" && away), "\(name): no toast came")
            checkAllIsReached(in: app, kind, name, typing: kind == "long")
            if kind == "long", away {
                sleep(12)
                let discard = app.buttons["Discard"].firstMatch
                bring(discard, in: app)
                discard.tap()
                let toast = movedToast(in: app)
                XCTAssertTrue(waitUntil(5) { toast.exists && app.windows.firstMatch.frame.contains(toast.frame) }, "\(name): the toast went while it was out of sight")
                attach(app, "\(name), dialog closed")
            }
            app.terminate()
        }
    }

    /// A confirmation opened from inside a dialog reaches past that dialog's content and still answers.
    func testAConfirmationInsideADialogAnswers() {
        let app = launch("nested", size: nil, sideways: false)
        app.buttons["Delete note"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Delete this note?"].waitForExistence(timeout: 10), "the confirmation never opened")
        sleep(1)
        attach(app, "nested, default, upright")
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Note deleted"].waitForExistence(timeout: 10), "the confirmation's button did nothing")
    }

    /// Toasts that are up when a dialog opens cover none of what it asks or how to answer.
    func testAToastCoversNoneOfADialog() {
        for (kind, toasts) in [("confirm", 1), ("short", 3), ("long", 1)] {
            for size in [nil, Self.largest] {
                for sideways in [false, true] {
                    let name = Self.name("\(kind) under \(toasts)", size, sideways)
                    let app = launch(kind, size: size, sideways: sideways, toasts: toasts)
                    // The region alone, with nothing in it, is a few points tall.
                    XCTAssertTrue(self.toasts(in: app).contains { $0.height > OuroToastMetrics.height / 2 }, "\(name): no toast shows, only \(self.toasts(in: app))")
                    checkAllIsReached(in: app, kind, name)
                    app.terminate()
                }
            }
        }
    }

    /// A toast that a full-screen cover hides takes no room from a dialog over that cover.
    func testAToastBehindACoverTakesNoRoom() {
        let tops = [0, 1].map { toasts in
            let app = launch("cover", size: Self.largest, sideways: true, toasts: toasts)
            let top = app.staticTexts["Delete this cookbook?"].firstMatch.frame.minY
            attach(app, "confirm over a cover, \(toasts) toasts, largest, sideways")
            app.terminate()
            return top
        }
        XCTAssertEqual(tops[0], tops[1], accuracy: 1, "the dialog moved for a toast nobody can see")
    }

    // MARK: Helpers

    private var lastDrag = CGPoint.zero

    private static func name(_ kind: String, _ size: String?, _ sideways: Bool) -> String {
        "\(kind), \(size == nil ? "default" : "largest"), \(sideways ? "sideways" : "upright")"
    }

    private func launch(_ kind: String, size: String?, sideways: Bool, toasts: Int = 0, late: Int = 0, tallToast: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        XCUIDevice.shared.orientation = sideways ? .landscapeLeft : .portrait
        app.launchArguments = ["-theme", "pearl", "-page", "dialogs", "-open", "0", "-scheme", "light", "-rootDialog", kind, "-rootDialogToasts", "\(toasts)", "-rootDialogLateToast", "\(late)", "-rootDialogTallToast", tallToast ? "YES" : "NO"]
        if let size { app.launchArguments += ["-UIPreferredContentSizeCategoryName", size] }
        app.launch()
        XCTAssertTrue(app.buttons[["confirm", "confirmPanel", "sheet", "cover", "ouroSheet"].contains(kind) ? "Cancel" : "Close"].firstMatch.waitForExistence(timeout: 30), "the dialog never opened")
        XCTAssertTrue(waitUntil(10) { let window = app.windows.firstMatch.frame; return (window.width > window.height) == sideways }, "the device never turned")
        sleep(1)
        return app
    }

    /// The parts of a dialog, top first.
    private func parts(_ kind: String, in app: XCUIApplication) -> [(String, XCUIElement)] {
        func words(_ start: String) -> XCUIElement { app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch }
        let (cancel, delete) = (("Cancel", app.buttons["Cancel"].firstMatch), ("Delete", app.buttons["Delete"].firstMatch))
        if kind.hasPrefix("confirm") { return [("title", app.staticTexts["Delete this cookbook?"]), ("description", words("Its recipes stay")), cancel, delete] }
        if kind == "nestedLong" { return [("title", app.staticTexts["Delete this note?"]), ("description", words("It can't come back.")), cancel, delete] }
        return [("title", app.staticTexts["Edit note"]), ("description", app.staticTexts["It shows on the recipe."]), ("Close", app.buttons["Close"].firstMatch), ("field", app.textFields["Note"])]
            + (kind == "long" ? (1..<7).map { ("step \($0)", words("Step \($0):")) } : [])
            + [("last line", app.staticTexts["Last line."]), ("Discard", app.buttons["Discard"].firstMatch), ("Save", app.buttons["Save"].firstMatch)]
    }

    /// Each part is wholly in sight at some place on the way from the dialog's top to its end; words taller than their
    /// room are read a part at a time, so each piece of them is.
    private func checkAllIsReached(in app: XCUIApplication, _ kind: String, _ name: String, typing: Bool = false) {
        // Close sits higher than the title, so the title in sight isn't yet the top.
        let title = parts(kind, in: app)[0].1
        let first = parts(kind, in: app).filter { ["title", "Close"].contains($0.0) }.map(\.1)
        for _ in 0..<60 where !first.allSatisfy({ isClear($0, in: app) }) {
            let before = title.frame
            drag(app, by: 60)
            if title.frame == before { break }
        }
        var left = parts(kind, in: app)
        var read: [String: CGFloat] = [:]
        var still = 0
        for step in 0..<90 {
            _ = waitUntil(step == 0 ? 1 : 0) {
                let room = self.room(in: app)
                left.removeAll { self.isClear($0.1, in: app, room) || self.isRead($0.1, &read[$0.0, default: 0], in: app, room) }
                return left.isEmpty
            }
            if step == 0 { attach(app, name) }
            if left.isEmpty { break }
            let before = left[left.count - 1].1.frame
            drag(app, by: -60)
            still = left[left.count - 1].1.frame == before ? still + 1 : 0
            if still == 3 { break }
        }
        if !left.isEmpty {
            attach(app, "\(name), never reached")
            print("tall-dialog \(name): last drag from \(lastDrag), first left: \(hidden(left[0].1, in: app) ?? "in sight by now")")
        }
        if typing { XCTAssertTrue(app.keyboards.firstMatch.exists, "\(name): the keyboard went, so this shows nothing about it") }
        XCTAssertEqual(left.map { "\($0.0) at \($0.1.frame)" }, [], "\(name): never wholly in sight, in a window of \(app.windows.firstMatch.frame)")
    }

    private func bring(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<60 where !isClear(element, in: app) { drag(app, by: -60) }
        for _ in 0..<60 where !isClear(element, in: app) { drag(app, by: 60) }
        if let why = hidden(element, in: app) { print("tall-dialog never brought into sight: \(why), last drag from \(lastDrag)") }
    }

    /// Whether all of `element` is on the screen and nothing is over it: no toast, no keyboard, no edge of the dialog.
    private func isClear(_ element: XCUIElement, in app: XCUIApplication, _ room: Room? = nil) -> Bool { hidden(element, in: app, room) == nil }

    /// What can hide a part of a dialog. Each value is a query of the app, so a step that looks at every part reads it once.
    private struct Room {
        let window: CGRect, bottom: CGFloat, toasts: [CGRect]
    }

    private func room(in app: XCUIApplication) -> Room {
        Room(window: app.windows.firstMatch.frame, bottom: bottom(app), toasts: toasts(in: app))
    }

    /// Why `element` isn't clear, or nil when it is.
    private func hidden(_ element: XCUIElement, in app: XCUIApplication, _ known: Room? = nil) -> String? {
        guard element.exists else { return "it isn't there" }
        let room = known ?? self.room(in: app)
        let frame = element.frame, window = room.window
        guard !frame.isEmpty, window.contains(frame) else { return "\(frame) isn't in the window, \(window)" }
        guard frame.maxY <= room.bottom + 1 else { return "\(frame) goes under the keyboard, at \(room.bottom)" }
        guard element.isHittable else { return "\(frame) can't be pressed" }
        let (top, end) = clip(element, in: app, room)
        guard frame.minY >= top - 1, frame.maxY <= end + 1 else { return "\(frame) is cut off by what scrolls, from \(top) to \(end)" }
        return room.toasts.first { !frame.intersection($0.insetBy(dx: 0, dy: 1)).isEmpty }.map { "\(frame) is under a toast, at \($0)" }
    }

    /// The toast's words, which its description follows when it has one.
    private func movedToast(in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Recipe moved")).firstMatch
    }

    /// The top of the toast's words, or above everything when it is off the screen.
    private func toastTop(in app: XCUIApplication) -> CGFloat {
        let words = movedToast(in: app)
        return words.exists ? words.frame.minY : -.infinity
    }

    /// Whether all of some words taller than their room has been in sight by now, from the top down. `done` is how far.
    private func isRead(_ element: XCUIElement, _ done: inout CGFloat, in app: XCUIApplication, _ room: Room) -> Bool {
        guard element.exists, element.elementType == .staticText else { return false }
        let frame = element.frame
        var (top, end) = clip(element, in: app, room)
        for toast in room.toasts where toast.intersects(frame) { top = max(top, toast.maxY) }
        guard frame.height > end - top - 8, top - frame.minY <= done + 1 else { return false }
        done = max(done, end - frame.minY)
        return done >= frame.height - 1
    }

    /// The part of the screen `element` can show in: above the keyboard, and inside each scroll view that holds it.
    private func clip(_ element: XCUIElement, in app: XCUIApplication, _ room: Room) -> (top: CGFloat, end: CGFloat) {
        var top: CGFloat = room.window.minY, end: CGFloat = room.bottom
        for view in app.scrollViews.containing(NSPredicate(format: "label == %@", element.label)).allElementsBoundByIndex {
            let frame: CGRect = view.frame
            top = max(top, frame.minY)
            end = min(end, frame.maxY)
        }
        return (top, end)
    }

    /// One toast alone goes by the region's name, and several by their own.
    private func toasts(in app: XCUIApplication) -> [CGRect] {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN %@", [OuroToastMetrics.regionIdentifier, OuroToastMetrics.toastIdentifier]))
            .allElementsBoundByIndex.map(\.frame)
    }

    /// Where the room for a dialog ends: at the keyboard and the bar of suggestions over it, when they are up.
    private func bottom(_ app: XCUIApplication) -> CGFloat {
        [app.keyboards.firstMatch, app.otherElements["SystemInputAssistantView"].firstMatch].filter { $0.exists && !$0.frame.isEmpty }
            .map(\.frame.minY).reduce(app.windows.firstMatch.frame.maxY, min)
    }

    /// Drags in the space beside the dialog's words, inside what scrolls: the content alone when the title and the
    /// buttons stay put, and otherwise the whole panel. `distance` is the least it goes: further where there is room for it.
    private func drag(_ app: XCUIApplication, by distance: CGFloat) {
        let window = app.windows.firstMatch.frame
        let x = window.midX - min(OuroDialogMetrics.maxWidth, window.width - 2 * OuroDialogMetrics.margin) / 2 + 12
        let end = min(bottom(app), window.maxY - 30)
        let top = toasts(in: app).map(\.maxY).reduce(window.minY, max)
        var from = top, to = end, least = CGFloat.infinity
        let views: [CGRect] = app.scrollViews.allElementsBoundByIndex.map(\.frame)
            .filter { $0.minX <= x && x <= $0.maxX && $0.width <= OuroDialogMetrics.maxWidth + 1 }
        for view in views {
            var first: CGFloat = max(view.minY, top), last: CGFloat = min(view.maxY, end)
            // The content's frame is all of it, past the panel's edge too, so it is cut to the panel around it.
            for around in views where abs(around.width - view.width) < 1 {
                (first, last) = (max(first, around.minY), min(last, around.maxY))
            }
            guard last - first > 30, last - first < least else { continue }
            (from, to, least) = (first, last, last - first)
        }
        // Clear of the panel's round corners.
        let inset: CGFloat = min(36, (to - from) / 3)
        let y: CGFloat = distance < 0 ? to - inset : from + inset
        lastDrag = CGPoint(x: x, y: y)
        let far: CGFloat = max(abs(distance), min(150, (to - from) * 0.28)) * (distance < 0 ? -1 : 1)
        let start: XCUICoordinate = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: far)), withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    private func waitUntil(_ seconds: TimeInterval, _ holds: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while !holds() {
            if Date() >= deadline { return false }
            usleep(200_000)
        }
        return true
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = "tall-dialog \(name)"
        shot.lifetime = .keepAlways
        add(shot)
    }
}

/// The colours of one part of a screenshot.
private struct Pixels {
    let bytes: [UInt8]
    let width: Int

    init?(_ image: UIImage, _ area: CGRect, of screen: CGSize) {
        // Drawn upright first: a screenshot of a phone on its side can hold its pixels turned.
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        let part = UIGraphicsImageRenderer(size: area.size, format: format).image { _ in
            image.draw(in: CGRect(origin: CGPoint(x: -area.minX, y: -area.minY), size: screen))
        }
        guard let picture = part.cgImage else { return nil }
        var bytes = [UInt8](repeating: 0, count: picture.width * picture.height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: picture.width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
            return true
        }
        guard drawn else { return nil }
        self.bytes = bytes
        width = picture.width
    }

    /// The share of points whose colour differs enough to see, or all of them when the two aren't the same size. A colour
    /// between those just above and below it in `other` is the same picture up to a pixel higher or lower.
    func different(from other: Pixels) -> Double {
        guard bytes.count == other.bytes.count, width == other.width, !bytes.isEmpty else { return 1 }
        let points = bytes.count / 4
        var changed = 0
        for point in 0..<points {
            let above = point >= width ? point - width : point, below = point + width < points ? point + width : point
            for colour in 0..<3 {
                let own = Int(bytes[point * 4 + colour])
                let (a, b, c) = (Int(other.bytes[above * 4 + colour]), Int(other.bytes[point * 4 + colour]), Int(other.bytes[below * 4 + colour]))
                if own < min(a, b, c) - 12 || own > max(a, b, c) + 12 { changed += 1; break }
            }
        }
        return Double(changed) / Double(points)
    }
}
