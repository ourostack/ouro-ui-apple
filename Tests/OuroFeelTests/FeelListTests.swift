import CoreGraphics
@testable import OuroFeelCore
import Testing

@Suite struct FeelListTests {
    private let shown = CGRect(x: 0, y: 100, width: 390, height: 400)
    private func look(_ t: Double, _ rows: [(CGFloat, CGFloat)]) -> FeelListLook {
        FeelListLook(t: t, shown: shown, rows: rows.map { CGRect(x: 16, y: $0.0, width: 200, height: $0.1) })
    }

    @Test func aBlankListIsCaught() {
        let result = FeelList.check([look(0, []), look(1, []), look(2, [(150, 340)])], list: "Chat")
        #expect(result.detections.first?.what.contains("it was blank") == true, "\(result.text)")
    }

    @Test func rowsLoadedOutOfViewAreABlankToo() {
        #expect(!FeelList.check([look(0, [(-300, 200)])], list: "Chat").passed)
    }

    @Test func restingPastTheEndIsCaught() {
        let result = FeelList.check([look(0, [(-100, 150), (60, 120)])], list: "Chat")
        #expect(result.detections.first?.what.contains("past its end") == true, "\(result.text)")
    }

    @Test func aShortListATallLastRowAndABlankMomentPass() {
        #expect(FeelList.check([look(0, [(110, 40)])], list: "Chat").passed)
        #expect(FeelList.check([look(0, [(-900, 1380)])], list: "Chat").passed)
        #expect(FeelList.check([look(0, []), look(0.3, [(110, 380)])], list: "Chat").passed)
    }

    @Test func aRowInsideTheMessageBoxIsNotBlankSpace() {
        let field = CGRect(x: 40, y: 330, width: 200, height: 24), studio = CGRect(x: 40, y: 266, width: 60, height: 44)
        let close = CGRect(x: 390, y: 290, width: 44, height: 44), reply = CGRect(x: 40, y: 100, width: 200, height: 60)
        #expect(FeelList.top(ofBox: field, beside: [reply, close, studio]) == 266)
        #expect(FeelList.top(ofBox: field, beside: [reply, close]) == 330)
    }

    @Test func aListThatIsNotThereCouldNotBeChecked() {
        let result = FeelList.check([], list: "Chat")
        #expect(!result.passed && result.detections.isEmpty)
    }

    @Test func aListTheKeyboardHidesWholeCouldNotBeChecked() {
        let result = FeelList.check([FeelListLook(t: 0, shown: CGRect(x: 0, y: 100, width: 300, height: 0), rows: [])], list: "Chat")
        #expect(!result.passed && result.detections.isEmpty)
    }

    @Test func aListThatStopsShortIsCaughtUnlessSomethingStandsBesideIt() {
        let window = CGRect(x: 0, y: 0, width: 400, height: 800), narrow = CGRect(x: 16, y: 0, width: 368, height: 700)
        #expect(FeelList.reaches(narrow, beside: [], window: window, name: "Chat").detections.count == 2)
        #expect(FeelList.reaches(window, beside: [], window: window, name: "Chat").passed)
        let page = CGRect(x: 0, y: 0, width: 200, height: 800)
        #expect(FeelList.reaches(page, beside: [CGRect(x: 220, y: 50, width: 90, height: 20)], window: window, name: "Chat").passed)
        #expect(FeelList.reaches(.zero, beside: [], window: window, name: "Chat").detections.isEmpty)
    }

    @Test func theKeyboardNeedsOneWayDown() {
        #expect(FeelList.keyboard([("a button", false), ("a drag", true)]).passed)
        #expect(FeelList.keyboard([("a drag", false)]).detections.count == 1)
        let none = FeelList.keyboard([])
        #expect(!none.passed && none.detections.isEmpty)
    }
}

@Suite struct FeelStatusTests {
    /// Poopalz's brown behind black ink and behind white, read off the recording's frames.
    private func look(_ t: Double, ink: UInt8, moving: Bool = false) -> FeelStatusLook {
        let brown: [UInt8] = [92, 56, 33, 255]
        return FeelStatusLook(t: t, part: "clock", rgba: Array(repeating: brown, count: 80).flatMap { $0 } + Array(repeating: [ink, ink, ink, 255], count: 20).flatMap { $0 }, moving: moving)!
    }

    @Test func blackOnBrownIsCaughtAndWhitePasses() {
        let bad = FeelStatus.check([look(0, ink: 255), look(1, ink: 0, moving: true), look(2, ink: 0)])
        #expect(bad.detections.first?.what.contains("while scrolling and at rest") == true, "\(bad.text)")
        #expect(FeelStatus.check([look(0, ink: 255), look(1, ink: 255)]).passed)
    }

    @Test func aFadeSeenOncePassesAndAClockLeftUnreadableDoesNot() {
        #expect(FeelStatus.check([look(0, ink: 255), look(1, ink: 60, moving: true), look(2, ink: 255)]).passed)
        #expect(!FeelStatus.check([look(0, ink: 255), look(1, ink: 60)]).passed)
        #expect(!FeelStatus.check([look(0, ink: 255), look(1, ink: 60), look(2, ink: 255)]).passed, "at rest, once is enough")
    }

    /// The shut iPhone Duo's battery is a ring around the Wi-Fi symbol: a black ring is caught though the symbol inside it
    /// and the dots below it are white.
    @Test func aBlackBatteryRingAroundAWhiteSymbolIsCaught() {
        func battery(_ ring: UInt8) -> FeelStatusLook {
            let side = 144, scale = Double(side) / 2 / FeelStatusLook.ringReach
            let picture = (0..<side * side).flatMap { i -> [UInt8] in
                let x = (Double(i % side) + 0.5) / scale - 24, y = (Double(i / side) + 0.5) / scale - 24, away = (x * x + y * y).squareRoot()
                if abs(x) < 9.2, abs(y) < 6.7 { return [255, 255, 255, 255] }
                guard (17...20.5).contains(away) else { return [92, 56, 33, 255] }
                return y > 12 ? [255, 255, 255, 255] : [ring, ring, ring, 255]
            }
            return FeelStatusLook(t: 0, part: "battery", rgba: FeelStatusLook.ring(in: picture, width: side), moving: false)!
        }
        #expect(!FeelStatus.check([battery(0)]).passed)
        #expect(FeelStatus.check([battery(255)]).passed)
    }

    @Test func aScrollNobodySawCouldNotBeChecked() {
        let result = FeelStatus.check([look(0, ink: 255), look(1, ink: 255)], scrolled: true)
        #expect(!result.passed && result.detections.isEmpty)
    }

    @Test func noClockCouldNotBeChecked() {
        let result = FeelStatus.check([])
        #expect(!result.passed && result.detections.isEmpty)
    }
}
