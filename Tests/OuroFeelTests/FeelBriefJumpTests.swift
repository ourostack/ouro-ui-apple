import CoreGraphics
import Testing
@testable import OuroFeelCore

@Suite struct FeelBriefJumpTests {
    private let page = ["Pick one": 100.0, "Send": 300, "To all": 400, "Edit": 460]

    private func seen(_ places: [String: Double], height: Double = 40) -> [FeelSeen] {
        places.map { FeelSeen(key: $0.key, label: $0.key, frame: CGRect(x: 50, y: $0.value, width: 300, height: height)) }
    }

    /// A second at 60 frames a second, with `between` drawn from 0.3 s to 0.5 s.
    private func film(_ between: [FeelSeen], end: [String: Double]? = nil, stalledAt: Double? = nil) -> FeelFilm {
        FeelFilm(window: CGRect(x: 0, y: 0, width: 400, height: 800), frames: (0...60).map { i in
            let t = Double(i) / 60
            return FeelFrame(t: t, seen: (18..<30).contains(i) ? between : seen(i < 18 ? page : end ?? page))
        }, stalledAt: stalledAt)
    }

    /// Poopalz at 481261bb: a row came for a moment as the send went through.
    @Test func aRowThatComesAndGoesFails() {
        let result = film(seen(["Pick one": 100, "Send": 300, "How was it?": 350, "To all": 430, "Edit": 490])).nothingJumpsAndComesBack()
        #expect(result.detections.map(\.what)
                == ["\"To all\", \"Edit\" jumped down 30 pt at 0.300 s and came back 0.200 s later, while \"How was it?\" came and went"], "\(result.text)")
    }

    /// A row wider than the rest widens a stack that hugs its content, so what's in it moves left as it goes down.
    @Test func aJumpThatAlsoShiftsSidewaysFails() {
        let moved = seen(["Pick one": 100, "Send": 300]) + seen(["To all": 430, "Edit": 490]).map { FeelSeen(key: $0.key, label: $0.label, frame: $0.frame.offsetBy(dx: -30, dy: 0)) }
        let result = film(moved).nothingJumpsAndComesBack()
        #expect(result.detections.first?.what.hasPrefix("\"To all\", \"Edit\" jumped down 30 pt") == true, "\(result.text)")
    }

    @Test func aPageThatHoldsStillPasses() {
        let result = film(seen(page)).nothingJumpsAndComesBack()
        #expect(result.passed && result.summary == "4 things stayed where they were through 61 frames", "\(result.text)")
    }

    /// The page that slid over it hides what comes back, or all of it.
    @Test func onlyWhatYouSeeJumpFails() {
        var covered = film(seen(["Pick one": 100, "Send": 300, "To all": 430, "Edit": 490]))
        for i in 24..<30 { for n in covered.frames[i].seen.indices { covered.frames[i].seen[n].hidden = true } }
        #expect(covered.nothingJumpsAndComesBack().detections.count == 1, "\(covered.nothingJumpsAndComesBack().text)")
        for i in 18..<30 { for n in covered.frames[i].seen.indices { covered.frames[i].seen[n].hidden = true } }
        #expect(covered.nothingJumpsAndComesBack().passed, "\(covered.nothingJumpsAndComesBack().text)")
    }

    @Test func aRowThatStaysPasses() {
        let grown = ["Pick one": 100.0, "Send": 300, "Sent": 350, "To all": 430, "Edit": 490]
        #expect(film(seen(grown), end: grown).nothingJumpsAndComesBack().passed, "what it pushed down stays there")
    }

    @Test func aRowThatComesAndGoesBelowPasses() {
        #expect(film(seen(page.merging(["Sent": 600]) { $1 })).nothingJumpsAndComesBack().passed)
    }

    @Test func oneThingThatBouncesPasses() {
        #expect(film(seen(page.merging(["Send": 290]) { $1 })).nothingJumpsAndComesBack().passed)
    }

    @Test func aCardThatShrinksUnderAFingerPasses() {
        #expect(film(seen(["Pick one": 108, "Send": 302, "To all": 396, "Edit": 453], height: 38)).nothingJumpsAndComesBack().passed)
        #expect(film(seen(["Pick one": 108, "Send": 302, "To all": 396, "Edit": 453])).nothingJumpsAndComesBack().passed)
    }

    @Test func aMoveTooSmallToSeePasses() {
        #expect(film(seen(["Pick one": 100, "Send": 300, "To all": 403, "Edit": 463])).nothingJumpsAndComesBack().passed)
    }

    @Test func whatIsMeantToBounceIsIgnored() {
        #expect(film(seen(page.merging(["To all": 430, "Edit": 490]) { $1 })).nothingJumpsAndComesBack(ignoring: ["To all", "Edit"]).passed)
    }

    @Test func aNameShownTwiceIsNotFollowed() {
        let rows = seen(page.merging(["To all": 430]) { $1 }) + [FeelSeen(key: "To all", label: "To all", frame: CGRect(x: 50, y: 600, width: 300, height: 40))]
        #expect(film(rows).nothingJumpsAndComesBack().passed)
    }

    /// Poopalz's pals' newest card on a shut Duo as a poo went through (run 52410380865, film 48D89DBE): nothing else was under
    /// the row that came, and the card ended shorter.
    @Test func aCardThatJumpsAloneAndStaysThereFails() {
        let drops: [(t: Double, y: Double, height: Double)] = [
            (0.516, 610.3, 80), (0.533, 610.3, 80), (0.614, 610.3, 79.6), (0.65, 610.3, 74.3), (0.696, 609.5, 71.8), (0.733, 600.6, 69.3),
            (0.767, 591.8, 67.8), (0.821, 584.5, 66.8)]
        func card(_ y: Double, _ height: Double, hidden: Bool? = nil) -> [FeelSeen] {
            var card = FeelSeen(key: "newest", label: "Felix", frame: CGRect(x: 20, y: y, width: 342, height: height))
            card.hidden = hidden
            return seen(page) + [card]
        }
        func sent(_ drops: [(t: Double, y: Double, height: Double)], lastAtRest: Double = 0.5) -> FeelResult {
            let before = [0, 0.1, 0.219, 0.233, 0.297, 0.35, lastAtRest].map { FeelFrame(t: $0, seen: card(558.3, 80)) }
            let after = [0.886, 1, 1.1].map { FeelFrame(t: $0, seen: card(558.3, 64, hidden: true)) }
            return FeelFilm(window: CGRect(x: 0, y: 0, width: 400, height: 800),
                            frames: before + drops.map { FeelFrame(t: $0.t, seen: card($0.y, $0.height)) } + after).nothingJumpsAndComesBack()
        }
        #expect(sent(drops).detections.map(\.what) == ["\"Felix\" jumped down 52 pt at 0.516 s and came back 0.370 s later"], "\(sent(drops).text)")
        // The film itself drew nothing for 0.219 s before it, long enough to have glided there.
        let held = sent(drops, lastAtRest: 0.36)
        #expect(!held.passed && held.detections.isEmpty, "\(held.text)")
        // One that is on its way in every frame, or no farther than a press moves it, could be what was pressed.
        let glides = drops.enumerated().map { (t: $1.t, y: 558.3 + 52 * (1 - abs(Double($0) - 3.5) / 4), height: 80.0) }
        #expect(sent(glides).passed, "\(sent(glides).text)")
        #expect(sent(drops.map { ($0.t, 570, 80) }).passed)
    }

    /// Card "newest" at these frames from 0.3 s, one a sixtieth, at home before and after.
    private func alone(_ out: [CGRect], home: CGRect = CGRect(x: 20, y: 500, width: 340, height: 80), covered: Bool = false, stall: Double = 0, rate: Double = 60) -> FeelResult {
        func card(_ frame: CGRect, hidden: Bool = false) -> [FeelSeen] {
            var card = FeelSeen(key: "newest", label: "Felix", frame: frame)
            if hidden { card.hidden = true }
            return seen(page) + [card]
        }
        let places = Array(repeating: home, count: 18) + out + Array(repeating: home, count: 30)
        return FeelFilm(window: CGRect(x: 0, y: 0, width: 400, height: 800), frames: places.enumerated().map { i, frame in
            FeelFrame(t: Double(i) / rate + (i >= 18 ? stall : 0), seen: card(frame, hidden: covered && i >= 18 + out.count))
        }).nothingJumpsAndComesBack()
    }

    @Test(arguments: [1, 2]) func aCardOutOfPlaceForAFrameFails(frames: Int) {
        let home = CGRect(x: 20, y: 500, width: 340, height: 80)
        let out = Array(repeating: home.offsetBy(dx: 0, dy: 52), count: frames)
        let easing = (1...18).map { home.offsetBy(dx: 0, dy: 52 * (1 - Double($0) / 18)) }
        for result in [alone(out), alone(out + easing), alone(out, covered: true), alone(out + easing.prefix(8), covered: true), alone(out.map { $0.offsetBy(dx: 0, dy: -104) })] {
            #expect(!result.detections.isEmpty, "\(result.text)")
        }
    }

    /// SwiftUI's frame reaches from where a thing is drawn to where it's going.
    @Test(arguments: [60.0, -60]) func aCardThatGlidesAwayAndBackPasses(by: Double) {
        let home = CGRect(x: 20, y: 500, width: 340, height: 80), away = home.offsetBy(dx: 0, dy: by)
        let there = (1...18).map { home.offsetBy(dx: 0, dy: by * Double($0) / 18) }
        let rest = Array(repeating: away, count: 30)
        #expect(alone(there + rest + there.reversed()).passed)
        let stretched = there.map { $0.union(away) } + rest + there.reversed().map { $0.union(home) }
        #expect(alone(stretched).passed, "\(alone(stretched).text)")
        #expect(!alone(rest).detections.isEmpty)
    }

    /// A slow machine draws a glide in a few big steps.
    @Test(arguments: [60.0, 30, 20], [0.2, 0.3]) func aQuickGlidePassesHoweverFewFramesItGets(rate: Double, time: Double) {
        let home = CGRect(x: 20, y: 400, width: 340, height: 80), steps = Int((time * rate).rounded())
        for by in [60.0, 120, 300, -60, -120, -300] {
            let away = home.offsetBy(dx: 0, dy: by), rest = Array(repeating: away, count: Int(rate / 2))
            for ease in [{ $0 }, { 1 - (1 - $0) * (1 - $0) }] as [(Double) -> Double] {
                let there = (1...steps).map { home.offsetBy(dx: 0, dy: by * ease(Double($0) / Double(steps))) }
                let back = (1...steps).map { home.offsetBy(dx: 0, dy: by * (1 - ease(Double($0) / Double(steps)))) }
                #expect(alone(there + rest + back, home: home, rate: rate).passed, "\(by)")
                let stretched = there.map { $0.union(away) } + rest + back.map { $0.union(home) }
                #expect(alone(stretched, home: home, rate: rate).passed, "stretched \(by): \(alone(stretched, home: home, rate: rate).text)")
            }
            #expect(!alone(rest, home: home, rate: rate).detections.isEmpty, "\(by)")
        }
    }

    @Test(arguments: [0.05, 0.08, 0.098], [0.1, 0.15]) func aGlideNearlyDoneBeforeItIsDrawnIsNeverNamed(gap: Double, time: Double) {
        let home = CGRect(x: 20, y: 400, width: 340, height: 80)
        for by in [60.0, -60] {
            func at(_ t: Double) -> CGRect { home.offsetBy(dx: 0, dy: by * (1 - pow(1 - min(t / time, 1), 2))) }
            let there = (0..<12).map { at(gap + Double($0) / 60) }, rest = Array(repeating: at(1), count: 30)
            let back = (1...12).map { home.offsetBy(dx: 0, dy: at(1).minY - at(Double($0) / 60).minY) }
            for out in [there + rest + back, there.map { $0.union(at(1)) } + rest + back.map { $0.union(home) }] {
                let result = alone(out, home: home, stall: gap - 1.0 / 60)
                #expect(result.detections.isEmpty, "\(result.text)")
            }
        }
    }

    @Test(arguments: [1.0, -1]) func aCardPutAwayThatDriftsOnFails(way: Double) {
        let home = CGRect(x: 20, y: 500, width: 340, height: 80)
        let out = [52.0, 56] + (1...18).map { 56 * (1 - Double($0) / 18) }
        #expect(!alone(out.map { home.offsetBy(dx: 0, dy: way * $0) }).detections.isEmpty)
    }

    @Test func aThingThatOnlyGrowsOrScalesPasses() {
        func held(_ frame: CGRect, from home: CGRect) -> FeelResult { alone(Array(repeating: frame, count: 18), home: home) }
        let box = CGRect(x: 20, y: 700, width: 340, height: 44)
        #expect(held(CGRect(x: 20, y: 660, width: 340, height: 84), from: box).passed)
        #expect(held(CGRect(x: 20, y: 700, width: 340, height: 84), from: box).passed)
        #expect(held(CGRect(x: 125, y: 525, width: 150, height: 150), from: CGRect(x: 150, y: 550, width: 100, height: 100)).passed)
        // The heading of a card 600 tall, held at 0.92 of its size.
        #expect(held(CGRect(x: 32, y: 124, width: 276, height: 22), from: CGRect(x: 18, y: 100, width: 300, height: 24)).passed)
    }

    /// Nobody can tell a quick glide from a jump that the app didn't draw.
    @Test func aCardThatIsElsewhereAfterALongFrameCouldNotBeChecked() {
        let away = CGRect(x: 20, y: 540, width: 340, height: 80)
        for (frames, stall) in [(30, 0.15), (30, 0.2), (30, 0.3), (2, 0.15)] {
            let result = alone(Array(repeating: away, count: frames), stall: stall)
            #expect(!result.passed && result.detections.isEmpty, "\(result.text)")
        }
    }

    /// A button with an identifier is filmed beside its own words.
    @Test func aButtonAndItsWordsAreOneThing() {
        let named = { (y: Double) in FeelSeen(key: "send.button", label: "Send", frame: CGRect(x: 40, y: y, width: 320, height: 44)) }
        var bounced = film(seen(page.merging(["Send": 290]) { $1 }))
        for i in bounced.frames.indices { bounced.frames[i].seen.append(named((18..<30).contains(i) ? 288 : 298)) }
        #expect(bounced.nothingJumpsAndComesBack().passed, "\(bounced.nothingJumpsAndComesBack().text)")
    }

    /// Everything above a row that comes goes up as everything under it goes down, the button and its words among it.
    @Test func aPressedButtonDoesNotHideAJump() {
        var jumped = film(seen(page.merging(["Send": 285, "To all": 415, "Edit": 475]) { $1 }))
        for i in jumped.frames.indices {
            jumped.frames[i].seen.append(FeelSeen(key: "send.button", label: "Send", frame: CGRect(x: 40, y: (18..<30).contains(i) ? 283 : 298, width: 320, height: 44)))
        }
        let result = jumped.nothingJumpsAndComesBack()
        #expect(result.detections.first?.what.hasPrefix("\"To all\", \"Edit\" jumped down 15 pt") == true, "\(result.text)")
    }

    /// SwiftUI stretches a moving thing's frame from where it's drawn to where it's going, 12 points of the way to 30 here.
    @Test func aJumpThatNeverComesToRestFails() {
        let stretched = seen(["Pick one": 100, "Send": 300]) + seen(["To all": 412, "Edit": 472], height: 58)
        let result = film(stretched).nothingJumpsAndComesBack()
        #expect(result.detections.first?.what.hasPrefix("\"To all\", \"Edit\" jumped down 12 pt") == true, "\(result.text)")
    }

    /// The same, 30 points down and 30 left: the frame is stretched both ways.
    @Test func aSidewaysJumpThatNeverComesToRestFails() {
        let stretched = [("To all", 412.0), ("Edit", 472)].map { FeelSeen(key: $0, label: $0, frame: CGRect(x: 20, y: $1, width: 318, height: 58)) }
        let result = film(seen(["Pick one": 100, "Send": 300]) + stretched).nothingJumpsAndComesBack()
        #expect(result.detections.first?.what.hasPrefix("\"To all\", \"Edit\" jumped down 12 pt") == true, "\(result.text)")
    }

    /// Small neighbours on a pressed card move almost alike. On the way there each frame also reaches from where it's drawn to
    /// where it's going.
    @Test(arguments: [0.96, 0.97, 1.03, 1.05]) func smallThingsOnACardThatScalesPass(scale: Double) {
        let card = CGPoint(x: 200, y: 350)
        let things = [("Like", CGRect(x: 52, y: 492, width: 16, height: 16)), ("Comment", CGRect(x: 82, y: 492, width: 16, height: 16)),
                      ("12 likes", CGRect(x: 170, y: 513, width: 60, height: 14)), ("Today", CGRect(x: 175, y: 533, width: 50, height: 14))]
        func on(_ scale: Double) -> [CGRect] {
            things.map { CGRect(x: card.x + ($0.1.minX - card.x) * scale, y: card.y + ($0.1.minY - card.y) * scale,
                                width: $0.1.width * scale, height: $0.1.height * scale) }
        }
        for step in 1...50 {
            let drawn = zip(on(1 + (scale - 1) * Double(step) / 50), on(scale)).map { $0.union($1) }
            var pressed = film(seen(page))
            for i in pressed.frames.indices {
                pressed.frames[i].seen += zip(things, (18..<30).contains(i) ? drawn : on(1)).map { FeelSeen(key: $0.0, label: $0.0, frame: $1) }
            }
            let result = pressed.nothingJumpsAndComesBack()
            #expect(result.passed, "\(step * 2)% of the way: \(result.text)")
        }
    }

    @Test func thingsThatOnlyGrowPass() {
        #expect(film(seen(["Pick one": 100, "Send": 300]) + seen(["To all": 400, "Edit": 460], height: 58)).nothingJumpsAndComesBack().passed)
    }

    @Test func smallWordsOnACardThatShrinksPass() {
        func words(_ scale: Double) -> [FeelSeen] {
            [("12", 20.0, 130.0), ("Day", 24, 150)].map { name, width, below in
                FeelSeen(key: name, label: name, frame: CGRect(x: 200 - width * scale / 2, y: 400 + (below - 7) * scale, width: width * scale, height: 14 * scale))
            }
        }
        var pressed = film(seen(page))
        for i in pressed.frames.indices { pressed.frames[i].seen += words((18..<30).contains(i) ? 0.96 : 1) }
        #expect(pressed.nothingJumpsAndComesBack().passed, "\(pressed.nothingJumpsAndComesBack().text)")
    }

    /// Two tabs stay put when a tap opens another page, and so does a button beside its own words.
    @Test func aPageThatWentAwayIsNoPass() {
        let button = [FeelSeen(key: "send.button", label: "Send", frame: CGRect(x: 40, y: 298, width: 320, height: 44))] + seen(["Send": 300])
        for left in [seen(["Home": 740]) + [FeelSeen(key: "You", label: "You", frame: CGRect(x: 360, y: 740, width: 40, height: 40))], button] {
            var opened = film([])
            for i in opened.frames.indices { opened.frames[i].seen = left + (i < 18 ? seen(["Pick one": 100, "To all": 400, "Edit": 460]) : seen(["Next page": 100])) }
            let result = opened.nothingJumpsAndComesBack()
            #expect(result.summary.hasPrefix("could not check"), "\(result.text)")
        }
    }

    /// Poopalz's Send on a shut iPhone Duo: the loo covered the wheel, and the tabs at the side were half of all there was.
    @Test func aPageHalfGoneIsNoPass() {
        let result = film(seen(page), end: ["Pick one": 100, "Send": 300, "Next page": 200]).nothingJumpsAndComesBack()
        #expect(result.summary.hasPrefix("could not check"), "\(result.text)")
    }

    /// Five tabs can outnumber what is on a page, and a page that was replaced may have jumped first.
    @Test func fiveTabsAreNotThePage() {
        let names = ["Home", "Feed", "Pals", "Log", "You"]
        let tabs = names.enumerated().map { i, name in FeelSeen(key: name, label: name, frame: CGRect(x: Double(i) * 80, y: 740, width: 60, height: 40)) }
        var opened = film(seen(page.merging(["To all": 430, "Edit": 490]) { $1 }))
        for i in opened.frames.indices { opened.frames[i].seen = tabs + (i < 48 ? opened.frames[i].seen : seen(["Next page": 100])) }
        #expect(opened.nothingJumpsAndComesBack(tabs: names).summary.hasPrefix("could not check"))
        var stayed = film(seen(page))
        for i in stayed.frames.indices { stayed.frames[i].seen += tabs }
        #expect(stayed.nothingJumpsAndComesBack(tabs: names).passed)
    }

    @Test func aJumpTheAppWasHeldThroughIsNoPass() {
        var held = film(seen(page))
        held.frames.removeAll { $0.t > 0.2 && $0.t < 0.6 }
        let result = held.nothingJumpsAndComesBack()
        #expect(!result.passed && result.detections.isEmpty, "\(result.text)")
    }

    @Test func whatItCannotSeeIsNoPass() {
        for unseen in [FeelFilm(window: .zero, frames: [], stalledAt: 0), film(seen(page), stalledAt: 1), film(seen(page), end: ["Next page": 100])] {
            let result = unseen.nothingJumpsAndComesBack()
            #expect(!result.passed && result.detections.isEmpty && result.summary.hasPrefix("could not check"), "\(result.text)")
        }
    }
}
