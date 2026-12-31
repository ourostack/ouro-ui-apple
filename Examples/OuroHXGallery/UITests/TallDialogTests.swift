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
                checkAllIsReached(in: app, "long", name)
                app.terminate()
            }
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

    private func launch(_ kind: String, size: String?, sideways: Bool, toasts: Int = 0) -> XCUIApplication {
        let app = XCUIApplication()
        XCUIDevice.shared.orientation = sideways ? .landscapeLeft : .portrait
        app.launchArguments = ["-theme", "pearl", "-page", "dialogs", "-open", "0", "-scheme", "light", "-rootDialog", kind, "-rootDialogToasts", "\(toasts)"]
        if let size { app.launchArguments += ["-UIPreferredContentSizeCategoryName", size] }
        app.launch()
        XCTAssertTrue(app.buttons[kind == "confirm" ? "Cancel" : "Close"].firstMatch.waitForExistence(timeout: 30), "the dialog never opened")
        XCTAssertTrue(waitUntil(10) { let window = app.windows.firstMatch.frame; return (window.width > window.height) == sideways }, "the device never turned")
        sleep(1)
        return app
    }

    /// The parts of a dialog, top first.
    private func parts(_ kind: String, in app: XCUIApplication) -> [(String, XCUIElement)] {
        if kind == "confirm" {
            return [("title", app.staticTexts["Delete this cookbook?"]), ("Cancel", app.buttons["Cancel"].firstMatch), ("Delete", app.buttons["Delete"].firstMatch)]
        }
        return [("title", app.staticTexts["Edit note"]), ("description", app.staticTexts["It shows on the recipe."]), ("Close", app.buttons["Close"].firstMatch),
                ("field", app.textFields["Note"]), ("last line", app.staticTexts["Last line."]),
                ("Discard", app.buttons["Discard"].firstMatch), ("Save", app.buttons["Save"].firstMatch)]
    }

    /// Each part is wholly in sight at some place on the way from the dialog's top to its end.
    private func checkAllIsReached(in app: XCUIApplication, _ kind: String, _ name: String) {
        for _ in 0..<12 where !isClear(parts(kind, in: app)[0].1, in: app) { drag(app, by: 90) }
        var left = parts(kind, in: app)
        var still = 0
        for step in 0..<40 {
            _ = waitUntil(1) { left.removeAll { self.isClear($0.1, in: app) }; return left.isEmpty }
            if step == 0 { attach(app, name) }
            if left.isEmpty { break }
            let before = left[left.count - 1].1.frame
            drag(app, by: -60)
            still = left[left.count - 1].1.frame == before ? still + 1 : 0
            if still == 3 { break }
        }
        if !left.isEmpty { attach(app, "\(name), never reached") }
        XCTAssertEqual(left.map { "\($0.0) at \($0.1.frame)" }, [], "\(name): never wholly in sight, in a window of \(app.windows.firstMatch.frame)")
    }

    private func bring(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<30 where !isClear(element, in: app) { drag(app, by: -60) }
        for _ in 0..<30 where !isClear(element, in: app) { drag(app, by: 60) }
    }

    /// Whether all of `element` is on the screen and nothing is over it: no toast, no keyboard, no edge of the dialog.
    private func isClear(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        guard element.exists else { return false }
        let frame = element.frame
        guard !frame.isEmpty, app.windows.firstMatch.frame.contains(frame), frame.maxY <= bottom(app) + 1, element.isHittable else { return false }
        return toasts(in: app).allSatisfy { frame.intersection($0.insetBy(dx: 0, dy: 1)).isEmpty }
    }

    private func toasts(in app: XCUIApplication) -> [CGRect] {
        app.descendants(matching: .any).matching(identifier: OuroToastMetrics.toastIdentifier).allElementsBoundByIndex.map(\.frame)
    }

    /// Where the room for a dialog ends: at the keyboard, when it is up.
    private func bottom(_ app: XCUIApplication) -> CGFloat {
        let window = app.windows.firstMatch.frame, keyboard = app.keyboards.firstMatch
        return keyboard.exists && !keyboard.frame.isEmpty ? min(window.maxY, keyboard.frame.minY) : window.maxY
    }

    /// Drags in the space beside the dialog's words, from near the end of its room, below any toast.
    private func drag(_ app: XCUIApplication, by distance: CGFloat) {
        let window = app.windows.firstMatch.frame
        let x = window.midX - min(OuroDialogMetrics.maxWidth, window.width - 2 * OuroDialogMetrics.margin) / 2 + 12
        let low = bottom(app) - 60
        let start = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: distance < 0 ? low : low - 40))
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
