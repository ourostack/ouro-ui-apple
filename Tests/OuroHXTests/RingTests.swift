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

    /// SwiftUI's touches carry times years from the clock's, and a busy app hears of them late. The ring moves on from when it hears
    /// of the lift, as fast as the finger went.
    @Test(arguments: [-820_000_000.0, -0.3, 0.3]) func aTouchOnAnotherClockTurnsTheRingTheSame(_ apart: Double) throws {
        let plain = try #require(flicked(count: 8).0.move)
        var turn = OuroRingTurn(at: 0, count: 8)
        turn.grab(angle: 0, at: 5, touched: apart)
        for step in 1...6 { turn.follow(angle: Double(step) * 8, at: apart + Double(step) / 60, moved: Double(step) * 12) }
        _ = turn.lift(at: 5.4, touched: apart + 0.1, reduced: false)
        let move = try #require(turn.move)
        #expect(move.began == 5.4)
        #expect(abs(move.speed - plain.speed) < 0.01 && abs(move.coastFor - plain.coastFor) < 0.001 && move.to == plain.to)
        #expect(turn.rotation(at: 5.42) > turn.rotation(at: 5.4), "it stood still after the lift")

        turn = OuroRingTurn(at: 0, count: 4)
        turn.grab(angle: 90, at: 5, touched: apart)
        #expect(turn.lift(at: 5.4, touched: apart + 0.1, reduced: false) == 1)
        #expect(turn.move?.began == 5.4)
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

/// What the app is asked for, whether it takes a choice at once, late or never.
struct RingChoiceTests {
    /// An app and its ring. `takes` says whether the app stores a choice when asked.
    private struct Desk {
        var ring = OuroRingChoices(["S", "M", "L", "XL"], app: "S")
        var app = "S"
        var takes = true
        var asked: [String] = []

        mutating func hear(_ value: String?) {
            guard let value else { return }
            asked.append(value)
            if takes { set(value, at: 0) }
        }
        mutating func set(_ value: String, at now: Double) {
            guard value != app else { return }
            app = value
            ring.appChose(value, at: now, reduced: false)
        }
        mutating func press(_ by: Int, at now: Double) { hear(ring.step(by, app: app, at: now, reduced: false)) }
        mutating func tap(_ index: Int, at now: Double) {
            ring.land(angle: 0, at: now, on: index)
            hear(ring.lift(app: app, at: now, reduced: false))
        }
        /// A quarter turn back in 0.1 s, which coasts on past more things.
        mutating func flick(at now: Double) {
            ring.land(angle: 0, at: now)
            for step in 1...5 { hear(ring.drag(angle: Double(step) * -18, at: now + Double(step) * 0.02, moved: 50, app: app)) }
            hear(ring.lift(app: app, at: now + 0.1, reduced: false))
        }
        /// Runs moves to their end, and draws each thing that passes the top unless the screen is off.
        mutating func finish(drawing: Bool = true) {
            for _ in 0..<5 {
                guard let move = ring.turn.move else { return }
                if drawing {
                    for time in stride(from: move.began, to: move.ends, by: 1.0 / 60) where ring.turn.move == move {
                        hear(ring.passed(ring.turn.top(at: time), app: app))
                    }
                }
                guard ring.turn.move == move else { continue }
                hear(ring.ended(app: app, at: move.ends, reduced: false))
            }
        }
        var shown: String { ring.values[ring.turn.destination] }
    }

    @Test func aFlickChoosesWhereItStopsOnce() {
        var desk = Desk()
        desk.flick(at: 0)
        #expect(desk.ring.turn.coasted)
        desk.finish()
        #expect(desk.ring.turn.isAtRest && desk.shown == desk.app)
        #expect(zip(desk.asked, desk.asked.dropFirst()).allSatisfy { $0 != $1 })
        #expect(desk.asked.last == desk.app)
    }

    @Test(arguments: [true, false]) func aRefusedFlickGoesBack(_ drawing: Bool) {
        var desk = Desk()
        desk.takes = false
        desk.flick(at: 0)
        desk.finish(drawing: drawing)
        #expect(!desk.asked.isEmpty && desk.ring.turn.isAtRest && desk.shown == "S")
    }

    @Test func aFlickNobodyDrewStillChooses() {
        var desk = Desk()
        desk.flick(at: 0)
        let stop = desk.shown
        desk.finish(drawing: false)
        #expect(desk.app == stop && desk.shown == stop)
    }

    @Test func aLateChoiceIsShownWhenItComes() {
        var desk = Desk()
        desk.takes = false
        desk.tap(2, at: 0)
        desk.finish()
        #expect(desk.shown == "S")
        desk.set("L", at: 1.5)
        #expect(desk.shown == "L")
    }

    @Test func aRefusedChoiceCanBeAskedForAgainOrSetByTheApp() {
        var desk = Desk()
        desk.takes = false
        desk.tap(2, at: 0)
        desk.finish()
        desk.tap(2, at: 3)
        #expect(desk.asked == ["L", "L"])
        desk.finish()
        desk.set("L", at: 6)
        #expect(desk.shown == "L")
    }

    @Test(arguments: [0.6, 1.95]) func changingYourMindReachesASlowApp(_ again: Double) {
        var desk = Desk()
        desk.takes = false
        desk.tap(2, at: 0)
        if again > 0.9 { desk.finish() }
        desk.tap(0, at: again)
        #expect(desk.asked == ["L", "S"])
        desk.set("L", at: 2)
        desk.set("S", at: 2.5)
        desk.finish()
        #expect(desk.shown == "S")
    }

    @Test(arguments: [true, false]) func eachStepCountsFromTheOneBefore(_ takes: Bool) {
        var desk = Desk()
        desk.takes = takes
        desk.press(1, at: 0)
        desk.press(1, at: 0.1)
        #expect(desk.asked == ["M", "L"])
        desk.press(-1, at: 0.2)
        #expect(desk.asked.last == "M")
    }

    @Test(arguments: ["none", "XL", "S"]) func whatTheAppSetsDuringAFlickStands(_ value: String) {
        var desk = Desk()
        desk.flick(at: 0)
        #expect(desk.app != value)
        desk.set(value, at: 0.12)
        let asked = desk.asked
        desk.finish()
        #expect(desk.app == value && desk.asked == asked && desk.ring.turn.isAtRest)
        if value != "none" { #expect(desk.shown == value) }
        desk.press(1, at: 9)
        #expect(desk.asked.count == asked.count + 1)
    }

    @Test func whatTheAppSetsUnderAFingerWaitsForIt() {
        var desk = Desk()
        desk.ring.land(angle: 0, at: 0)
        desk.hear(desk.ring.drag(angle: -90, at: 1, moved: 90, app: desk.app))
        #expect(desk.app == "M")
        desk.set("XL", at: 1.1)
        #expect(desk.ring.turn.finger != nil)
        desk.hear(desk.ring.drag(angle: -90, at: 2, moved: 90, app: desk.app))
        desk.hear(desk.ring.lift(app: desk.app, at: 2, reduced: false))
        desk.finish()
        #expect(desk.app == "XL" && desk.shown == "XL" && desk.asked == ["M"])
    }

    @Test func aDragCaughtOnTheWayChoosesWhatIsAtTheTop() {
        var desk = Desk()
        desk.tap(2, at: 0)
        desk.ring.land(angle: 0, at: 0.05)
        desk.hear(desk.ring.drag(angle: 1, at: 0.1, moved: 10, app: desk.app))
        #expect(desk.app != "L" && desk.app == desk.ring.values[desk.ring.turn.top(at: 0.1)])
    }

    @Test func aRingTurnedOffStopsChoosing() {
        var desk = Desk()
        desk.flick(at: 0)
        let app = desk.app, asked = desk.asked
        desk.ring.disable(app: app, at: 0.12, reduced: false)
        desk.finish()
        #expect(desk.asked == asked && desk.shown == app)
        desk.ring.land(angle: 0, at: 5)
        desk.ring.disable(app: app, at: 5.1, reduced: false)
        desk.hear(desk.ring.lose(app: app, at: 5.2, reduced: false))
        #expect(desk.asked == asked && desk.ring.turn.finger == nil)
    }

    @Test(arguments: ["none", "slow", "set"]) func aTouchTheSystemTakesChoosesNothing(_ state: String) {
        var desk = Desk()
        desk.takes = false
        if state == "none" { desk.set("none", at: 0) }
        if state == "slow" {
            desk.tap(2, at: 0)
            desk.finish()
        }
        let asked = desk.asked
        desk.ring.land(angle: 0, at: 2)
        if state == "set" { desk.set("XL", at: 2.1) }
        desk.hear(desk.ring.lose(app: desk.app, at: 2.2, reduced: false))
        desk.finish()
        #expect(desk.asked == asked && desk.ring.turn.isAtRest)
        if state != "none" { #expect(desk.shown == desk.app) }
    }

    @Test func aDragTheSystemTakesChoosesTheNearest() {
        var desk = Desk()
        desk.ring.land(angle: 0, at: 0)
        desk.hear(desk.ring.drag(angle: -80, at: 1, moved: 90, app: desk.app))
        desk.hear(desk.ring.lose(app: desk.app, at: 1.1, reduced: false))
        desk.finish()
        #expect(desk.app == "M" && desk.shown == "M")
    }

    @Test func newOptionsNeverChoose() {
        var desk = Desk()
        desk.flick(at: 0)
        let app = desk.app, asked = desk.asked
        desk.ring.replace(["XS", "S", "M", "L", "XL"], app: app)
        desk.finish()
        #expect(desk.asked == asked && desk.shown == app && desk.ring.turn.layout == 1)
    }

    @Test func aRingThatLeavesMidFlickIsOnWhatTheAppHasWhenItComesBack() {
        var desk = Desk()
        desk.takes = false
        desk.flick(at: 0)
        desk.hear(desk.ring.leave(app: desk.app))
        let asked = desk.asked
        desk.ring.appChose(desk.app, at: 5, reduced: false)
        desk.finish()
        #expect(desk.shown == "S" && desk.asked == asked)
    }
}
