import Foundation
import CoreGraphics
@testable import OuroFeelCore
import Testing

/// The iPhone Duo's cover screen, with frames measured off Ari's screenshots (2026-12-22): the clock is a column at the
/// top right and the tabs a rail at the lower right.
private let cover = CGRect(x: 0, y: 0, width: 466, height: 678)
private let clock = FeelChrome(kind: .status, key: "status area", frame: CGRect(x: 391, y: 82, width: 56, height: 68))
private let rail = FeelChrome(kind: .bar, key: "Tab Bar", frame: CGRect(x: 394, y: 443, width: 49, height: 212))
private let phone = CGRect(x: 0, y: 0, width: 402, height: 874)
private let list = CGRect(x: 0, y: 0, width: 466, height: 678)

private func row(_ key: String, x: CGFloat = 20, y: CGFloat, width: CGFloat, scroll: CGRect? = list) -> FeelElement {
    FeelElement(key: key, type: "text", frame: CGRect(x: x, y: y, width: width, height: 44), scroll: scroll)
}

@Suite struct ClearTests {
    /// #765: iOS scrolls only the line of text clear of the keyboard, and the field's box ends 11 pt below it.
    @Test func aFocusedFieldIsAllAboveTheKeyboard() {
        func judge(_ y: CGFloat, _ height: CGFloat = 66, scrolled: Bool = false) -> [FeelFinding] {
            FeelClear.underKeyboard([FeelPaintedField(frame: CGRect(x: 16, y: y, width: 370, height: height), scrolled: scrolled)], keyboardTop: 505, pose: "p")
        }
        #expect(judge(450).map(\.what) == ["the field you're typing in is under the keyboard by 11 pt, counting its box, error and description, in p"])
        #expect(judge(438, 67.5).isEmpty, "a shared edge")
        #expect(judge(700).map(\.what) == ["the field you're typing in is wholly under the keyboard in p"], "a page that can't scroll it clear")
        #expect(judge(450, scrolled: true).isEmpty && judge(700, scrolled: true).isEmpty, "scrolled away by hand")
    }

    /// At the largest sizes a field with a long description is taller than the room above the keyboard.
    @Test func aFieldTooTallForTheRoomIsJudgedByItsLine() {
        func judge(line: ClosedRange<CGFloat>?, box: ClosedRange<CGFloat>?) -> [FeelFinding] {
            FeelClear.underKeyboard([FeelPaintedField(frame: CGRect(x: 16, y: 80, width: 370, height: 600), line: line, box: box, roomTop: 60)], keyboardTop: 505, pose: "p")
        }
        #expect(judge(line: 400...440, box: 380...460).count == 1, "the error under it fits too, and is covered")
        #expect(judge(line: 100...140, box: 80...160).isEmpty, "the error is too long to fit")
        #expect(judge(line: 470...530, box: 450...550).count == 1, "the line itself is covered")
        #expect(judge(line: nil, box: nil).map(\.unchecked) == [true])
    }

    @Test func aFieldThatSaysNothingIsNotPassed() {
        func judge(_ y: CGFloat) -> FeelFinding? {
            FeelClear.unsaidUnderKeyboard(CGRect(x: 16, y: y, width: 370, height: 22), keyboardTop: 505, pose: "p")
        }
        #expect(judge(490)?.unchecked == true, "the person may have scrolled it there")
        #expect(judge(470)?.unchecked == true)
        #expect(judge(200) == nil)
        func search(_ y: CGFloat) -> FeelFinding? {
            FeelClear.unsaidUnderKeyboard(CGRect(x: 16, y: y, width: 370, height: 22), scrolls: false, moves: true, keyboardTop: 505, pose: "p")
        }
        #expect(search(490)?.unchecked == true && search(470) == nil, "a search field in a page that scrolls")
    }

    @Test func aFloatingKeyboardOverTheFieldIsNoPass() {
        let keys = CGRect(x: 40, y: 400, width: 320, height: 260)
        #expect(FeelClear.underFloatingKeyboard([CGRect(x: 60, y: 500, width: 200, height: 22)], keyboard: keys, pose: "p")?.unchecked == true)
        #expect(FeelClear.underFloatingKeyboard([CGRect(x: 60, y: 300, width: 200, height: 22)], keyboard: keys, pose: "p") == nil)
        #expect(FeelClear.underFloatingKeyboard([], keyboard: keys, pose: "p") == nil)
    }

    /// On a page that doesn't scroll, a covered field is a fault and a composer pinned over the keys is where it belongs.
    @Test func aFieldOnAFixedPageIsJudgedByItsFrame() {
        func judge(_ y: CGFloat, _ height: CGFloat = 22, manyLines: Bool = false) -> FeelFinding? {
            FeelClear.unsaidUnderKeyboard(CGRect(x: 16, y: y, width: 370, height: height), scrolls: false, manyLines: manyLines, keyboardTop: 505, pose: "p")
        }
        #expect(judge(490)?.unchecked == false && judge(700, manyLines: true)?.unchecked == false)
        #expect(judge(470) == nil)
        // A notes page the size of the screen, and a tall box that starts just above the keys: the line you're on may show.
        #expect(judge(60, 700, manyLines: true)?.unchecked == true && judge(480, 200, manyLines: true)?.unchecked == true)
        #expect(judge(60, 700)?.unchecked == false)
    }

    /// Ouro HX's says it in its value, which an app's own identifier on the field leaves alone; an app's own field by its frame.
    @Test func aFocusedFieldSaysWhatItPaints() {
        let (dot, field) = (CGRect(x: 16, y: 450, width: 1, height: 1), CGRect(x: 16, y: 450.5, width: 370, height: 66))
        func read(_ value: String?, _ identifier: String = "app.field", _ frame: CGRect? = nil) -> FeelPaintedField? {
            FeelPaintedField(identifier: identifier, value: value, frame: frame ?? dot)
        }
        let said = "ouro.painted.field 16.0 450.5 370.0 66.0"
        #expect(read(said) == FeelPaintedField(frame: field))
        #expect(read(nil, "ouro.painted.field", field) == FeelPaintedField(frame: field))
        #expect(read("16 450.5 370 66") == nil && read(nil) == nil && read(said + " here") == nil)
        #expect(read(said + " 566.0")?.keyboardTop == 566)
        #expect(read(said + " - 470 20 455 50 scrolled") == FeelPaintedField(frame: field, line: 470...490, box: 455...505, scrolled: true))
        // Its own word on where its room starts comes before what the check could see.
        let inner = FeelPaintedField(identifier: "app.field", value: said + " 566 470 20 455 50 300", frame: dot, roomTop: 60)
        #expect(inner == FeelPaintedField(frame: field, line: 470...490, box: 455...505, keyboardTop: 566, roomTop: 300))
    }

    @Test func rowsUnderTheRailFailEvenInAScrollView() {
        let result = FeelClear.check(content: [row("Ethan", y: 500, width: 426)], chrome: [clock, rail], window: cover, pose: "closed")
        #expect(!result.passed)
        #expect(result.detections.count == 1)
        #expect(result.detections[0].what == "text \"Ethan\" is under the bar \"Tab Bar\" by 49×44 pt in closed")
    }

    @Test func rowsUnderTheClockColumnFail() {
        let result = FeelClear.check(content: [row("Me", y: 90, width: 426)], chrome: [clock, rail], window: cover, pose: "closed")
        #expect(result.detections.count == 1)
        #expect(result.detections.first?.what.contains("under the status area") == true)
    }

    /// A reader keeps values for its tests in text 1 pt tall, at the top of the screen (anyhoo run 51320886122).
    @Test func textTooSmallToReadIsNotContent() {
        func text(_ key: String, y: CGFloat, height: CGFloat, scroll: CGRect? = nil) -> FeelElement {
            FeelElement(key: key, type: "text", frame: CGRect(x: 400, y: y, width: 30, height: height), scroll: scroll)
        }
        func check(_ marker: FeelElement) -> FeelResult {
            FeelClear.check(content: [row("Ethan", y: 200, width: 300), marker], chrome: [clock], window: cover, pose: "closed")
        }
        #expect(check(text("reader.number", y: 90, height: 1)).passed)
        #expect(!check(text("tiny but readable", y: 90, height: 6)).passed)
        // Its whole height counts, not what the scroll view leaves in view.
        let edge = CGRect(x: 0, y: 100, width: 466, height: 578)
        #expect(!check(text("half scrolled away", y: 82.5, height: 20, scroll: edge)).passed)
        // A control that small is still a control.
        let button = FeelElement(key: "thin", type: "button", frame: CGRect(x: 400, y: 90, width: 30, height: 3), scroll: nil)
        #expect(!check(button).passed)
    }

    /// Poopalz's sources sheet pulled up on an iPhone 13 mini and 17e: iOS put its handle under the status area, 76×5 pt
    /// (poopalz run 51984743803). What the app put there still fails.
    @Test func iOSPlacesASheetsHandle() {
        let status = FeelChrome(kind: .status, key: "status area", frame: CGRect(x: 0, y: 0, width: 402, height: 60))
        let handle = CGRect(x: 163, y: 53, width: 76, height: 5)
        func check(_ key: String, floats: Bool = false) -> FeelResult {
            let words = row("Where our health facts come from", y: 90, width: 300)
            return floats
                ? FeelClear.check(content: [words], chrome: [status, FeelChrome(kind: .floating, key: key, frame: handle)], window: phone, pose: "portrait")
                : FeelClear.check(content: [words, FeelElement(key: key, type: "button", frame: handle, scroll: nil)], chrome: [status], window: phone, pose: "portrait")
        }
        #expect(check("Sheet Grabber").passed)
        #expect(check("Sheet Grabber", floats: true).passed)
        #expect(!check("Close").passed)
        #expect(!check("Close", floats: true).passed)
    }

    /// A list's row whose frame reaches the screen's edge, with nothing drawn past its words, is not under the clock. Words
    /// that run under it are, and so is a picture nobody could read.
    @Test func aRowsEmptyEndUnderTheClockIsNotCovered() {
        let chapter = CGRect(x: 20, y: 90, width: 440, height: 50), time = CGRect(x: 395, y: 85, width: 48, height: 18)
        func blank(_ colour: (CGPoint) -> [UInt8]?) -> Bool {
            FeelClear.nothingDrawn(of: chapter, under: clock.frame, parts: [time], colour: colour)
        }
        let white: [UInt8] = [255, 255, 255], ink: [UInt8] = [20, 20, 20]
        #expect(blank { $0.x < 380 || time.contains($0) ? ink : white })
        #expect(!blank { $0.x < 388 ? ink : white })
        #expect(!blank { $0.x > 420 && $0.y > 120 ? ink : white })
        #expect(!blank { _ in nil })
        // A filled button is one flat colour too, and differs from the page above and below it.
        #expect(!blank { chapter.contains($0) ? ink : white })
        // iOS names the Wi-Fi symbol, not the battery's ring around it (Anyhoo's Contents, the iPhone Duo's cover, 2026-12-25).
        let named = [CGRect(x: 399.7, y: 83, width: 37, height: 19.3), CGRect(x: 409, y: 123.3, width: 18.3, height: 13.3)]
        func ringed(_ stray: CGRect = .null) -> Bool {
            FeelClear.nothingDrawn(of: CGRect(x: 20, y: 87, width: 440, height: 50), under: CGRect(x: 399.7, y: 83, width: 37, height: 53.7), parts: named) {
                let away = hypot($0.x - 418.2, $0.y - 130.5)
                return (17...20.5).contains(away) || named[1].contains($0) || stray.contains($0) ? ink : white
            }
        }
        #expect(ringed())
        #expect(!ringed(CGRect(x: 380, y: 104, width: 40, height: 3)))
        #expect(!ringed(CGRect(x: 380, y: 125, width: 15, height: 8)))
        // Hidden whole behind the clock, with nothing drawn around it.
        #expect(!FeelClear.nothingDrawn(of: time.insetBy(dx: 4, dy: 4), under: clock.frame, parts: [time]) { _ in white })
    }

    /// iOS fades what a sheet draws beside a shut Duo's clock, so a Close there leaves a flat colour, and one above the clock
    /// is where the camera is (Poopalz's drawing sheet and its picker, run 51963283978, iOS 27.2).
    @Test func aCloseButtonInTheClocksColumnIsCovered() {
        let status = FeelChrome(kind: .status, key: "status area", frame: CGRect(x: 399.7, y: 83, width: 37, height: 53.7))
        func close(y: CGFloat) -> CGRect { CGRect(x: 394, y: y, width: 44, height: 44) }
        #expect(!FeelClear.nothingDrawn(of: close(y: 68), under: status.frame, parts: [CGRect(x: 399.7, y: 83, width: 37, height: 19.3)]) { _ in [253, 246, 236] })
        func check(_ frame: CGRect, scroll: CGRect? = nil, kind: FeelChrome.Kind? = nil) -> FeelResult {
            let button = FeelElement(key: "Close", type: "button", frame: frame, scroll: scroll)
            return FeelClear.check(content: [row("Title", y: 200, width: 300)] + (kind == nil ? [button] : []),
                                   chrome: [status] + (kind.map { [FeelChrome(kind: $0, key: "Close", frame: frame)] } ?? []), window: cover, pose: "closed")
        }
        #expect(!check(close(y: 68)).passed)
        #expect(check(close(y: 37)).detections.map(\.what) == ["button \"Close\" is under the status area by 37×44 pt in closed"])
        #expect(!check(close(y: 37), scroll: list).passed)
        #expect(!check(close(y: 37), kind: .floating).passed)
        // Below the clock, where the system puts a sheet's own Close, and beside it.
        #expect(check(close(y: 176)).passed)
        #expect(check(close(y: 37).offsetBy(dx: -44, dy: 0)).passed)
        // A wide row that only reaches in above the clock.
        #expect(check(CGRect(x: 20, y: 30, width: 440, height: 44)).passed)
        // Where the clock runs along the top there is no column.
        let phoneClock = FeelChrome(kind: .status, key: "status area", frame: CGRect(x: 0, y: 20, width: 402, height: 40))
        let top = FeelElement(key: "Close", type: "button", frame: CGRect(x: 340, y: 0, width: 44, height: 18), scroll: nil)
        #expect(FeelClear.check(content: [top], chrome: [phoneClock], window: phone, pose: "upright").passed)
    }

    @Test func aTimeInThePictureIsAClock() {
        for line in ["1:43", "13.05", "9:41 AM", " 12:00 ", "1:43 Chapter", "she rose 9:41 AM"] { #expect(FeelClear.holdsTime(line), "\(line)") }
        for line in ["Chapter VII", "143", "at 1:43 she rose", "1:4", "42%"] { #expect(!FeelClear.holdsTime(line), "\(line)") }
    }

    /// A bar's edge is level; a sheet's round corner is lower the nearer the side it is read (Spoonjoy's Add a recipe on
    /// the iPhone Duo's cover, 2026-12-24).
    @Test func aSheetsRoundCornerIsNoBar() {
        func down(_ edge: Int) -> [[UInt8]] { (0..<60).map { $0 < edge ? [200, 200, 195] : [253, 251, 245] } }
        func passes(beside: [[UInt8]]) -> Bool {
            var strip = FeelStrip(chrome: clock, top: 30, colours: down(18))
            strip.beside = beside
            return FeelClear.check(content: [row("Me", y: 200, width: 300)], chrome: [clock], strips: [strip], window: cover, pose: "closed").passed
        }
        #expect(!passes(beside: []))
        #expect(!passes(beside: down(18)))
        #expect(passes(beside: down(11)))
    }

    /// The frames SpringBoard gave on an iPhone Duo open and taller than wide, where the clock is drawn at the top right
    /// (iOS 27.1, run 52054478938), and on its cover, where they are right (#467).
    @Test func aClockReportedUpsideDownIsTurnedBack() {
        let open = CGRect(x: 0, y: 0, width: 669, height: 951)
        let time = CGRect(x: 80, y: 893, width: 37, height: 19), wifi = CGRect(x: 38, y: 896, width: 19, height: 14)
        let turned = FeelClear.rightWayUp([time, wifi], in: open)
        #expect(turned == [CGRect(x: 552, y: 39, width: 37, height: 19), CGRect(x: 612, y: 41, width: 19, height: 14)])
        let status = FeelChrome(kind: .status, key: "status area", frame: turned[0].union(turned[1]))
        #expect(FeelClear.check(content: [row("iPad", y: 890, width: 120, scroll: open)], chrome: [status], window: open, pose: "open").passed)
        #expect(FeelClear.check(content: [row("Close", y: 40, width: 640, scroll: open)], chrome: [status], window: open, pose: "open").passed,
                "what scrolls passes under it, as under an iPhone's status bar")
        #expect(!FeelClear.check(content: [row("Close", y: 40, width: 640, scroll: nil)], chrome: [status], window: open, pose: "open").passed)
        // The ring iOS draws around the wifi symbol is no part of a row that only reaches under it.
        let ring = CGRect(x: 601, y: 27, width: 41, height: 41)
        #expect(FeelClear.nothingDrawn(of: CGRect(x: 20, y: 35, width: 629, height: 27), under: status.frame, parts: turned) {
            ring.contains($0) ? [0, 0, 0] : [255, 255, 255]
        })
        let onTheCover = [CGRect(x: 400, y: 83, width: 37, height: 19), CGRect(x: 409, y: 123, width: 19, height: 14)]
        #expect(FeelClear.rightWayUp(onTheCover, in: cover) == onTheCover)
    }

    @Test func rowsBesideTheRailAndTheClockPass() {
        let rows = [row("Me", y: 90, width: 360), row("Ethan", y: 500, width: 360)]
        #expect(FeelClear.check(content: rows, chrome: [clock, rail], window: cover, pose: "closed").passed)
    }

    @Test func aFloatingButtonOverAHeadingFails() {
        let add = FeelChrome(kind: .floating, key: "pals.addButton", frame: CGRect(x: 0, y: 300, width: 88, height: 88))
        let result = FeelClear.check(content: [row("Your pals (3)", y: 320, width: 200)], chrome: [clock, add], window: cover, pose: "closed")
        #expect(result.detections.count == 1)
        #expect(result.detections.first?.what.contains("floating control \"pals.addButton\"") == true)
    }

    /// Spoonjoy's Kitchen on an iPhone 17 (run 51729235464, #507): "Saved copy" and its Close are pinned over the page,
    /// which is cut off just below them.
    @Test func whatScrolledBehindAPinnedRowIsNotCovered() {
        let close = CGRect(x: 118, y: 134, width: 12, height: 12), saved = CGRect(x: 28, y: 132, width: 81, height: 16)
        let paper: [UInt8] = [252, 250, 245], ink: [UInt8] = [38, 34, 28]
        let line = CGRect(x: 42, y: 130, width: 118, height: 18), letter = CGRect(x: 60, y: 40, width: 280, height: 146)
        func shown(_ item: CGRect, lines: [CGRect] = [line], row: [CGRect] = [saved], _ colour: (CGPoint) -> [UInt8]?) -> [CGRect] {
            FeelClear.shown(of: item, behind: close, lines: lines, row: row, others: [], window: phone, colour: colour)
        }
        // The row is on white paper of its own.
        let hidden: (CGPoint) -> [UInt8]? = { CGRect(x: 16, y: 124, width: 127, height: 32).contains($0) ? [255, 255, 255] : paper }
        func covered(_ frames: [CGRect], by control: CGRect) -> Int {
            FeelClear.check(content: frames.map { FeelElement(key: "line", type: "text", frame: $0, scroll: phone) },
                            chrome: [FeelChrome(kind: .floating, key: "xmark.circle", frame: control)], window: phone, pose: "portrait").detections.count
        }
        #expect(covered([line], by: close) == 1)
        #expect(covered(shown(line, hidden), by: close) == 0)
        let parts = [CGRect(x: 60, y: 40, width: 280, height: 94), CGRect(x: 60, y: 146, width: 280, height: 40)]
        #expect(shown(letter, hidden) == parts, "it shows on both sides of the row")
        #expect(covered(shown(letter, hidden), by: CGRect(x: 300, y: 150, width: 44, height: 44)) == 1, "another button covers the shorter part")

        #expect(shown(line) { line.contains($0) && Int($0.x) % 6 < 3 ? ink : paper } == [line], "its words show beside the button")
        #expect(shown(line, row: [], hidden) == [line], "a lone button is no row")
        #expect(shown(line) { _ in nil } == [line], "an unread picture hides nothing")
        // A row with nothing behind its words: what lies wholly under them might show, and the picture can't say.
        let under = CGRect(x: 42, y: 130, width: 90, height: 18)
        #expect(shown(under, lines: [under], hidden) == [under], "all of it is under the row's own words")
        #expect(shown(letter, lines: [letter], hidden) == [letter], "a tall item can be blank there")
        // A shelf's next card is off the screen at the same height, and a value for tests is no line of words.
        func element(_ frame: CGRect, in scroll: CGRect? = phone) -> FeelElement { FeelElement(key: "line", type: "text", frame: frame, scroll: scroll) }
        let cut = CGRect(x: 200, y: 130, width: 100, height: 18), next = CGRect(x: 420, y: 130, width: 120, height: 18)
        let unseen = [element(under), element(next), element(cut, in: CGRect(x: 0, y: 145, width: 402, height: 600)),
                      element(CGRect(x: 200, y: 138, width: 100, height: 1)), element(cut, in: nil), element(letter)]
        #expect(FeelClear.linesOnScreen(unseen, window: phone) == [under])
        #expect(shown(under, lines: FeelClear.linesOnScreen(unseen, window: phone), hidden) == [under], "no line that shows proves the row")
        #expect(FeelClear.linesOnScreen([element(line)], window: phone) == [line])
    }

    /// #507's 2026-12-27 report: a solid Saved copy row still failed where only the edge of a line was behind its Close.
    /// The letters here are drawn as in a real line, blank for its top 6 points and its bottom 4.
    @Test func aLineThatOnlyJustReachesBehindAPinnedRowIsJudgedFromThePicture() {
        let paper: [UInt8] = [252, 250, 245], ink: [UInt8] = [38, 34, 28]
        let close = CGRect(x: 118, y: 134, width: 12, height: 12), saved = CGRect(x: 28, y: 132, width: 81, height: 16)
        let solid = CGRect(x: 0, y: 124, width: 402, height: 32)
        func shown(_ item: CGRect, by control: CGRect = close, lines: [CGRect], through: Bool, hiding: CGRect? = nil, row: [CGRect] = [saved],
                   drawn: [CGRect]? = nil) -> [CGRect] {
            FeelClear.shown(of: item, behind: control, lines: lines, row: row, others: [], window: phone) { point in
                let letters = (drawn ?? lines).contains {
                    CGRect(x: $0.minX, y: $0.minY + 6, width: $0.width, height: $0.height - 10).contains(point) && Int(point.x) % 6 < 3
                }
                return letters && (through || !(hiding ?? solid).contains(point)) ? ink : paper
            }
        }
        for overlap in stride(from: 2.0, through: 12, by: 1) {
            for y in [close.maxY - overlap, close.minY + overlap - 18] {
                let line = CGRect(x: 42, y: y, width: 118, height: 18)
                #expect(!shown(line, lines: [line], through: false).contains { FeelClear.covers(close, $0) }, "\(overlap) pt at \(y) behind a solid row")
                #expect(shown(line, lines: [line], through: true) == [line], "\(overlap) pt at \(y) behind a see-through row")
                #expect(shown(line, lines: [line], through: false, row: []) == [line], "a lone button is no row")
            }
        }
        // A tall item says nothing about the row, but the line below it does.
        let letter = CGRect(x: 60, y: 40, width: 280, height: 146), next = CGRect(x: 42, y: 142, width: 118, height: 18)
        #expect(!shown(letter, lines: [next], through: false).contains { FeelClear.covers(close, $0) })
        #expect(shown(letter, lines: [next], through: true) == [letter])
        // The Close can be taller than the row's words.
        let tall = CGRect(x: 118, y: 118, width: 44, height: 44), row = CGRect(x: 0, y: 112, width: 402, height: 56)
        let low = CGRect(x: 42, y: 152, width: 200, height: 18)
        #expect(!shown(low, by: tall, lines: [low], through: false, hiding: row).contains { FeelClear.covers(tall, $0) })
        #expect(shown(low, by: tall, lines: [low], through: true, hiding: row) == [low])
        // The page can end inside a line, so what shows of it is mostly its blank top or foot.
        for (y, page) in [(144.0, CGRect(x: 0, y: 0, width: 402, height: 153)), (120, CGRect(x: 0, y: 129, width: 402, height: 700))] {
            let words = FeelElement(key: "line", type: "text", frame: CGRect(x: 42, y: y, width: 118, height: 18), scroll: page)
            let lines = FeelClear.linesOnScreen([words], window: phone), item = words.frame.intersection(page)
            #expect(shown(item, lines: lines, through: true, drawn: [words.frame]) == [item], "a line at \(y) cut off by the page's edge")
            #expect(!shown(item, lines: lines, through: false, drawn: [words.frame]).contains { FeelClear.covers(close, $0) })
        }
        // A line that shows just past the row's edge is no proof, though the row may be solid.
        #expect(shown(next, lines: [next], through: false, hiding: CGRect(x: 0, y: 130, width: 402, height: 18)) == [next])
    }

    @Test func aListMayPassUnderBarsThatRunAcross() {
        let bars = [FeelChrome(kind: .status, key: "", frame: CGRect(x: 0, y: 0, width: 402, height: 54)),
                    FeelChrome(kind: .bar, key: "Tab Bar", frame: CGRect(x: 21, y: 790, width: 360, height: 62))]
        let rows = [row("first", y: 20, width: 360, scroll: phone), row("last", y: 800, width: 360, scroll: phone)]
        #expect(FeelClear.check(content: rows, chrome: bars, window: phone, pose: "portrait").passed)
        let fixed = [row("title", y: 20, width: 360, scroll: nil)]
        #expect(!FeelClear.check(content: fixed, chrome: bars, window: phone, pose: "portrait").passed)
    }

    /// Housesitter on the iPhone Duo's cover (run 51753967283, iOS 27.2): its bar fills everything beside the clock, 334 of
    /// 466 pt, and the page scrolls out from under it.
    @Test func aBarThatFillsTheRoomBesideTheClockRunsAcross() {
        let ask = FeelChrome(kind: .floating, key: "Ask Housesitter", frame: CGRect(x: 24, y: 588, width: 334, height: 52))
        #expect(FeelClear.check(content: [row("Studio", x: 56, y: 600, width: 270)], chrome: [clock, ask], window: cover, pose: "closed").passed)
        #expect(!FeelClear.check(content: [row("fixed", x: 56, y: 600, width: 270, scroll: nil)], chrome: [clock, ask], window: cover, pose: "closed").passed)
        // The same bar with no clock beside it leaves room it could have filled, and a shorter one covers a row for good.
        #expect(!FeelClear.check(content: [row("Studio", x: 56, y: 600, width: 270)], chrome: [ask], window: cover, pose: "closed").passed)
        let short = FeelChrome(kind: .floating, key: "Add", frame: CGRect(x: 24, y: 588, width: 280, height: 52))
        #expect(!FeelClear.check(content: [row("Studio", x: 56, y: 600, width: 270)], chrome: [clock, short], window: cover, pose: "closed").passed)
    }

    /// Housesitter on an open iPhone Duo (#486): a house on one page and a Mac on the other, each with its own bottom button.
    @Test func eachPageOfAnOpenDuoHasItsOwnBar() {
        let open = CGRect(x: 0, y: 0, width: 932, height: 678)
        let left = CGRect(x: 0, y: 0, width: 454, height: 678), right = CGRect(x: 478, y: 0, width: 454, height: 678)
        func button(_ x: CGFloat, _ width: CGFloat) -> FeelChrome {
            FeelChrome(kind: .floating, key: "Restart", frame: CGRect(x: x, y: 600, width: width, height: 52))
        }
        func passes(_ x: CGFloat, _ scroll: CGRect?, _ chrome: [FeelChrome], clear: Bool = true) -> Bool {
            var studio = row("Studio", x: x, y: 604, width: 300, scroll: scroll)
            studio.comesClear = clear
            return FeelClear.check(content: [studio], chrome: chrome, window: open, pose: "open").passed
        }
        let both = [button(16, 422), button(494, 422)]
        #expect(passes(40, left, both) && passes(520, right, both))
        #expect(!passes(520, right, both, clear: false), "a page that can't bring it out hides it for good")
        #expect(!passes(520, nil, both), "what never moves stays covered")
        #expect(!passes(520, right, [button(494, 200)]), "a short button covers a row for good")
        #expect(!passes(520, open, [button(494, 422)]), "a page as wide as the window has room beside the button")
        #expect(!passes(300, right, [button(100, 422)]), "a button over the other page is no bar of this one")
        let strip = CGRect(x: 478, y: 596, width: 454, height: 60), offScreen = CGRect(x: 478, y: 596, width: 454, height: 678)
        #expect(!passes(520, strip, [button(494, 422)]), "nothing comes out of a strip the button covers")
        let high = FeelChrome(kind: .floating, key: "Ask", frame: CGRect(x: 494, y: 304, width: 422, height: 52))
        var hidden = row("Studio", x: 520, y: 306, width: 300, scroll: CGRect(x: 478, y: 300, width: 454, height: 60))
        hidden.comesClear = true
        #expect(!FeelClear.check(content: [hidden], chrome: [high, button(494, 422)], window: open, pose: "open").passed,
                "the space down to a bar below the strip is no room in it")
        #expect(!passes(520, offScreen, [button(494, 422)]), "nor of a page that is mostly off the screen")
        let above = FeelChrome(kind: .floating, key: "Ask", frame: CGRect(x: 494, y: 544, width: 422, height: 52))
        #expect(!passes(520, CGRect(x: 478, y: 542, width: 454, height: 112), [above, button(494, 422)]), "nor where two buttons cover it all")
        // The page is pulled to see: 48 pt up for this row, and what was hidden must come out.
        let up = row("Up", x: 520, y: 200, width: 300, scroll: right), studio = row("Studio", x: 520, y: 604, width: 300, scroll: right)
        let under = FeelClear.underPageBars([up, studio], chrome: both, window: open)
        let needed = 600 - studio.frame.maxY
        #expect(under.map(\.item) == [1])
        #expect(under.map(\.area) == [studio.frame])
        #expect(under.map(\.move) == [needed])
        #expect(FeelClear.underPageBars([row("fixed", x: 520, y: 604, width: 300, scroll: nil)], chrome: both, window: open).isEmpty)
        func comesOut(_ move: CGFloat) -> Bool { FeelClear.isClear(studio.frame, movedBy: move, in: right, chrome: both, window: open) }
        #expect(comesOut(-90))
        #expect(!comesOut(0) && !comesOut(-10), "a page that goes 10 pt leaves its last row under the button")
        #expect(!comesOut(-700), "off the page is not out in the open")
        // A paragraph taller than the room between two bars comes out line by line, so only its hidden end is judged.
        let title = FeelChrome(kind: .floating, key: "Title", frame: CGRect(x: 494, y: 0, width: 422, height: 52))
        let long = FeelElement(key: "long", type: "text", frame: CGRect(x: 520, y: 80, width: 300, height: 560), scroll: right)
        #expect(FeelClear.underPageBars([long], chrome: both + [title], window: open).map(\.area) == [CGRect(x: 520, y: 600, width: 300, height: 40)])
        // Under both bars, each hides its own part, and one coming out says nothing for the other.
        let both20 = FeelElement(key: "longer", type: "text", frame: CGRect(x: 520, y: 20, width: 300, height: 620), scroll: right)
        #expect(Set(FeelClear.underPageBars([both20], chrome: both + [title], window: open).map(\.move)) == [-40, 32])
    }

    /// Housesitter's Mac page on an open Duo: "Restart" floats right above "Ask about it", so 96 pt up, enough for the one, left a
    /// row under the other (run 52226882269).
    @Test func aRowComesOutFromUnderEveryButtonStackedOnIt() {
        let window = CGRect(x: 0, y: 0, width: 951, height: 669), right = CGRect(x: 499.7, y: 0, width: 451.3, height: 669)
        let restart = FeelChrome(kind: .floating, key: "Restart", frame: CGRect(x: 523.7, y: 509, width: 319.3, height: 56))
        let ask = FeelChrome(kind: .floating, key: "Ask", frame: CGRect(x: 523.7, y: 577, width: 234.7, height: 52))
        let control = FeelChrome(kind: .floating, key: "Control", frame: CGRect(x: 768, y: 575, width: 75, height: 56))
        let clock = FeelChrome(kind: .status, key: "clock", frame: CGRect(x: 867, y: 0, width: 84, height: 200))
        let chrome = [clock, restart, ask, control]
        let row = FeelElement(key: "Used its screen", type: "text", frame: CGRect(x: 523.7, y: 580, width: 319.3, height: 40), scroll: right)
        let under = FeelClear.underPageBars([row], chrome: chrome, window: window)
        let up: CGFloat = 509 - 620
        #expect(under.map(\.move) == [up, up])
        for part in under {
            #expect(!FeelClear.comesClear(part.area, movedBy: -85, in: right, chrome: chrome, window: window))
            #expect(FeelClear.comesClear(part.area, movedBy: part.move - 40, in: right, chrome: chrome, window: window))
        }
        // 24 pt apart, a one-line row fits between them, and the 90 pt a pull goes at least leaves it under the upper one.
        let upper = FeelChrome(kind: .floating, key: "Restart", frame: CGRect(x: 523.7, y: 485, width: 319.3, height: 52))
        let lower = FeelChrome(kind: .floating, key: "Ask", frame: CGRect(x: 523.7, y: 561, width: 319.3, height: 52))
        let line = CGRect(x: 523.7, y: 577, width: 319.3, height: 20)
        func out(_ move: CGFloat) -> Bool { FeelClear.comesClear(line, movedBy: move, in: right, chrome: [clock, upper, lower], window: window) }
        #expect(!FeelClear.isClear(line, movedBy: -90, in: right, chrome: [clock, upper, lower], window: window))
        #expect(out(-90))
        #expect(!out(-10) && !out(0) && !out(20), "it never came out")
    }

    /// How far a page went is what most rows agree on, however many rows look alike.
    @Test func aPageIsFoundAgainByTheRowsThereIsOneOf() {
        let list = CGRect(x: 478, y: 0, width: 454, height: 678), grown = CGRect(x: 478, y: 0, width: 454, height: 900)
        let chips = CGRect(x: 478, y: 0, width: 454, height: 44)
        func row(_ key: String, _ y: CGFloat, _ scroll: CGRect) -> FeelElement { FeelElement(key: key, type: "text", frame: CGRect(x: 490, y: y, width: 200, height: 20), scroll: scroll) }
        let before = [row("header", 0, list), row("Offline", 60, list), row("Ada", 200, list), row("Online", 200, list), row("Birch", 244, list), row("Online", 244, list)]
        // 88 pt up: the first "Offline" left at the top and another came at the bottom.
        let after = [row("header", 0, list), row("Ada", 112, list), row("Online", 112, list), row("Birch", 156, list), row("Online", 156, list), row("Offline", 560, list)]
        #expect(FeelClear.moved(from: before, to: after, up: true) == -88)
        #expect(FeelClear.moved(from: before, to: before, up: true) == 0)
        #expect(FeelClear.moved(from: before, to: [row("Online", 9, list)], up: true) == nil)
        #expect(FeelClear.page(of: before, in: [row("All", 10, chips), row("Ada", 112, grown), row("Birch", 156, grown)]) == grown)
        // The Duo's other page: fifteen rows that each say what one row says here.
        let left = CGRect(x: 0, y: 0, width: 454, height: 678)
        let house = [row("Door", 60, left), row("Online", 200, left)], macs = (0..<15).map { row("Online", CGFloat($0) * 44, list) }
        #expect(FeelClear.page(of: house, in: macs + [row("Door", -28, left), row("Online", 112, left)]) == left)
        #expect(FeelClear.page(of: house, in: macs + [row("Door", -28, grown.offsetBy(dx: -478, dy: 0))]) == grown.offsetBy(dx: -478, dy: 0))
    }

    /// A page that doesn't scroll would take a drag that starts and ends on one button as a press.
    @Test func aPullNeverStartsAndEndsOnOneControl() {
        let page = CGRect(x: 478, y: 0, width: 454, height: 678), card = CGRect(x: 478, y: 230, width: 454, height: 200)
        let bar = CGRect(x: 478, y: 600, width: 454, height: 78)
        let start = FeelClear.dragStart(in: page, x: 490, by: -88, controls: [card], chrome: [bar])
        #expect(start.map { !card.contains(CGPoint(x: 490, y: $0)) && $0 < 600 } == true)
        #expect(FeelClear.dragStart(in: page, x: 490, by: -88, controls: [page], chrome: []) == nil)
        // Rows with no gap between them: it ends well past the one it starts on.
        let rows = (0..<15).map { CGRect(x: 478, y: CGFloat($0) * 44, width: 454, height: 44) }
        let onARow = FeelClear.dragStart(in: page, x: 490, by: -90, controls: rows, chrome: [])
        #expect(onARow.map { y in rows.allSatisfy { !$0.contains(CGPoint(x: 490, y: y)) || y - 90 <= $0.minY - FeelClear.pressReach } } == true)
    }

    /// The clock of an iPhone Duo open and held wide, which SpringBoard gives as if the screen were upright, and the row
    /// under Housesitter's button beside it (#486). The frames are the simulator's (run 52210824863).
    @Test func theOpenDuosClockIsTurnedToWhereItIsDrawn() {
        let open = CGRect(x: 0, y: 0, width: 951, height: 669), bar = CGRect(x: 0, y: 0, width: 669, height: 951)
        #expect(FeelClear.isOnItsSide(bar, in: open))
        #expect(!FeelClear.isOnItsSide(bar, in: bar), "held tall, nothing turns")
        #expect(!FeelClear.isOnItsSide(CGRect(x: 0, y: 0, width: 402, height: 874), in: CGRect(x: 0, y: 0, width: 874, height: 402)), "a phone hides its clock")
        let given = [CGRect(x: 30.3, y: 29.7, width: 19.3, height: 36.7), CGRect(x: 70.7, y: 38.7, width: 13.3, height: 18.3)]
        let other = given.map { CGRect(x: 669 - $0.maxX, y: 951 - $0.maxY, width: $0.width, height: $0.height) }
        for parts in [given, other] {
            let clock = FeelClear.rightWayUp(FeelClear.turned(parts, into: open), in: open)
            #expect(abs(clock[0].minX - 884.6) < 0.5 && abs(clock[0].minY - 30.3) < 0.5 && abs(clock[1].minY - 70.7) < 0.5, "\(clock)")
            let status = FeelChrome(kind: .status, key: "status area", frame: clock[0].union(clock[1]))
            let restart = FeelChrome(kind: .floating, key: "Restart Garage mini", frame: CGRect(x: 523.7, y: 509, width: 319.3, height: 56))
            func passes(_ scroll: CGRect?, _ chrome: [FeelChrome]) -> Bool {
                var studio = row("Studio", x: 523.7, y: 520, width: 300, scroll: scroll)
                studio.comesClear = true
                return FeelClear.check(content: [studio], chrome: chrome, window: open, pose: "open").passed
            }
            let right = CGRect(x: 499.7, y: 0, width: 451.3, height: 669)
            #expect(passes(right, [status, restart]))
            #expect(!passes(nil, [status, restart]), "what never moves stays covered")
            #expect(!passes(right, [restart]), "with no clock beside it, the button leaves room it could have filled")
        }
    }

    /// An iPad's status bar on its side each way and upside down, which SpringBoard gives as if the iPad were upright. The
    /// check found no status bar there, so a button under it passed (#750). The frames are the simulator's (run 52444380807).
    @Test(arguments: [
        (CGRect(x: 1000, y: 0, width: 32, height: 1376), CGRect(x: 1007.5, y: 25, width: 17, height: 52.5), CGSize(width: 1376, height: 1032)),
        (CGRect(x: 0, y: 0, width: 32, height: 1376), CGRect(x: 7.5, y: 1298.5, width: 17, height: 52.5), CGSize(width: 1376, height: 1032)),
        (CGRect(x: 0, y: 1344, width: 1032, height: 32), CGRect(x: 954.5, y: 1351.5, width: 52.5, height: 17), CGSize(width: 1032, height: 1376)),
    ])
    func anIPadsStatusBarIsAlongTheTopHoweverItIsHeld(given: CGRect, clock: CGRect, size: CGSize) throws {
        let window = CGRect(origin: .zero, size: size)
        let top = try #require(FeelClear.alongTheTop(given, parts: [clock], in: window))
        #expect(top.bar == CGRect(x: 0, y: 0, width: size.width, height: 32))
        #expect(top.parts == [CGRect(x: 25, y: 7.5, width: 52.5, height: 17)])
        let status = FeelChrome(kind: .status, key: "status area", frame: top.bar)
        func passes(_ y: CGFloat) -> Bool {
            FeelClear.check(content: [row("Close", x: 16, y: y, width: 100, scroll: nil)], chrome: [status], window: window, pose: "held").passed
        }
        #expect(!passes(0) && passes(40))
    }

    /// An iPad app in a floating window, whose own snapshot places it as if it filled the screen (#891). The frames are the
    /// simulator's (run 52871155000): `given` is SpringBoard's bar, `shown` the window on the screen.
    @Test(arguments: [
        (CGRect(x: 1000, y: 0, width: 32, height: 1376), CGRect(x: 77, y: 1, width: 1222, height: 916), true),
        (CGRect(x: 1000, y: 0, width: 32, height: 1376), CGRect(x: 154, y: 79, width: 1222, height: 916), false),
        (CGRect(x: 0, y: 0, width: 32, height: 1376), CGRect(x: 77, y: 1, width: 1222, height: 916), true),
        (CGRect(x: 0, y: 0, width: 32, height: 1376), CGRect(x: 154, y: 79, width: 1222, height: 916), false),
        (CGRect(x: 0, y: 0, width: 1032, height: 32), CGRect(x: 0, y: 301, width: 1032, height: 774), false),
    ])
    func aFloatingWindowIsUnderTheStatusBarOnlyWhereItReachesIt(given: CGRect, shown: CGRect, isUnder: Bool) throws {
        let window = CGRect(x: 0, y: 0, width: 1376, height: 1032), screen = CGSize(width: 1032, height: 1376)
        let over = try #require(FeelClear.overFloatingWindow(given, parts: [given], screen: screen, shown: shown, window: window))
        #expect(over.parts == [over.bar])
        #expect(abs(over.bar.maxY - (32 - shown.minY) * window.height / shown.height) < 0.01)
        let close = row("Close", x: 0, y: 0, width: 100, scroll: nil)
        let status = FeelChrome(kind: .status, key: "status area", frame: over.bar)
        #expect(FeelClear.check(content: [close], chrome: [status], window: window, pose: "floating").passed == !isUnder)
    }

    @Test func theEmptyBarInAFloatingWindowIsNotTheScreens() {
        let window = CGRect(x: 0, y: 0, width: 1376, height: 1032), screen = CGSize(width: 1032, height: 1376)
        for (bar, shown) in [(CGRect(x: 921, y: 154, width: 32, height: 1222), CGRect(x: 154, y: 79, width: 1222, height: 916)),
                             (CGRect(x: 0, y: 301, width: 1032, height: 32), CGRect(x: 0, y: 301, width: 1032, height: 774))] {
            #expect(FeelClear.overFloatingWindow(bar, parts: [], screen: screen, shown: shown, window: window) == nil)
        }
    }

    @Test func aBarAlreadyAlongTheTopOrAPhonesIsLeftAlone() {
        let upright = CGRect(x: 0, y: 0, width: 1032, height: 1376), wide = CGRect(x: 0, y: 0, width: 1376, height: 1032)
        #expect(FeelClear.alongTheTop(CGRect(x: 0, y: 0, width: 1032, height: 32), parts: [], in: upright) == nil)
        #expect(FeelClear.alongTheTop(CGRect(x: 0, y: 0, width: 1376, height: 32), parts: [], in: wide) == nil)
        #expect(FeelClear.alongTheTop(CGRect(x: 0, y: 0, width: 62, height: 874), parts: [], in: CGRect(x: 0, y: 0, width: 874, height: 402)) == nil)
        #expect(FeelClear.alongTheTop(CGRect(x: 0, y: 0, width: 669, height: 951), parts: [], in: CGRect(x: 0, y: 0, width: 951, height: 669)) == nil)
    }

    /// Housesitter's chat leaves an empty toolbar over its page while the keyboard is up, and its screen of a Mac is a
    /// button as big as the page (#486). Neither is chrome that floats over a row.
    @Test func whatFillsAPageIsNoBarAndNoButtonOverIt() {
        let open = CGRect(x: 0, y: 0, width: 951, height: 669), right = CGRect(x: 499.7, y: 0, width: 451.3, height: 669)
        #expect(!FeelClear.isThin(CGRect(x: 8, y: 8, width: 435.7, height: 389), in: open))
        #expect(FeelClear.isThin(CGRect(x: 0, y: 586, width: 951, height: 83), in: open), "a tab bar")
        #expect(FeelClear.isThin(CGRect(x: 867, y: 0, width: 84, height: 669), in: open), "a rail")
        #expect(FeelClear.isLayer(right, over: right, in: open))
        #expect(!FeelClear.isLayer(CGRect(x: 523.7, y: 509, width: 319.3, height: 56), over: right, in: open))
        #expect(!FeelClear.isLayer(open, over: open, in: open), "a button left over the whole window hides everything")
        #expect(!FeelClear.isLayer(open, over: right, in: open), "and each page of it")
        let strip = CGRect(x: 499.7, y: 500, width: 451.3, height: 60)
        #expect(!FeelClear.isLayer(strip, over: strip, in: open), "a button hides the strip beneath it for good")
    }

    /// Spoonjoy's Search tab on an iPhone 17e with the keyboard up (2026-12-23): results scroll behind the field and its Close.
    @Test func aSearchFieldAndItsCloseAreOneBar() {
        let window = CGRect(x: 0, y: 0, width: 390, height: 844)
        let field = FeelChrome(kind: .floating, key: "Search", frame: CGRect(x: 8, y: 460, width: 318, height: 48))
        let close = FeelChrome(kind: .floating, key: "Close", frame: CGRect(x: 334, y: 460, width: 48, height: 48))
        let result = [row("search.result", y: 462, width: 350, scroll: window)]
        #expect(FeelClear.check(content: result, chrome: [field, close], window: window, pose: "p").passed)
        #expect(!FeelClear.check(content: [row("fixed", y: 462, width: 350, scroll: nil)], chrome: [field, close], window: window, pose: "p").passed)
        // Alone, or with another button at the far edge, it still covers the row for good.
        #expect(!FeelClear.check(content: result, chrome: [close], window: window, pose: "p").passed)
        let back = FeelChrome(kind: .floating, key: "Back", frame: CGRect(x: 8, y: 460, width: 48, height: 48))
        #expect(!FeelClear.check(content: result, chrome: [back, close], window: window, pose: "p").passed)
    }

    @Test func aFloatingButtonUnderTheClockFails() {
        let close = FeelChrome(kind: .floating, key: "close", frame: CGRect(x: 400, y: 90, width: 44, height: 44))
        let result = FeelClear.check(content: [row("a", y: 300, width: 300)], chrome: [clock, close], window: cover, pose: "closed")
        #expect(result.detections.count == 1)
    }

    private let brown: [UInt8] = [113, 66, 29], cream: [UInt8] = [252, 245, 235], green: [UInt8] = [78, 172, 99]

    private func behindTheRail(_ colours: [[UInt8]]) -> FeelResult {
        FeelClear.check(content: [row("a", y: 300, width: 300)], chrome: [clock, rail],
                        strips: [FeelStrip(chrome: rail, top: 443, colours: colours)], window: cover, pose: "closed")
    }

    /// Poopalz's own words on a shut iPhone Duo: keys and the gaps between them, drawn over the tabs.
    @Test func theKeyboardsKeysAreNotRowsEndingBehindTheRail() {
        let gap: [UInt8] = [214, 216, 222], key: [UInt8] = [255, 255, 255]
        let keys = (0..<4).flatMap { _ in Array(repeating: gap, count: 12) + Array(repeating: key, count: 41) }
        let up = FeelStrip(chrome: rail, top: 443, colours: keys)
        func check(_ strip: FeelStrip) -> FeelResult {
            FeelClear.check(content: [row("a", y: 300, width: 300)], chrome: [clock, rail], strips: [strip], window: cover, pose: "closed")
        }
        #expect(!check(up).passed)
        #expect(check(up.above(keyboardTop: 420)).passed)
        #expect(!check(up.above(keyboardTop: nil)).passed)
        // A row that ends above the keyboard still counts.
        let above = FeelStrip(chrome: rail, top: 443, colours: Array(repeating: cream, count: 60) + Array(repeating: green, count: 60) + keys)
        let seen = check(above.above(keyboardTop: 443 + 120 + 70))
        #expect(seen.detections.first?.what.contains("at 502 pt down") == true || seen.detections.first?.what.contains("at 503 pt down") == true, "\(seen.text)")
    }

    @Test func aRowsColourEndingBehindTheRailFails() {
        let result = behindTheRail(Array(repeating: cream, count: 150) + Array(repeating: green, count: 62))
        #expect(result.detections.count == 1)
        #expect(result.detections.first?.what.contains("ends behind the bar \"Tab Bar\", at 592 pt down") == true, "\(result.text)")
        // A blended row of pixels at the edge is still one edge.
        let blended = behindTheRail(Array(repeating: cream, count: 100) + [[160, 200, 170]] + Array(repeating: green, count: 100))
        #expect(blended.detections.count == 1, "\(blended.text)")
    }

    @Test func onePlainColourAGradientOrAPhotoBehindTheRailPasses() {
        #expect(behindTheRail(Array(repeating: brown, count: 212)).passed)
        #expect(behindTheRail((0..<212).map { [UInt8($0), UInt8($0), 40] }).passed)
        #expect(behindTheRail((0..<212).map { [UInt8(($0 * 37) % 200), UInt8(($0 * 91) % 200), 40] }).passed)
    }

    @Test func aRowOutsideItsScrollViewIsNotCovered() {
        let half = CGRect(x: 0, y: 0, width: 466, height: 400)
        #expect(FeelClear.check(content: [row("a", y: 300, width: 300), row("cut off", y: 500, width: 426, scroll: half)],
                                chrome: [clock, rail], window: cover, pose: "closed").passed)
    }

    @Test func whatCouldNotBeReadNeverPasses() {
        let blind = FeelClear.check(content: [row("a", y: 300, width: 300)], chrome: [], window: cover, statusRead: false, pose: "closed")
        #expect(!blind.passed)
        #expect(blind.detections.isEmpty)
        #expect(!FeelClear.check(content: [], chrome: [clock], window: cover, pose: "closed").passed)
    }

    @Test func posesCombine() {
        let good = FeelClear.check(content: [row("a", y: 300, width: 300)], chrome: [clock], window: cover, pose: "closed")
        let bad = FeelClear.check(content: [row("a", y: 90, width: 426)], chrome: [clock], window: cover, pose: "open")
        #expect(FeelClear.combine([good, good]).passed)
        #expect(!FeelClear.combine([good, bad]).passed)
    }
}

/// Ouro MD's window, 2026-10-09: no toolbar, so the page scrolled under the close, minimize and zoom buttons, and the
/// sidebar's button sat on them.
@Suite struct WindowControlTests {
    private let mac = CGRect(x: 0, y: 0, width: 1000, height: 700)
    private let lights = FeelChrome(kind: .status, key: FeelChrome.windowControls, frame: CGRect(x: 20, y: 18, width: 54, height: 14))
    private let toolbar = FeelChrome(kind: .bar, key: "Toolbar", frame: CGRect(x: 0, y: 0, width: 1000, height: 52))

    @Test func wordsThatScrollUnderTheButtonsFail() {
        let result = FeelClear.check(content: [row("A heading", y: 0, width: 300, scroll: mac)], chrome: [lights], window: mac, pose: "current")
        #expect(result.detections.map(\.what) == ["text \"A heading\" is under the window controls by 54×14 pt in current"])
    }

    @Test func aToolbarsOwnButtonUnderThemFails() {
        let sidebar = FeelChrome(kind: .floating, key: "Sidebar", frame: CGRect(x: 60, y: 10, width: 30, height: 30))
        let result = FeelClear.check(content: [row("Body", y: 300, width: 300)], chrome: [lights, toolbar, sidebar], window: mac, pose: "current")
        #expect(result.detections.map(\.what) == ["the floating control \"Sidebar\" is under the window controls by 14×14 pt in current"])
    }

    @Test func wordsBesideThemOrBehindAToolbarPass() {
        #expect(FeelClear.check(content: [row("A heading", x: 90, y: 0, width: 300)], chrome: [lights], window: mac, pose: "current").passed)
        let scrolled = [row("A heading", y: 0, width: 300, scroll: mac)]
        #expect(FeelClear.check(content: scrolled, chrome: [lights, toolbar], window: mac, pose: "current").passed)
        #expect(!FeelClear.check(content: [row("Fixed", y: 0, width: 300, scroll: nil)], chrome: [lights, toolbar], window: mac, pose: "current").passed)
    }
}

/// A recipe's ingredients in 44 pt rows with no padding, 24 pt apart; the one that wraps fills its row.
@Suite struct RowTests {
    private func rows(_ gaps: [CGFloat]) -> [FeelElement] {
        var y: CGFloat = 100
        return ([0] + gaps).enumerated().map { i, gap in
            y += gap
            defer { y += 20 }
            return FeelElement(key: "row \(i)", type: "row", frame: CGRect(x: 20, y: y, width: 200, height: 20))
        }
    }

    @Test func aRowCloserThanTheRestFails() {
        let result = FeelRows.check(rows: rows([24, 24, 12, 24]))
        #expect(result.detections.map(\.what) == ["\"row 3\" is 12 pt from the row above it, where this list's rows are 24 pt apart"])
    }

    @Test func anEvenListAndSectionsPass() {
        #expect(FeelRows.check(rows: rows([24, 25, 23, 24])).passed)
        let heading = CGRect(x: 20, y: 250, width: 100, height: 20)
        #expect(FeelRows.check(rows: rows([24, 24, 80, 24, 24]), others: [heading]).passed)
        #expect(!FeelRows.check(rows: rows([24, 24, 80, 24, 24])).passed)
    }

    @Test func tooFewRowsNeverPass() {
        let result = FeelRows.check(rows: rows([24, 24]))
        #expect(!result.passed && result.detections.isEmpty)
    }
}

@Suite struct DrawnTests {
    private let room = CGRect(x: 80, y: 200, width: 280, height: 240)
    private func check(_ frame: CGRect?, _ ink: [Bool]) -> FeelResult {
        FeelDrawn.check([FeelDrawnWords(words: "A long message", frame: frame, ink: ink)], within: 1)
    }
    /// Lines of words 22 pt apart, each with 12 pt of ink.
    private func lines(_ count: Int) -> [Bool] { (0..<(count * 22)).map { $0 % 22 < 12 } }

    @Test func roomWithNothingDrawnFails() {
        #expect(check(room, [Bool](repeating: false, count: 240)).detections.first?.what.contains("nothing is drawn there") == true)
        #expect(check(nil, []).detections.first?.what == "\"A long message\" is not on screen 1 s later")
    }

    @Test func aMessageHalfDrawnFails() {
        #expect(check(room, lines(5) + [Bool](repeating: false, count: 130)).detections.count == 1)
    }

    @Test func aDrawnMessagePassesWithItsBlankLines() {
        #expect(check(room, lines(4) + [Bool](repeating: false, count: 30) + lines(4)).passed)
    }

    @Test func anUnreadPictureIsNoPass() {
        let result = check(room, [])
        #expect(!result.passed && result.detections.isEmpty)
        #expect(!FeelDrawn.check([], within: 1).passed)
    }
}

@Suite struct WholeTests {
    private let name = FeelElement(key: "pal.name", type: "text", frame: CGRect(x: 20, y: 100, width: 120, height: 22))
    private func read(_ text: String, y: CGFloat = 100) -> [FeelReadLine] {
        [FeelReadLine(text: text, frame: CGRect(x: 22, y: y, width: 110, height: 20))]
    }

    @Test func aNameCutShortFails() {
        for text in ["Bartholomew…", "Bartholomew...", "Bartholomew… "] {
            let result = FeelWhole.check([name], labels: ["Bartholomew Longfellow"], lines: read(text), window: phone, pose: "portrait")
            #expect(result.detections.count == 1, "\(text)")
        }
    }

    @Test func wholeWordsAndWordsWithTheirOwnDotsPass() {
        #expect(FeelWhole.check([name], labels: ["Ethan"], lines: read("Ethan"), window: phone, pose: "p").passed)
        #expect(FeelWhole.check([name], labels: ["Loading…"], lines: read("Loading..."), window: phone, pose: "p").passed)
        #expect(FeelWhole.check([name], labels: ["Ethan"], lines: read("Warming up…", y: 300), window: phone, pose: "p").passed)
    }

    /// Housesitter run 51753967283: the last line of a message, scrolled half under the edge of its list, was taken for dots.
    @Test func aLineCutByTheEdgeOfItsListIsNotCutShort() {
        let list = CGRect(x: 0, y: 140, width: 390, height: 572)
        func check(_ frame: CGRect, lineAt y: CGFloat, in scroll: CGRect?) -> FeelResult {
            FeelWhole.check([FeelElement(key: "message", type: "text", frame: frame, scroll: scroll)], labels: ["turn it on, or read how."],
                            lines: [FeelReadLine(text: "....", frame: CGRect(x: 58, y: y, width: 30, height: 8))], window: phone, pose: "p")
        }
        let pastTheEnd = CGRect(x: 58, y: 616, width: 272, height: 108), pastTheTop = CGRect(x: 58, y: 100, width: 272, height: 108)
        #expect(check(pastTheEnd, lineAt: 704, in: list).passed)
        #expect(check(pastTheTop, lineAt: 140, in: list).passed)
        #expect(!check(pastTheEnd, lineAt: 680, in: list).passed, "a line clear of the edge is still judged")
        #expect(!check(CGRect(x: 58, y: 616, width: 272, height: 96), lineAt: 704, in: list).passed, "the whole text is in view")
        #expect(!check(pastTheEnd, lineAt: 704, in: nil).passed, "nothing scrolls")
    }

    /// Drift Remote run 51897127752: a black screen passed, because the carrier's name and the clock could be read off it (#530).
    @Test func aScreenThatWasNeverDrawnNeverPasses() {
        let words = (0..<5).map { FeelElement(key: "word \($0)", type: "text", frame: CGRect(x: 20, y: 100 + 40 * CGFloat($0), width: 120, height: 22)) }
        func check(_ lines: [FeelReadLine], count: Int = 5) -> FeelResult {
            FeelWhole.check(Array(words.prefix(count)), labels: Array(repeating: "Ethan", count: count), lines: lines, window: phone, pose: "p")
        }
        let black = check(read("Carrier", y: 4) + read("9:41", y: 4))
        #expect(!black.passed)
        #expect(black.detections.isEmpty, "it is not the app cutting its words")
        #expect(check(read("9:41", y: 4) + read("Ethan")).passed, "one of its words was read, so it was drawn")
        #expect(check(read("9:41", y: 4), count: 2).passed, "a word or two can go unread")
    }

    @Test func anUnreadPictureNeverPasses() {
        let result = FeelWhole.check([name], labels: ["Ethan"], lines: [], window: phone, pose: "p")
        #expect(!result.passed)
        #expect(result.detections.isEmpty)
    }
}
