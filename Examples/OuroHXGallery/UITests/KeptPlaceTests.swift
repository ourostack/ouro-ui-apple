import OuroHX
import XCTest

/// With `-swapLayouts 1` the gallery's Swap button moves the page from tabs to a navigation stack and back, as an app
/// does when an iPad window gets wider or an iPhone Duo is opened. The Duo itself is FoldPostureTests'.
@MainActor
final class KeptPlaceTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func launch(_ page: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-page", page, "-scheme", "light", "-swapLayouts", "1"]
        app.launch()
        XCTAssertTrue(app.buttons["gallery.swap"].waitForExistence(timeout: 20))
        return app
    }

    /// Typing goes on where it was, mid-word, in each layout.
    func testTheCaretStaysWhereItWasWhenTheLayoutIsSwapped() {
        let app = launch("textfields")
        let field = app.textFields["Email, required"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        for _ in ".com" { field.typeKey(.leftArrow, modifierFlags: []) }
        field.typeText("1")
        // Wherever the presses left the caret, short of the end: a simulator can lose one.
        let start = field.value as? String ?? ""
        XCTAssertTrue(start.contains("1") && !start.hasSuffix("1"), "the caret should start mid-word, not in \"\(start)\"")
        for (letter, typed) in [("2", "12"), ("3", "123")] {
            let value = start.replacingOccurrences(of: "1", with: typed)
            app.buttons["gallery.swap"].tap()
            let focused = app.textFields.matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
            XCTAssertTrue(focused.waitForExistence(timeout: 10), "\(letter): no field has the keyboard after the swap")
            XCTAssertEqual(focused.label, field.label)
            focused.typeText(letter)
            XCTAssertEqual(focused.value as? String, value, "typed after the swap, \(letter) should land at the caret")
        }
    }

    /// The old layout's sheet is still on its way up, and iOS refuses the new layout's until that one has gone (#704).
    func testASheetOpenAtLaunchStaysOpenWhenTheLayoutIsSwappedAsItOpens() {
        sheetStaysOpen(["-foldSheet", "1"], holding: { $0.textFields.matching(identifier: "fold.sheet.own.name") }, closedBy: "Done")
    }

    func testOurSheetOpenAtLaunchStaysOpenWhenTheLayoutIsSwappedAsItOpens() {
        sheetStaysOpen(["-open", "1"], holding: { $0.buttons.matching(identifier: "Save") }, closedBy: "Close")
    }

    /// The new layout opens its sheet a moment after it appears, with the old one's still on its way up.
    func testASheetTheNewLayoutOpensLateIsShownWhenTheLayoutIsSwapped() {
        sheetStaysOpen(["-openLate", "1"], holding: { $0.buttons.matching(identifier: "Save") }, closedBy: "Close")
    }

    /// Launches with a sheet opening, swaps the layout as it rises, and looks for one sheet that closes.
    private func sheetStaysOpen(_ arguments: [String], holding: (XCUIApplication) -> XCUIElementQuery, closedBy button: String, line: UInt = #line) {
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-page", "sheet", "-scheme", "light", "-swapLayouts", "1", "-swapAfter", "0.2"] + arguments
        app.launch()
        // Past the first layout's sheet, which can show for a moment.
        sleep(6)
        let inside = holding(app)
        XCTAssertTrue(inside.firstMatch.waitForExistence(timeout: 10), "the sheet went with the first layout", line: line)
        XCTAssertEqual(inside.count, 1, line: line)
        app.buttons[button].firstMatch.tap()
        XCTAssertTrue(inside.firstMatch.waitForNonExistence(timeout: 10), "\(button) should close the sheet", line: line)
        // The page can be read again, in the new layout.
        XCTAssertTrue(app.buttons["gallery.swap"].waitForExistence(timeout: 10), line: line)
        XCTAssertEqual(app.buttons["gallery.swap"].value as? String, "1", "the layout was never swapped", line: line)
    }

    /// The app is told once that a sheet closed, whether it closed before the layout was swapped, as it was, while the
    /// new layout's was held back, or after (#741).
    func testASheetReportsThatItClosedOnceWhenTheLayoutIsSwapped() {
        continueAfterFailure = true
        for kind in ["ours", "own"] {
            for (swap, close) in [("4", "2"), ("2.1", "2"), ("2", nil), ("0.3", nil), ("0.2", "0.5"), ("0.2", "1"), ("0.2", "4")] as [(String, String?)] {
                let app = handover(kind, swapAfter: swap, close.map { ["-handoverClose", $0] } ?? ["-handoverCloseWithSwap", "1"])
                sleep(6)
                let at = "\(kind), swapped at \(swap) s and closed at \(close ?? swap) s"
                XCTAssertFalse(app.staticTexts["handover.inside"].exists, "\(at): the sheet is still up")
                closedOnce(app, at)
                XCTAssertEqual(app.buttons["gallery.swap"].value as? String, "1", "\(at): the layout was never swapped")
            }
        }
    }

    /// Closed in the update that swaps the layout, before or as the sheet rises: none is left on screen (#741). Whether it
    /// was seen, and so reported, depends on the moment.
    func testASheetClosedWithTheLayoutBeforeItRisesIsNotLeftUp() {
        continueAfterFailure = true
        for (kind, swap) in [("ours", "0"), ("ours", "0.05"), ("own", "0"), ("own", "0.05")] {
            let app = handover(kind, swapAfter: swap, ["-handoverCloseWithSwap", "1"])
            sleep(5)
            XCTAssertFalse(app.staticTexts["handover.inside"].exists, "\(kind), at \(swap) s: the sheet is still up")
            let closes = app.staticTexts["handover.closes"]
            XCTAssertTrue(closes.waitForExistence(timeout: 10))
            XCTAssertNotEqual(closes.label, "Closed 2 times", "\(kind), at \(swap) s")
            XCTAssertEqual(app.buttons["gallery.swap"].value as? String, "1", "\(kind), at \(swap) s: the layout was never swapped")
        }
    }

    /// The new layout has the sheet open while the old one's is asked for, rising, at rest, leaving or gone (#741).
    func testASheetIsShownOnceAndClosesWheneverTheLayoutIsSwapped() {
        continueAfterFailure = true
        for kind in ["ours", "own"] {
            // `late`: the new layout opens it that long after it appears. `again`: a third layout, that long after.
            let moments: [(swap: String, late: String?, again: String?)] = [
                ("0", nil, nil), ("0.05", nil, nil), ("0.1", nil, nil), ("0.3", nil, nil), ("0.8", nil, nil), ("2", nil, nil),
                ("0", "0", nil), ("0.2", "0.3", nil), ("0.2", "0.8", nil), ("2", "0", nil), ("2", "0.2", nil),
                ("0", nil, "0.03"), ("0.2", nil, "0.1"),
            ]
            for (swap, late, again) in moments {
                let app = handover(kind, swapAfter: swap, (late.map { ["-handoverLate", $0] } ?? []) + (again.map { ["-swapAgain", $0] } ?? []))
                sleep(6)
                let at = "\(kind), swapped at \(swap) s, opened late: \(late ?? "no"), swapped again: \(again ?? "no")"
                let inside = app.staticTexts.matching(identifier: "handover.inside")
                guard inside.firstMatch.waitForExistence(timeout: 5) else { XCTFail("\(at): no sheet"); continue }
                XCTAssertEqual(inside.count, 1, at)
                app.buttons["Close"].firstMatch.tap()
                XCTAssertTrue(inside.firstMatch.waitForNonExistence(timeout: 10), "\(at): Close should close it")
                closedOnce(app, at)
                XCTAssertEqual(app.buttons["gallery.swap"].value as? String, again == nil ? "1" : "2", "\(at): the layout was not swapped that often")
            }
        }
    }

    /// The old layout is still fading out, its view not gone, as the app closes the new one's sheet (#741).
    func testASheetClosedWhileTheOldLayoutFadesReportsOnce() {
        continueAfterFailure = true
        for kind in ["ours", "own"] {
            let app = handover(kind, swapAfter: "2", ["-swapAnimated", "1", "-handoverClose", "2.5"])
            sleep(6)
            XCTAssertFalse(app.staticTexts["handover.inside"].exists, "\(kind): the sheet is still up")
            closedOnce(app, kind)
            XCTAssertEqual(app.buttons["gallery.swap"].value as? String, "1", "\(kind): the layout was never swapped")
        }
    }

    /// The person closes the sheet while the old layout fades out. The new layout's, held back until then, stays closed, even
    /// when each layout keeps its own open state (`late`) (#741).
    func testASheetThePersonClosesWhileTheOldLayoutFadesStaysClosed() {
        continueAfterFailure = true
        for kind in ["ours", "own"] {
            for (late, button) in [(nil, false), ("0.2", false), ("0.2", true)] as [(String?, Bool)] {
                let app = handover(kind, swapAfter: "2", ["-swapAnimated", "1", "-handoverPersonCloses", "2.6", "-handoverAppButton", button ? "1" : "0"] + (late.map { ["-handoverLate", $0] } ?? []))
                sleep(6)
                let at = "\(kind), opened late: \(late ?? "no"), by the app's button: \(button)"
                XCTAssertFalse(app.staticTexts["handover.inside"].exists, "\(at): the sheet came back")
                closedOnce(app, at)
                XCTAssertEqual(app.buttons["gallery.swap"].value as? String, "1", "\(at): the layout was never swapped")
            }
        }
    }

    /// The new layout closes the sheet as it appears, and hears nothing more of it as it goes in turn (#741).
    func testASheetTheNewLayoutClosesAsItAppearsReportsOnce() {
        continueAfterFailure = true
        for kind in ["ours", "own"] {
            let app = handover(kind, swapAfter: "2", ["-handoverCloseOnArrival", "1", "-swapAgain", "2"])
            sleep(6)
            closedOnce(app, kind)
            XCTAssertEqual(app.buttons["gallery.swap"].value as? String, "2", "\(kind): the layout was never swapped")
        }
    }

    /// The old layout takes a second to fade out, its sheet at rest or still rising, and iOS refuses the new layout's until
    /// it has gone (#741).
    func testASheetStaysOpenWhileTheOldLayoutFades() {
        continueAfterFailure = true
        for kind in ["ours", "own"] {
            // `late`: the new layout opens it that long after it appears. `again`: the first layout is back, that long after.
            // The early swaps catch the sheet as it rises: before #741's fix, one launch in six lost the app's own there.
            for (swap, late, again) in [("2", nil, nil), ("0", nil, nil), ("0.05", nil, nil), ("0.2", nil, nil), ("0.3", nil, nil), ("2", "0.5", nil), ("2", nil, "0.5")] as [(String, String?, String?)] {
                let app = handover(kind, swapAfter: swap, ["-swapAnimated", "1"] + (late.map { ["-handoverLate", $0] } ?? []) + (again.map { ["-swapAgain", $0] } ?? []))
                sleep(6)
                let at = "\(kind), swapped at \(swap) s, opened late: \(late ?? "no"), swapped again: \(again ?? "no")"
                let inside = app.staticTexts.matching(identifier: "handover.inside")
                guard inside.firstMatch.waitForExistence(timeout: 5) else { XCTFail("\(at): no sheet"); continue }
                XCTAssertEqual(inside.count, 1, at)
                app.buttons["Close"].firstMatch.tap()
                XCTAssertTrue(inside.firstMatch.waitForNonExistence(timeout: 10), "\(at): Close should close it")
                closedOnce(app, at)
                XCTAssertEqual(app.buttons["gallery.swap"].value as? String, again == nil ? "1" : "2", "\(at): the layout was not swapped that often")
            }
        }
    }

    /// Rows with a sheet of the same type each hear of their own (#741).
    func testRowsWithTheSameSheetEachReportTheirOwn() {
        let app = handover("rows", swapAfter: "60", [])
        XCTAssertTrue(app.buttons["Next"].waitForExistence(timeout: 20))
        sleep(3)
        app.buttons["Next"].tap()
        XCTAssertTrue(app.staticTexts["Second"].waitForExistence(timeout: 10), "the second row's sheet did not open")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Second"].waitForNonExistence(timeout: 10), "Close should close the second row's sheet")
        for row in ["First", "Second"] {
            let closes = app.staticTexts["handover.\(row)"]
            XCTAssertTrue(closes.waitForExistence(timeout: 10))
            sleep(1)
            XCTAssertEqual(closes.label, "\(row) closed 1 times")
        }
    }

    /// The second row's sheet is opened with the first's still up: it waits, and each row hears of its own (#741).
    func testRowsWithTheirSheetsOpenTogetherEachReportTheirOwn() {
        rowsOpenTogether(swapAfter: "60", [], loaded: 3)
    }

    /// The same when the rows' layout changes around them, and the second row loads after that (#791).
    func testARowThatLoadsAfterTheLayoutChangesKeepsItsSheet() {
        let app = rowsOpenTogether(swapAfter: "2", ["-swapStays", "1", "-rowLoads", "4"], loaded: 6)
        XCTAssertEqual(app.buttons["gallery.swap"].value as? String, "1", "the layout never changed")
    }

    @discardableResult private func rowsOpenTogether(swapAfter: String, _ arguments: [String], loaded: UInt32) -> XCUIApplication {
        let app = handover("rows", swapAfter: swapAfter, arguments)
        XCTAssertTrue(app.buttons["Both"].waitForExistence(timeout: 20))
        // Until the second row is there.
        sleep(loaded)
        app.buttons["Both"].tap()
        sleep(1)
        XCTAssertTrue(app.staticTexts["First"].exists, "the first row's sheet went")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Second"].waitForExistence(timeout: 10), "the second row's sheet did not open")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Second"].waitForNonExistence(timeout: 10), "Close should close the second row's sheet")
        for row in ["First", "Second"] {
            let closes = app.staticTexts["handover.\(row)"]
            XCTAssertTrue(closes.waitForExistence(timeout: 10))
            sleep(1)
            XCTAssertEqual(closes.label, "\(row) closed 1 times")
        }
        return app
    }

    /// Read a moment after the page can be, so that a second report would be in.
    private func closedOnce(_ app: XCUIApplication, _ at: String) {
        let closes = app.staticTexts["handover.closes"]
        XCTAssertTrue(closes.waitForExistence(timeout: 10), at)
        sleep(1)
        XCTAssertEqual(closes.label, "Closed 1 times", at)
    }

    private func handover(_ kind: String, swapAfter: String, _ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-page", "sheet", "-scheme", "light", "-swapLayouts", "1",
                               "-swapAfter", swapAfter, "-handover", kind] + arguments
        app.launch()
        return app
    }

    func testThePageStaysWhereItWasScrolledWhenTheLayoutIsSwapped() throws {
        let app = launch("items")
        app.swipeUp(velocity: .slow)
        sleep(2)
        let height = app.windows.firstMatch.frame.height
        // Words near the top of the page, clear of both layouts' bars.
        let words = try XCTUnwrap(app.staticTexts.allElementsBoundByIndex.first { $0.frame.minY > height * 0.25 && $0.frame.maxY < height * 0.6 && !$0.label.isEmpty })
        let (label, start) = (words.label, words.frame.minY)
        let nth = app.staticTexts.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex.firstIndex { $0.frame.minY == start } ?? 0
        func now() -> CGFloat { app.staticTexts.matching(NSPredicate(format: "label == %@", label)).element(boundBy: nth).frame.minY }
        app.buttons["gallery.swap"].tap()
        sleep(2)
        // The two layouts' bars differ in height, by no more than a large title.
        XCTAssertEqual(now(), start, accuracy: 110, "\"\(label)\" moved when the layout was swapped")
        app.buttons["gallery.swap"].tap()
        sleep(2)
        XCTAssertEqual(now(), start, accuracy: 8, "\"\(label)\" is not back where it was")
    }
}
