import OuroHX
import XCTest

/// Core's sheet case that takes a finger, `drag-scrollable-body-closes-it`, done on the running gallery: a Mac, where the
/// kit does every other behaviour case (`ReplayKitTests`), has no touch. It prints core's line for the case, which web's
/// cross-kit grid reads from this job's log.
extension ComponentClaimTests {
    func testCoresDragClosesTheSheet() throws {
        try skipOnAnIPad()
        struct Spec: Decodable { var behaviour: [BehaviourReplay.Case] }
        let url = try XCTUnwrap(Bundle(for: ComponentClaimTests.self).url(forResource: "sheet.spec", withExtension: "json"))
        let cases = try JSONDecoder().decode(Spec.self, from: Data(contentsOf: url)).behaviour.filter(\.needsTouch)
        XCTAssertFalse(cases.isEmpty, "core's sheet spec has no case with a drag")
        for one in cases {
            var problems: [String]
            do { problems = BehaviourReplay.problems(one.steps, try replay(one)) } catch { problems = ["\(error)"] }
            print(BehaviourReplay.line("sheet", one.id, problems))
            XCTAssertEqual(problems, [], one.id)
        }
    }

    /// The reasons the drag must not be taken for, and a drag let go early, which closes nothing.
    func testAnAppHearsHowItsSheetClosed() throws {
        try skipOnAnIPad()
        let app = launch("sheet", open: false, extra: ["-sheetReplay", "1"])
        let sheet = app.descendants(matching: .any)[OuroSheetMetrics.accessibilityIdentifier].firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "the sheet never opened")

        sleep(1)
        // By the title: iOS picks a row the finger starts on when it lets go, which closes this sheet (#1030).
        let from = title(of: sheet)
        from.press(forDuration: 0, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 40)), withVelocity: 100, thenHoldForDuration: 0.5)
        sleep(1)
        XCTAssertTrue(sheet.exists, "a drag of 40 points, let go at rest, closed the sheet")

        app.buttons[OuroSheetMetrics.closeIdentifier].tap()
        try reopen(app, sheet, after: ["close-button"])
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
        try reopen(app, sheet, after: ["close-button", "outside-press"])
        // The app's own code closes it, which the app already knows.
        app.buttons["Apple"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "choosing a cookbook left the sheet open")
        XCTAssertEqual(try heard(app).fires.map(\.reason), ["close-button", "outside-press"])
    }

    /// The app's own `dismiss()` is the app's, whatever a finger is doing to the cookbooks or the sheet at that moment.
    func testAnAppsOwnDismissIsNotADrag() throws {
        try skipOnAnIPad()
        // How far they scroll before the app calls it, or what the sheet does, and the drag that takes them there.
        let ways: [(name: String, when: String, drag: (down: CGFloat, velocity: XCUIGestureVelocity, hold: TimeInterval)?)] = [
            ("nobody touching it", "0", nil),
            ("a finger that stays down", "40", (-150, 100, 2)),
            ("a finger that lifts as the sheet leaves", "40", (-75, 100, 0)),
            ("a flicked list still coasting", "160", (-130, 1500, 0)),
            ("a finger pulling the sheet away", "pull", (120, 100, 2)),
            ("the sheet springing back", "let-go", (60, 100, 0.5)),
        ]
        for way in ways {
            let app = launch("sheet", open: false, extra: ["-sheetReplay", "1", "-sheetReplayDismiss", way.when])
            let sheet = app.descendants(matching: .any)[OuroSheetMetrics.accessibilityIdentifier].firstMatch
            if let drag = way.drag {
                XCTAssertTrue(sheet.waitForExistence(timeout: 10), "the sheet never opened, with \(way.name)")
                sleep(1)
                // Let go by the title: a row under the finger would be picked, which closes the sheet too (#1030).
                let from = way.when == "let-go" ? title(of: sheet) : try scrolling(in: sheet).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: drag.down < 0 ? 0.9 : 0.1))
                from.press(forDuration: 0, thenDragTo: from.withOffset(CGVector(dx: 0, dy: drag.down)), withVelocity: drag.velocity, thenHoldForDuration: drag.hold)
            }
            let deadline = Date(timeIntervalSinceNow: 15)
            while Date() < deadline, (try? self.heard(app).gone) != 1 { usleep(200_000) }
            sleep(1)
            let told = try self.heard(app)
            XCTAssertEqual(told.fires.map(\.reason), [], "with \(way.name), the app heard a person close the sheet it closed itself")
            XCTAssertEqual(told.gone, 1, "with \(way.name)")
            app.terminate()
        }
    }

    private func title(of sheet: XCUIElement) -> XCUICoordinate {
        sheet.staticTexts["Choose a cookbook"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    }

    private func reopen(_ app: XCUIApplication, _ sheet: XCUIElement, after reasons: [String]) throws {
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "the sheet stayed open, where the app should hear \(reasons.last ?? "")")
        XCTAssertEqual(try heard(app).fires.map(\.reason), reasons)
        app.buttons["Open cookbook"].tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "the sheet didn't open again")
        sleep(1)
    }

    private func replay(_ one: BehaviourReplay.Case) throws -> [BehaviourReplay.Observation] {
        guard one.start.case == "scrolling-cookbooks", one.start.state == nil else { throw Unsent("the gallery has no page for \(one.start.case)") }
        var height: CGFloat = 324
        var (app, sheet) = try opened(height)
        let short = 240 - (try scrolling(in: sheet)).frame.height
        if abs(short) > 2 {
            height += short / OuroSheetMetrics.drawnScale
            app.terminate()
            (app, sheet) = try opened(height)
        }
        return try one.steps.map { step in
            guard let drag = step.input.drag, drag.target.slot == "content", drag.direction == "down", drag.scroll == "top" else {
                throw Unsent("an iPhone's replay does only a drag down from the top of the content, not \(step.input.words)")
            }
            let body = try scrolling(in: sheet), shown = body.frame, row = app.buttons["Apple"].frame
            print("sheet/\(one.id): the body shows \(shown.height) points, a row is \(row.height)")
            guard abs(shown.height - 240) <= 8, abs(row.height - 44) <= 1 else {
                throw Unsent("the body shows \(shown.height) points and a row is \(row.height), where the case has 240 and 44")
            }
            // As core has it: from a tenth of the way down the middle, straight down, let go while moving.
            let from = body.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)), far = shown.height * drag.distance
            from.press(forDuration: 0, thenDragTo: from.withOffset(CGVector(dx: 0, dy: far)),
                       withVelocity: XCUIGestureVelocity(far / (drag.durationMs / 1000)), thenHoldForDuration: 0)
            let closed = sheet.waitForNonExistence(timeout: 3)
            // Long enough for a second close to be heard too.
            sleep(1)
            let told = closed ? try self.heard(app) : Heard()
            return BehaviourReplay.Observation(state: ["open": .bool(!closed)], fires: told.fires, focus: nil, announce: told.announce)
        }
    }

    private func opened(_ height: CGFloat) throws -> (XCUIApplication, XCUIElement) {
        let app = launch("sheet", open: false, extra: ["-sheetReplay", "1", "-sheetReplayHeight", "\(height)"])
        let sheet = app.descendants(matching: .any)[OuroSheetMetrics.accessibilityIdentifier].firstMatch
        guard sheet.waitForExistence(timeout: 10) else { throw Unsent("the sheet never opened") }
        sleep(1)
        return (app, sheet)
    }

    /// The part of the sheet that scrolls: the innermost scroll view, inside the one the whole sheet scrolls in at the
    /// accessibility sizes.
    private func scrolling(in sheet: XCUIElement) throws -> XCUIElement {
        let all = sheet.scrollViews.allElementsBoundByIndex
        print("the sheet's scroll views: \(all.map(\.frame))")
        guard let body = all.last else { throw Unsent("the sheet has no scroll view") }
        return body
    }

    private struct Heard: Decodable {
        var fires: [BehaviourReplay.Fired] = []
        var announce: [String] = []
        var gone = 0
    }

    /// What the page behind the sheet says the app heard. It can be read once the sheet has gone.
    private func heard(_ app: XCUIApplication) throws -> Heard {
        let text = app.staticTexts["sheet.heard"]
        guard text.waitForExistence(timeout: 5) else { throw Unsent("the page doesn't say what the app heard") }
        return try JSONDecoder().decode(Heard.self, from: Data(text.label.utf8))
    }

    private struct Unsent: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    private func skipOnAnIPad() throws {
        if UIDevice.current.userInterfaceIdiom == .pad { throw XCTSkip("Core's case is a sheet from the bottom edge; an iPad puts it in the middle.") }
    }
}
