@testable import OuroHX
import SwiftUI
import Testing

/// How ``OuroRing`` turns, without a finger or a screen. Core's own cases for the rule are in ``TurnTests``.
@Suite struct RingTurnTests {
    /// Every frame's top thing, at 120 a second, from `start` until the ring rests.
    private func tops(_ turn: OuroRingTurn, from start: Double) -> [Int] {
        var seen: [Int] = []
        for frame in 0...600 {
            let top = turn.top(at: start + Double(frame) / 120)
            if seen.last != top { seen.append(top) }
        }
        return seen
    }

    private func flicked(count: Int, reduced: Bool = false) -> (OuroRingTurn, Int?) {
        var turn = OuroRingTurn(at: 0, count: count)
        turn.grab(angle: 0, at: 0)
        for step in 1...6 { turn.follow(angle: Double(step) * 8, at: Double(step) / 60, moved: Double(step) * 12) }
        let index = turn.lift(at: 0.1, reduced: reduced)
        return (turn, index)
    }

    @Test func itOpensOnTheChosenThing() {
        for index in 0..<5 { #expect(OuroRingTurn(at: index, count: 5).top(at: 0) == index) }
        #expect(OuroRingTurn(at: 0, count: 0).top(at: 0) == 0)
    }

    @Test func aTapChoosesTheThingUnderIt() {
        var turn = OuroRingTurn(at: 0, count: 4)
        turn.grab(angle: 90, at: 0)
        turn.follow(angle: 92, at: 0.05, moved: 3)
        #expect(turn.lift(at: 0.1, reduced: false) == 1)
        #expect(turn.destination == 1)
        #expect(!turn.leads)
    }

    /// Turn's spring overshoots by an eighth. Half a turn away on a ring of 13 that is most of a place, and it must neither
    /// tick nor light up a thing nobody chose.
    @Test func theSpringNeverPutsAThingPastTheStopAtTheTop() {
        var turn = OuroRingTurn(at: 0, count: 13)
        turn.go(to: 6, at: 0, reduced: false)
        #expect((0...100).contains { abs(turn.rotation(at: Double($0) / 100)) > abs(turn.move!.to) + 360 / 26 }, "the spring no longer overshoots, so this proves nothing")
        #expect(tops(turn, from: 0) == [0, 1, 2, 3, 4, 5, 6])
    }

    @Test func aFlickCoastsAndChoosesAsItPassesAndRestsOnAThing() throws {
        var (turn, index) = flicked(count: 8)
        #expect(index == nil && turn.leads)
        let move = try #require(turn.move)
        #expect(move.coastFor > 0)
        #expect(abs(turn.rotation(at: 0.1) - 48) < 0.001, "the coast starts where the finger left it")
        #expect(abs(turn.rotation(at: 0.1 + move.coastFor) - move.stopsAt) < 0.001, "the spring starts where the coast ends")
        #expect(tops(turn, from: 0.1).last == turn.destination)
        let destination = turn.destination
        turn.rest()
        #expect(turn.isAtRest && turn.top(at: 9) == destination)
        #expect(OuroTurn.nearestStop(rotation: turn.rotation, count: 8) == turn.rotation)
    }

    @Test func reduceMotionNeverCoastsAndEasesWithNoOvershoot() throws {
        let (turn, index) = flicked(count: 8, reduced: true)
        #expect(index == 7)
        let move = try #require(turn.move)
        #expect(move.coastFor == 0)
        #expect(abs(move.ends - move.began - OuroTurn.reducedFor) < 0.000_001)
        for step in 0...30 {
            let rotation = turn.rotation(at: 0.1 + Double(step) / 100)
            #expect(rotation >= min(move.from, move.to) - 0.001 && rotation <= max(move.from, move.to) + 0.001)
        }
    }

    @Test func aTouchOnATurningRingStopsItAndChoosesNothingElse() {
        var (turn, _) = flicked(count: 8)
        let there = turn.rotation(at: 0.3)
        let top = turn.top(at: 0.3)
        turn.grab(angle: 180, at: 0.3)
        #expect(turn.rotation(at: 5) == there)
        #expect(turn.lift(at: 0.4, reduced: false) == top)
    }

    /// The spring runs on for a while after the ring looks still. A tap then is a tap.
    @Test(arguments: [0.6, 0.7, 0.8]) func aTapOnARingThatLooksStillChooses(_ after: Double) {
        var turn = OuroRingTurn(at: 0, count: 4)
        turn.go(to: 2, at: 0, reduced: false)
        turn.grab(angle: -90, at: after)
        #expect(turn.lift(at: after + 0.05, reduced: false) == 1)
        turn = OuroRingTurn(at: 0, count: 4)
        turn.go(to: 2, at: 0, reduced: false)
        turn.grab(angle: 135, at: 0.1)
        #expect(turn.lift(at: 0.15, reduced: false) == turn.top(at: 0.1))
    }

    /// Caught on its way to another thing, the ring leads from the moment the finger drags, with no boundary crossed.
    @Test func aDragLeadsFromTheMomentItIsOne() {
        var turn = OuroRingTurn(at: 0, count: 4)
        turn.go(to: 2, at: 0, reduced: false)
        turn.grab(angle: 0, at: 0.1)
        turn.follow(angle: 1, at: 0.15, moved: 5)
        #expect(!turn.leads)
        turn.follow(angle: 2, at: 0.2, moved: 10)
        #expect(turn.leads)
    }

    @Test func aRingThatGoesAwayUnderAFingerRestsOnAThing() {
        var turn = OuroRingTurn(at: 0, count: 4)
        turn.grab(angle: 0, at: 0)
        turn.follow(angle: 100, at: 1, moved: 90)
        turn.rest()
        #expect(turn.isAtRest && turn.rotation == 90 && turn.top(at: 2) == 3)
    }

    /// A finger that goes out and comes back to where it landed has turned the ring, not tapped it.
    @Test func aDragThatComesBackIsNotATap() {
        var turn = OuroRingTurn(at: 0, count: 4)
        turn.grab(angle: 90, at: 0)
        turn.follow(angle: 130, at: 0.2, moved: 60)
        turn.follow(angle: 90, at: 0.4, moved: 0)
        #expect(turn.lift(at: 1, reduced: false) == 0)
    }

    @Test func aTouchTheSystemTakesAwaySettlesOnTheNearestThing() {
        var turn = OuroRingTurn(at: 0, count: 4)
        turn.grab(angle: 0, at: 0)
        turn.follow(angle: 60, at: 0.01, moved: 60)
        #expect(turn.lose(at: 0.01, reduced: false) == 3)
        #expect(turn.move?.coastFor == 0)
    }

    @Test func theSpringIsAtItsStopWhenTheMoveEnds() {
        #expect(OuroTurn.spring(0) == 0)
        #expect(180 * abs(OuroTurn.spring(OuroRingTurn.springFor) - 1) < 0.1)
        #expect(OuroTurn.ease(0) == 0 && OuroTurn.ease(OuroTurn.reducedFor) == 1)
    }
}

@Suite struct RingPaletteTests {
    @Test func everyThemeAndModeReadsAtContrast() {
        for name in OuroThemeName.allCases {
            for scheme in [ColorScheme.light, .dark] {
                for contrast in [ColorSchemeContrast.standard, .increased] {
                    let p = OuroRingPalette(style: OuroHXStyle(theme: OuroTokens.theme(name), scheme: scheme, contrast: contrast))
                    let text = contrast == .increased ? 7.0 : 5.0
                    let which = "\(name.rawValue) \(scheme) \(contrast)"
                    #expect(OuroColor.contrastRatio(p.label, p.surface) >= text, "\(which) label")
                    #expect(OuroColor.contrastRatio(p.chosen, p.surface) >= text, "\(which) chosen name")
                    #expect(OuroColor.contrastRatio(p.mark, p.markFill) >= text, "\(which) mark")
                    #expect(OuroColor.contrastRatio(p.topMark, p.topFill) >= text, "\(which) mark at the top")
                    #expect(OuroColor.contrastRatio(p.ring, p.surface) >= 2.99, "\(which) focus ring")
                }
            }
        }
    }

    /// Six wide marks: the inner corner of one is nearer, by angle, to the thing at the top, and still belongs to its own mark.
    @Test func aTapOnAnyPartOfAMarkIsOnThatMark() {
        let sizes = Array(repeating: CGSize(width: 112, height: 44), count: 6)
        func mark(_ x: Double, _ y: Double, rotation: Double = 0) -> Int? {
            OuroRingMetrics.mark(x: x, y: y, rotation: rotation, sizes: sizes, diameter: 280)
        }
        #expect(OuroTurn.under(angle: OuroTurn.angleOf(x: 20, y: -60), rotation: 0, count: 6) == 0)
        #expect(mark(20, -60) == 1)
        #expect(mark(0, -84) == 0)
        #expect(mark(0, -84, rotation: -60) == 1)
        #expect(mark(0, 0) == nil)
        #expect(OuroRingMetrics.mark(x: 0, y: 0, rotation: 0, sizes: [], diameter: 280) == nil)
    }

    @Test func aMarkIsNeverTooSmallToTouch() {
        #expect(OuroRingMetrics.target == 44)
        #expect(OuroRingMetrics.radius(diameter: 280, largest: 20) == 118)
        #expect(OuroRingMetrics.radius(diameter: 20, largest: 100) == 0)
    }
}
