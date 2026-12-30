import CoreGraphics
import Foundation
import OuroHXTesting
import Testing

@Suite struct PhoneTapTests {
    private let here = CGRect(x: 0, y: 100, width: 80, height: 44)

    @Test func aSlidingButtonIsWaitedFor() {
        var now = Date(timeIntervalSince1970: 0), looks = 0, asked: [Int] = []
        let still = OuroPhoneTaps.holdsStill(within: 60, place: {
            looks += 1
            // Not up yet, then sliding in, then there.
            return looks < 3 ? nil : here.offsetBy(dx: 0, dy: CGFloat(max(0, 6 - looks) * 50))
        }, canTap: { asked.append(looks); return looks > 7 }, clock: { now }, pause: { now += $0 })
        #expect(still)
        #expect(asked == [7, 8], "it is there from the sixth look, and only once the seventh finds it unmoved is it asked for a tap")
    }

    @Test func whatNeverHoldsStillOrNeverComesIsGivenUpOn() {
        var now = Date(timeIntervalSince1970: 0), x: CGFloat = 0
        let moving = OuroPhoneTaps.holdsStill(within: 5, place: { x += 1; return here.offsetBy(dx: x, dy: 0) }, clock: { now }, pause: { now += $0 })
        #expect(!moving)
        #expect(now.timeIntervalSince1970 == 5)
        let missing = OuroPhoneTaps.holdsStill(within: 5, place: { nil }, clock: { now }, pause: { now += $0 })
        #expect(!missing)
    }

    @Test func aDroppedTapIsMadeAgain() {
        var taps = 0
        let outcome = OuroPhoneTaps.tap(within: 60, still: { _ in true }, tap: { taps += 1 }, worked: { taps == 2 })
        #expect(outcome == .worked)
        #expect(taps == 2)
    }

    @Test func aTapThatWorkedLateIsNotAFailure() {
        var taps = 0, asked = 0
        let outcome = OuroPhoneTaps.tap(within: 60, still: { _ in taps == 0 }, tap: { taps += 1 }, worked: { asked += 1; return asked == 2 })
        #expect(outcome == .worked, "the sheet closed after the first check, and took its button with it")
        #expect(taps == 1)
    }

    @Test func aTapThatNeverWorksSaysWhichWay() {
        var now = Date(timeIntervalSince1970: 0)
        let untapped = OuroPhoneTaps.tap(within: 5, still: { _ in false }, tap: {}, worked: { true })
        #expect(untapped == .neverStill, "nothing was tapped, so nothing worked")
        let ignored = OuroPhoneTaps.tap(within: 5, still: { _ in true }, tap: { now += 2 }, worked: { false }, clock: { now })
        #expect(ignored == .neverWorked)
    }
}
