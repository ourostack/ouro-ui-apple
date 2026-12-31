import OuroFeel
import XCTest

final class KeyboardFieldsPageClaims: GalleryPageClaims {
    override class var page: String { "keyboardfields" }

    @MainActor override class func voiceOver(_ app: XCUIApplication) {
        for name in ["Email", "Servings"] {
            XCTAssertTrue(app.textFields.matching(NSPredicate(format: "label == %@", name)).firstMatch.exists, "keyboardfields: no field named \(name)")
        }
    }

    /// The text field page's excuse: a one-line field scrolls sideways, which the audit reads as clipped.
    @MainActor override class func excuse(_ app: XCUIApplication) -> ((XCUIAccessibilityAuditIssue) -> Bool)? {
        TextFieldsPageClaims.excuse(app)
    }
}

@MainActor
final class KeyboardFieldTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = true }

    /// #765: on a page that scrolls, the field being typed in is all above the keyboard, its box and its description or
    /// error too, at the default text size and a larger one.
    func testAFieldLowOnAPageIsAllAboveTheKeyboard() {
        for size in [nil, "UICTContentSizeCategoryAccessibilityL"] as [String?] {
            for name in ["Email", "Servings"] {
                let what = "\(name) at \(size ?? "the default size")"
                let app = XCUIApplication()
                app.launchArguments = ["-theme", "pearl", "-page", "keyboardfields", "-scheme", "light"]
                if let size { app.launchArguments += ["-UIPreferredContentSizeCategoryName", size] }
                app.launch()
                let field = app.textFields.matching(NSPredicate(format: "label == %@", name)).firstMatch
                XCTAssertTrue(field.waitForExistence(timeout: 20), "\(what): no field")
                field.tap()
                let keyboard = app.keyboards.firstMatch
                XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "\(what): the keyboard is not up")
                // Without this element the check has nothing to judge, and would pass whatever is covered.
                let painted = app.descendants(matching: .any).matching(NSPredicate(format: "value BEGINSWITH %@", "ouro.painted.field ")).firstMatch
                XCTAssertTrue(painted.waitForExistence(timeout: 10), "\(what): the focused field does not say what it paints")
                var last = "", still = 0
                for _ in 0..<16 where still < 2 {
                    let now = painted.value as? String ?? ""
                    still = now == last ? still + 1 : 0
                    last = now
                    Thread.sleep(forTimeInterval: 0.3)
                }
                let shot = XCTAttachment(screenshot: app.screenshot())
                shot.name = "keyboard, \(what)"
                shot.lifetime = .keepAlways
                add(shot)
                let feel = OuroFeel(app)
                feel.expect(feel.clearOfChrome())
            }
        }
    }

    private static let largest = "UICTContentSizeCategoryAccessibilityXXXL"

    private func open(_ name: String, size: String? = nil, painted: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-page", "keyboardfields", "-scheme", "light", "-keyboardFields", name]
        if let size { app.launchArguments += ["-UIPreferredContentSizeCategoryName", size] }
        if let painted { app.launchEnvironment["OURO_FEEL_PAINTED"] = painted }
        app.launch()
        return app
    }

    private func field(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.textFields.matching(NSPredicate(format: "label == %@", name)).firstMatch
    }

    /// The numbers the focused field says, once they stay the same: x, y, width and height, where the keyboard starts,
    /// then its line and its box, and where the room it can be shown in starts. The keyboard's edge is iOS's own; the line is checked by the field's accessible frame.
    private func said(_ app: XCUIApplication, _ what: String) -> [CGFloat] {
        let mark = app.descendants(matching: .any).matching(NSPredicate(format: "value BEGINSWITH %@", "ouro.painted.field ")).firstMatch
        guard mark.waitForExistence(timeout: 10) else { XCTFail("\(what): no field says it has the keyboard"); return [] }
        var last = "", still = 0
        for _ in 0..<20 where still < 3 {
            let now = mark.value as? String ?? ""
            still = now == last ? still + 1 : 0
            last = now
            Thread.sleep(forTimeInterval: 0.3)
        }
        let numbers = last.split(separator: " ").compactMap { Double($0).map { CGFloat($0) } }
        guard numbers.count == 10 else { XCTFail("\(what): the field doesn't say where the keyboard and its line are: \(last)"); return [] }
        return numbers
    }

    /// The line being typed is above the keyboard and on the screen, by the frame iOS gives the field; its box is too with `box`.
    @discardableResult
    private func expectLine(of field: XCUIElement, in app: XCUIApplication, box: Bool = false, _ what: String) -> CGRect {
        let numbers = said(app, what)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "keyboard, \(what)"
        shot.lifetime = .keepAlways
        add(shot)
        guard numbers.count == 10 else { return .zero }
        let frame = field.frame
        XCTAssertLessThanOrEqual(frame.maxY, numbers[4] + 1, "\(what): the line you're typing is under the keyboard")
        XCTAssertGreaterThanOrEqual(frame.minY, app.frame.minY + 20, "\(what): the line you're typing is off the top")
        if box { XCTAssertLessThanOrEqual(numbers[7] + numbers[8], numbers[4] + 1, "\(what): its box is under the keyboard") }
        // In a scroll view of the app's own, what is above the keyboard can still be cut off by that view's edges.
        let inner = app.scrollViews["keyboard.inner"].firstMatch
        if box, inner.exists {
            XCTAssertGreaterThanOrEqual(numbers[7], inner.frame.minY - 1, "\(what): its box is cut off by the top of its scroll view")
            XCTAssertLessThanOrEqual(numbers[7] + numbers[8], inner.frame.maxY + 1, "\(what): its box is cut off by the foot of its scroll view")
        }
        return frame
    }

    private func scrollDown(_ app: XCUIApplication, from: CGFloat = 0.25, to: CGFloat = 0.45, x: CGFloat = 0.5) {
        app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: from))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: to)), withVelocity: .slow, thenHoldForDuration: 0.2)
        Thread.sleep(forTimeInterval: 1)
    }

    /// A field that can't fit above the keyboard keeps the line being typed and its box there, and Feel doesn't fail it.
    func testAFieldTooTallForTheRoomKeepsItsLineInView() {
        let app = open("tall", size: Self.largest)
        let first = field("First", in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 20), "no field")
        first.tap()
        expectLine(of: first, in: app, box: true, "tall")
        let feel = OuroFeel(app)
        feel.expect(feel.clearOfChrome())
    }

    /// In a sheet at the largest text size the line stays in view, nothing moves as you type, and after a scroll by hand
    /// typing, or going to another field, shows what you type again.
    func testASheetsFieldStaysInViewAsYouType() {
        let app = open("sheet", size: Self.largest)
        let first = field("First", in: app), second = field("Second", in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 20), "no field")
        first.tap()
        let start = expectLine(of: first, in: app, "sheet, focused")
        for letter in ["P", "i", "e"] {
            first.typeText(letter)
            XCTAssertEqual(expectLine(of: first, in: app, "sheet, typing \(letter)").minY, start.minY, accuracy: 2, "the sheet moved as \(letter) was typed")
        }
        scrollDown(app)
        XCTAssertGreaterThan(first.frame.minY, start.minY + 20, "the sheet didn't scroll by hand, so this shows nothing")
        app.typeText("s")
        XCTAssertEqual(first.value as? String, "Pies")
        expectLine(of: first, in: app, "sheet, typing after a scroll")
        scrollDown(app, from: 0.45, to: 0.15)
        XCTAssertTrue(second.exists, "no second field")
        second.tap()
        app.typeText("x")
        XCTAssertEqual(second.value as? String, "x")
        expectLine(of: second, in: app, "sheet, the second field")
    }

    /// A scroll view of the app's own, in one of our sheets or in a sheet opened from it, shows its field's whole box.
    func testAFieldInAScrollViewInsideASheetIsAboveTheKeyboard() {
        for size in [nil, Self.largest] as [String?] {
            for name in ["nested", "inner"] {
                let what = "\(name) at \(size ?? "the default size")"
                let app = open(name, size: size)
                if name == "inner" {
                    let button = app.buttons["Open"].firstMatch
                    XCTAssertTrue(button.waitForExistence(timeout: 20), "\(what): no button")
                    button.tap()
                }
                let first = field("First", in: app)
                XCTAssertTrue(first.waitForExistence(timeout: 20), "\(what): no field")
                first.tap()
                first.typeText("Pie")
                expectLine(of: first, in: app, box: true, what)
            }
        }
    }

    /// Only what the person does brings the field back: text the app changes leaves the page where they scrolled it, and
    /// Feel doesn't fail a field they scrolled away themselves.
    func testTextTheAppChangesLeavesThePageWhereItIs() {
        let app = open("app")
        let first = field("First", in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 20), "no field")
        first.tap()
        first.typeText("Pie")
        let start = expectLine(of: first, in: app, box: true, "app, typed").minY
        scrollDown(app)
        let scrolled = first.frame.minY, before = first.value as? String ?? ""
        XCTAssertGreaterThan(scrolled, start + 20, "the page didn't scroll by hand, so this shows nothing")
        waitForTheApp(toChange: first, from: before)
        XCTAssertEqual(first.frame.minY, scrolled, accuracy: 2, "the page moved when the app changed the text")
        let feel = OuroFeel(app)
        feel.expect(feel.clearOfChrome())
        app.typeText("s")
        expectLine(of: first, in: app, box: true, "app, typing after a scroll")
        // The other way: off the top, dragging beside the field and never in it.
        for _ in 0..<5 where first.frame.maxY >= app.frame.minY + 60 { scrollDown(app, from: 0.35, to: 0.12, x: 0.02) }
        XCTAssertLessThan(first.frame.maxY, app.frame.minY + 60, "the field didn't scroll off the top, so this shows nothing")
        app.typeText("t")
        expectLine(of: first, in: app, box: true, "app, typing after a scroll off the top")
        // iOS brings back the line alone, which leaves the top of its box cut off.
        let numbers = said(app, "app, off the top")
        if numbers.count == 10 { XCTAssertGreaterThanOrEqual(numbers[7], numbers[9] - 1, "the top of its box is cut off") }
    }

    private func waitForTheApp(toChange field: XCUIElement, from before: String) {
        let changed = NSPredicate { _, _ in field.value as? String != before }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: changed, object: nil)], timeout: 20), .completed, "the app didn't change the text")
        Thread.sleep(forTimeInterval: 1)
    }

    /// A short scroll view low on a page: both scroll until its field and the error under it are above the keyboard, and a
    /// scroll of the page by hand stands when the app changes the text and the error.
    func testAFieldInAShortScrollViewLowOnAPageIsAboveTheKeyboard() {
        let app = open("short")
        let first = field("First", in: app), inner = app.scrollViews["keyboard.inner"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 20), "no field")
        XCTAssertTrue(inner.exists, "no inner scroll view, so this shows nothing")
        first.tap()
        first.typeText("Pie")
        let start = expectLine(of: first, in: app, box: true, "short").minY
        let numbers = said(app, "short")
        if numbers.count == 10 {
            XCTAssertLessThanOrEqual(numbers[1] + numbers[3], min(numbers[4], inner.frame.maxY) + 1, "the error is covered")
        }
        let feel = OuroFeel(app)
        feel.expect(feel.clearOfChrome())
        scrollDown(app, from: 0.18, to: 0.33)
        let scrolled = first.frame.minY
        XCTAssertGreaterThan(scrolled, start + 20, "the page didn't scroll by hand, so this shows nothing")
        waitForTheApp(toChange: first, from: first.value as? String ?? "")
        XCTAssertEqual(first.frame.minY, scrolled, accuracy: 2, "the page moved when the app changed the text")
        app.typeText("s")
        expectLine(of: first, in: app, box: true, "short, typing after a scroll")
    }

    /// A list in a sheet at the largest text size, scrolled away by hand: typing brings its field back, and the sheet never
    /// goes one way and then back.
    func testASheetWithAListMovesOnceWhenYouTypeAgain() {
        let app = open("nested", size: Self.largest)
        let first = field("First", in: app), turns = app.descendants(matching: .any).matching(identifier: "keyboard.turns").firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 20), "no field")
        XCTAssertTrue(turns.exists, "nothing counts the sheet's turns")
        first.tap()
        first.typeText("Pie")
        let start = expectLine(of: first, in: app, box: true, "list in a sheet, typed").minY
        let numbers = said(app, "list in a sheet"), list = app.scrollViews["keyboard.inner"].firstMatch
        if numbers.count == 10 {
            // The last number is the keyboard's edge less the room's height, so it is the room's top only when the room
            // reaches the keyboard. A list that ends above it, as in an iPad's sheet, is cut off by itself or the sheet.
            let sheet = app.scrollViews.containing(NSPredicate(format: "label == %@", "First")).firstMatch
            let top = max(list.frame.maxY < numbers[4] ? sheet.frame.minY : numbers[9], list.frame.minY)
            XCTAssertGreaterThanOrEqual(numbers[7], top - 1, "the top of its box is cut off")
        }
        // An iPad's sheet has its list lower than an iPhone's drag starts.
        let isPad = UIDevice.current.userInterfaceIdiom == .pad, height = app.frame.height
        scrollDown(app, from: isPad ? (list.frame.minY + 40) / height : 0.25, to: isPad ? (list.frame.minY + 220) / height : 0.45)
        XCTAssertGreaterThan(first.frame.minY, start + 20, "nothing scrolled by hand, so this shows nothing")
        let before = Int(turns.value as? String ?? "") ?? -1
        app.typeText("s")
        expectLine(of: first, in: app, box: true, "list in a sheet, typing after a scroll")
        let after = Int(turns.value as? String ?? "") ?? 99
        XCTAssertGreaterThanOrEqual(before, 0, "the sheet's turns couldn't be read")
        // Going back from where the scroll by hand left it is one.
        XCTAssertLessThanOrEqual(after - before, 1, "the sheet went one way and then back")
    }

    /// Lines the app adds to a sheet at the largest text size scroll nothing in it, half a second after a key too. The sheet
    /// itself grows from its foot to hold them, and widens as it does, so the field is placed by the sheet's own top and width.
    func testLinesTheAppAddsDoNotScrollASheet() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "An iPad's sheet of this size has nothing to scroll")
        let app = open("lines", size: Self.largest)
        let first = field("First", in: app), lines = app.staticTexts["keyboard.lines"]
        XCTAssertTrue(first.waitForExistence(timeout: 20), "no field")
        first.tap()
        let sheet = app.scrollViews.containing(NSPredicate(format: "label == %@", "First")).firstMatch
        func place(_ what: String) -> CGFloat {
            let line = expectLine(of: first, in: app, what), around = sheet.frame
            XCTAssertGreaterThan(around.width, 0, "\(what): no sheet around the field")
            return (line.minY - around.minY) * app.frame.width / max(around.width, 1)
        }
        let start = place("lines, focused"), empty = lines.label
        first.typeText("Pie")
        XCTAssertEqual(place("lines, typed"), start, accuracy: 4, "the sheet scrolled when the app added lines just after a key")
        let before = lines.label
        XCTAssertGreaterThan(before.count, empty.count, "the app added no lines after the keys, so this shows nothing")
        let grown = NSPredicate { _, _ in lines.label.count > before.count + 8 }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: grown, object: nil)], timeout: 30), .completed, "the app added no lines")
        XCTAssertEqual(place("lines, added"), start, accuracy: 4, "the sheet scrolled when the app added lines")
    }

    /// Lines the app adds above the field push it under the keyboard in a sheet that can't grow, and the sheet brings it back.
    /// Once the person has scrolled away, it stays where they put it.
    func testLinesTheAppAddsAboveASheetsFieldLeaveItInView() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "An iPad's keyboard covers too little of a sheet for it to place itself")
        let app = open("above", size: Self.largest)
        let first = field("First", in: app), lines = app.staticTexts["keyboard.above"]
        XCTAssertTrue(first.waitForExistence(timeout: 20), "no field")
        first.tap()
        expectLine(of: first, in: app, box: true, "above, focused")
        func waitForLines(after key: String) {
            let before = lines.label.count
            app.typeText(key)
            if key == "i" { scrollDown(app, from: 0.2, to: 0.5) }
            XCTAssertEqual(lines.label.count, before, "the app added its lines too soon, so this shows nothing")
            let grown = NSPredicate { _, _ in lines.label.count > before }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: grown, object: nil)], timeout: 20), .completed, "the app added no lines")
            Thread.sleep(forTimeInterval: 1)
        }
        waitForLines(after: "P")
        expectLine(of: first, in: app, box: true, "above, lines added")
        waitForLines(after: "i")
        let numbers = said(app, "above, lines added after a scroll")
        guard numbers.count == 10 else { return }
        XCTAssertGreaterThan(first.frame.maxY, numbers[4] + 1, "the sheet went back to the field after the person scrolled away")
    }

    /// An app's identifier on a field finds that field alone, and a field that doesn't say what it draws isn't passed.
    func testTheElementForFeelTakesNoNameAndIsMissedWhenAbsent() {
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-page", "keyboardfields", "-scheme", "light"]
        app.launch()
        XCTAssertTrue(field("Servings", in: app).waitForExistence(timeout: 20), "no field")
        field("Servings", in: app).tap()
        _ = said(app, "named by the app")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "keyboard.servings").count, 1)
        app.terminate()

        let quiet = open("tall", painted: "0")
        XCTAssertTrue(field("First", in: quiet).waitForExistence(timeout: 20), "no field")
        field("First", in: quiet).tap()
        XCTAssertTrue(quiet.keyboards.firstMatch.waitForExistence(timeout: 10), "the keyboard is not up")
        Thread.sleep(forTimeInterval: 2)
        let result = OuroFeel(quiet).clearOfChrome()
        XCTAssertTrue(result.findings.contains { $0.unchecked && $0.what.contains("doesn't say what it draws") }, result.text)
    }
}
