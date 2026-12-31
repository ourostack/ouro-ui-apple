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
                XCTAssertTrue(waitUntil(5) { self.isClear(field, in: app) }, "\(name): the field being typed in is out of sight, at \(field.frame), keyboard at \(app.keyboards.firstMatch.frame)")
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
                checkAllIsReached(in: app, kind, name)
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
                for button in ["Cancel", "Delete"] {
                    let app = launch("ouroSheet", size: size, sideways: false, toasts: toasts)
                    if toasts > 0 {
                        let toast = app.staticTexts["Recipe moved"].firstMatch
                        XCTAssertTrue(toast.exists, "\(name): no toast shows")
                        if size == nil, UIDevice.current.userInterfaceIdiom == .phone { XCTAssertGreaterThan(toast.frame.minY, app.windows.firstMatch.frame.midY, "\(name): the toast isn't on the sheet") }
                    }
                    if button == "Cancel" { checkAllIsReached(in: app, "confirm", "\(name), \(toasts) toasts") }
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

    /// A dialog that fits looks just as its panel does with nothing to limit it.
    func testADialogThatFitsLooksAsItsPanelDoes() throws {
        for (kind, sideways) in [("short", false), ("confirm", false), ("confirm", true)] {
            let name = Self.name("\(kind), fits", nil, sideways)
            var seen: [(CGRect, Pixels)] = []
            for kind in [kind, kind + "Panel"] {
                let app = launch(kind, size: nil, sideways: sideways)
                let all = parts(kind, in: app)
                let screen = app.windows.firstMatch.frame
                let end = all.map(\.1.frame.maxY).reduce(0, max) + OuroDialogMetrics.padding + 12
                let top = all[0].1.frame.minY - OuroDialogMetrics.padding - 12
                let area = CGRect(x: 0, y: top, width: screen.width, height: end - top)
                attach(app, "\(name), \(kind)")
                seen.append((area, try XCTUnwrap(Pixels(app.windows.firstMatch.screenshot().image, area, of: screen.size))))
                app.terminate()
            }
            XCTAssertEqual(seen[0].0, seen[1].0, "\(name): it isn't where its panel is, or isn't as tall")
            XCTAssertLessThan(seen[0].1.different(from: seen[1].1), 0.001, "\(name): it doesn't look as its panel does")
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
            bring(cancel, in: app)
            cancel.tap()
            XCTAssertTrue(waitUntil(10) { !cancel.exists }, "\(name): Cancel closed nothing")
            let clear = waitUntil(3) { self.isClear(field, in: app) }
            attach(app, name)
            XCTAssertTrue(clear, "\(name): the field being typed in is out of sight, at \(field.frame), keyboard at \(app.keyboards.firstMatch.frame)")
            app.terminate()
        }
    }

    /// A toast that comes while a dialog is open covers none of it either. One the dialog moved out of sight waits, and
    /// is there to read once the dialog has closed.
    func testAToastThatComesWhileADialogIsOpen() {
        for (kind, sideways) in [("confirm", true), ("long", true), ("long", false)] {
            let name = Self.name("\(kind) under a late toast", Self.largest, sideways)
            let app = launch(kind, size: Self.largest, sideways: sideways, late: kind == "long" ? 25 : 2, tallToast: !sideways)
            if kind == "long" {
                let field = app.textFields["Note"]
                bring(field, in: app)
                field.tap()
                field.typeText("Stir")
            }
            XCTAssertTrue(app.staticTexts["Recipe moved"].waitForExistence(timeout: 40), "\(name): no toast came")
            sleep(1)
            // An iPad has room for both, so the toast stays in sight there and goes in its own time.
            // Upright on a phone, it goes behind the clock before it leaves the screen.
            let away = (sideways || UIDevice.current.userInterfaceIdiom == .phone) && app.staticTexts["Recipe moved"].firstMatch.frame.minY < (sideways ? 0 : 50)
            if UIDevice.current.userInterfaceIdiom == .phone, kind == "long" { XCTAssertTrue(away, "\(name): the toast never moved away, so this shows nothing about it") }
            checkAllIsReached(in: app, kind, name, typing: kind == "long")
            if kind == "long", away {
                sleep(12)
                let discard = app.buttons["Discard"].firstMatch
                bring(discard, in: app)
                discard.tap()
                let toast = app.staticTexts["Recipe moved"].firstMatch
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
                    XCTAssertTrue(app.staticTexts["Recipe moved"].exists, "\(name): no toast shows")
                    checkAllIsReached(in: app, kind, name)
                    app.terminate()
                }
            }
        }
    }

    // MARK: Helpers

    private static func name(_ kind: String, _ size: String?, _ sideways: Bool) -> String {
        "\(kind), \(size == nil ? "default" : "largest"), \(sideways ? "sideways" : "upright")"
    }

    private func launch(_ kind: String, size: String?, sideways: Bool, toasts: Int = 0, late: Int = 0, tallToast: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        XCUIDevice.shared.orientation = sideways ? .landscapeLeft : .portrait
        app.launchArguments = ["-theme", "pearl", "-page", "dialogs", "-open", "0", "-scheme", "light", "-rootDialog", kind, "-rootDialogToasts", "\(toasts)", "-rootDialogLateToast", "\(late)", "-rootDialogTallToast", tallToast ? "YES" : "NO"]
        if let size { app.launchArguments += ["-UIPreferredContentSizeCategoryName", size] }
        app.launch()
        XCTAssertTrue(app.buttons[["confirm", "confirmPanel", "sheet", "ouroSheet"].contains(kind) ? "Cancel" : "Close"].firstMatch.waitForExistence(timeout: 30), "the dialog never opened")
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
        let title = parts(kind, in: app)[0].1
        for _ in 0..<60 where !isClear(title, in: app) {
            let before = title.frame
            drag(app, by: 60)
            if title.frame == before { break }
        }
        var left = parts(kind, in: app)
        var read: [String: CGFloat] = [:]
        var still = 0
        for step in 0..<90 {
            _ = waitUntil(1) { left.removeAll { self.isClear($0.1, in: app) || self.isRead($0.1, &read[$0.0, default: 0], in: app) }; return left.isEmpty }
            if step == 0 { attach(app, name) }
            if left.isEmpty { break }
            let before = left[left.count - 1].1.frame
            drag(app, by: -60)
            still = left[left.count - 1].1.frame == before ? still + 1 : 0
            if still == 3 { break }
        }
        if !left.isEmpty { attach(app, "\(name), never reached") }
        if typing { XCTAssertTrue(app.keyboards.firstMatch.exists, "\(name): the keyboard went, so this shows nothing about it") }
        XCTAssertEqual(left.map { "\($0.0) at \($0.1.frame)" }, [], "\(name): never wholly in sight, in a window of \(app.windows.firstMatch.frame)")
    }

    private func bring(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<60 where !isClear(element, in: app) { drag(app, by: -60) }
        for _ in 0..<60 where !isClear(element, in: app) { drag(app, by: 60) }
    }

    /// Whether all of `element` is on the screen and nothing is over it: no toast, no keyboard, no edge of the dialog.
    private func isClear(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        guard element.exists else { return false }
        let frame = element.frame
        guard !frame.isEmpty, app.windows.firstMatch.frame.contains(frame), frame.maxY <= bottom(app) + 1, element.isHittable else { return false }
        let (top, end) = clip(element, in: app)
        return frame.minY >= top - 1 && frame.maxY <= end + 1 && toasts(in: app).allSatisfy { frame.intersection($0.insetBy(dx: 0, dy: 1)).isEmpty }
    }

    /// Whether all of some words taller than their room has been in sight by now, from the top down. `done` is how far.
    private func isRead(_ element: XCUIElement, _ done: inout CGFloat, in app: XCUIApplication) -> Bool {
        guard element.exists, element.elementType == .staticText else { return false }
        let frame = element.frame
        var (top, end) = clip(element, in: app)
        for toast in toasts(in: app) where toast.intersects(frame) { top = max(top, toast.maxY) }
        guard frame.height > end - top - 8, top - frame.minY <= done + 1 else { return false }
        done = max(done, end - frame.minY)
        return done >= frame.height - 1
    }

    /// The part of the screen `element` can show in: above the keyboard, and inside each scroll view that holds it.
    private func clip(_ element: XCUIElement, in app: XCUIApplication) -> (top: CGFloat, end: CGFloat) {
        var top: CGFloat = app.windows.firstMatch.frame.minY, end: CGFloat = bottom(app)
        for view in app.scrollViews.containing(NSPredicate(format: "label == %@", element.label)).allElementsBoundByIndex {
            let frame: CGRect = view.frame
            top = max(top, frame.minY)
            end = min(end, frame.maxY)
        }
        return (top, end)
    }

    private func toasts(in app: XCUIApplication) -> [CGRect] {
        app.descendants(matching: .any).matching(identifier: OuroToastMetrics.toastIdentifier).allElementsBoundByIndex.map(\.frame)
    }

    /// Where the room for a dialog ends: at the keyboard and the bar of suggestions over it, when they are up.
    private func bottom(_ app: XCUIApplication) -> CGFloat {
        [app.keyboards.firstMatch, app.otherElements["SystemInputAssistantView"].firstMatch].filter { $0.exists && !$0.frame.isEmpty }
            .map(\.frame.minY).reduce(app.windows.firstMatch.frame.maxY, min)
    }

    /// Drags in the space beside the dialog's words, inside what scrolls: the content alone when the title and the
    /// buttons stay put, and otherwise the whole panel.
    private func drag(_ app: XCUIApplication, by distance: CGFloat) {
        let window = app.windows.firstMatch.frame
        let x = window.midX - min(OuroDialogMetrics.maxWidth, window.width - 2 * OuroDialogMetrics.margin) / 2 + 12
        let end = min(bottom(app), window.maxY - 30)
        let top = toasts(in: app).map(\.maxY).reduce(window.minY, max)
        var from = top, to = end, least = CGFloat.infinity
        for view in app.scrollViews.allElementsBoundByIndex {
            let frame: CGRect = view.frame
            guard frame.minX <= x, x <= frame.maxX, frame.width <= OuroDialogMetrics.maxWidth + 1 else { continue }
            let first: CGFloat = max(frame.minY, top), last: CGFloat = min(frame.maxY, end)
            guard last - first > 30, last - first < least else { continue }
            (from, to, least) = (first, last, last - first)
        }
        let y: CGFloat = distance < 0 ? to - 12 : from + 12
        let start: XCUICoordinate = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: distance)), withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    private func waitUntil(_ seconds: TimeInterval, _ holds: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while !holds() {
            if Date() > deadline { return false }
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

    init?(_ image: UIImage, _ area: CGRect, of screen: CGSize) {
        // Drawn upright first: a screenshot of a phone on its side can hold its pixels turned.
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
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
    }

    /// The share of points whose colour differs enough to see, or all of them when the two aren't the same size.
    func different(from other: Pixels) -> Double {
        guard bytes.count == other.bytes.count, !bytes.isEmpty else { return 1 }
        let points = bytes.count / 4
        let changed = (0..<points).filter { point in (0..<3).contains { abs(Int(bytes[point * 4 + $0]) - Int(other.bytes[point * 4 + $0])) > 12 } }
        return Double(changed.count) / Double(points)
    }
}
