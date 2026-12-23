import CoreGraphics
import OuroFeelCore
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

    @Test func aListMayPassUnderBarsThatRunAcross() {
        let bars = [FeelChrome(kind: .status, key: "", frame: CGRect(x: 0, y: 0, width: 402, height: 54)),
                    FeelChrome(kind: .bar, key: "Tab Bar", frame: CGRect(x: 21, y: 790, width: 360, height: 62))]
        let rows = [row("first", y: 20, width: 360, scroll: phone), row("last", y: 800, width: 360, scroll: phone)]
        #expect(FeelClear.check(content: rows, chrome: bars, window: phone, pose: "portrait").passed)
        let fixed = [row("title", y: 20, width: 360, scroll: nil)]
        #expect(!FeelClear.check(content: fixed, chrome: bars, window: phone, pose: "portrait").passed)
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

    @Test func anUnreadPictureNeverPasses() {
        let result = FeelWhole.check([name], labels: ["Ethan"], lines: [], window: phone, pose: "p")
        #expect(!result.passed)
        #expect(result.detections.isEmpty)
    }
}
