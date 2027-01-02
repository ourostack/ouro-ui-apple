import CoreGraphics
import Foundation
import Testing
@testable import OuroFeelCore

/// A made-up phone, 100 by 200 pixels of 4 points each, drawn a picture at a time.
@Suite struct FeelHardCutTests {
    private struct Page {
        var pixels = [UInt8](repeating: 250, count: 100 * 200 * 3)

        mutating func circle(_ x: Int, _ y: Int, _ radius: Int, _ colour: (Int, Int, Int)) {
            for dy in -radius...radius {
                let half = Int(Double(radius * radius - dy * dy).squareRoot())
                fill((x - half)..<(x + half + 1), (y + dy)..<(y + dy + 1), colour)
            }
        }
        mutating func fill(_ x: Range<Int>, _ y: Range<Int>, _ colour: (Int, Int, Int)) {
            for y in y.clamped(to: 0..<200) {
                for x in x.clamped(to: 0..<100) {
                    for (c, v) in [colour.0, colour.1, colour.2].enumerated() { pixels[(y * 100 + x) * 3 + c] = UInt8(v) }
                }
            }
        }
        /// The window in the wheel, 200 points across, with somebody in it who never stands still.
        mutating func show(_ colour: (Int, Int, Int), at t: Double, face: Bool = true) {
            fill(25..<75, 60..<110, colour)
            let x = 40 + Int(3 * sin(t * 9))
            if face { fill(x..<(x + 20), 75..<100, (113, 66, 29)) }
        }
    }
    private static let green = (136, 159, 42), blue = (60, 122, 193)

    private func film(_ fps: Double = 30, for seconds: Double = 2, skip: (Double) -> Bool = { _ in false }, _ draw: (inout Page, Double) -> Void) -> FeelPictures {
        var film = FeelPictures(width: 100, height: 200, screen: CGSize(width: 400, height: 800))
        for t in stride(from: 0, through: seconds, by: 1 / fps) where !skip(t) {
            var page = Page()
            draw(&page, t)
            film.pictures.append(.init(t: t, pixels: Data(page.pixels)))
        }
        film.moments = [0, seconds].map { .init(t: $0, things: [.init(FeelSeen(key: "wheel.poo", frame: CGRect(x: 100, y: 240, width: 200, height: 200)))]) }
        return film
    }
    private func mix(_ u: Double) -> (Int, Int, Int) {
        func one(_ a: Int, _ b: Int) -> Int { a + Int(Double(b - a) * min(1, max(0, u))) }
        return (one(Self.green.0, Self.blue.0), one(Self.green.1, Self.blue.1), one(Self.green.2, Self.blue.2))
    }

    /// Poopalz build 76.
    @Test func aPictureThatChangesInOneFrameFails() {
        let result = film { $0.show($1 < 1 ? Self.green : Self.blue, at: $1) }.picturesMoveOn()
        #expect(result.detections.map(\.what) == ["\"wheel.poo\" hard cut to another picture at 1 s: 200 by 200 pt changed in one frame (0.033 s), with nothing drawn between"], "\(result.text)")
    }

    @Test(arguments: [0.15, 0.25, 0.6]) func oneThatFadesPasses(_ long: Double) {
        let result = film { $0.show(mix(($1 - 1) / long), at: $1) }.picturesMoveOn()
        #expect(result.passed && result.findings.isEmpty, "\(result.text)")
    }

    /// As few pictures as GitHub's Macs take: one of them halfway.
    @Test func aQuickFadeDrawnOncePasses() {
        let result = film(15) { $0.show(mix(($1 - 1) / 0.13), at: $1) }.picturesMoveOn()
        #expect(result.passed && result.findings.isEmpty, "\(result.text)")
    }

    /// From the side, from the middle and all at once from below, as fast as iOS moves anything.
    @Test(arguments: [15.0, 30, 60]) func oneThatSlidesPasses(_ fps: Double) {
        let result = film(fps) { page, t in
            page.show(Self.green, at: t)
            let u = min(1, max(0, (t - 1) / 0.3)), edge = Int(50 * (1 - (1 - u) * (1 - u)))
            if edge > 0 {
                page.fill((75 - edge)..<75, 60..<110, Self.blue)
                page.fill((90 - edge)..<(110 - edge), 75..<100, (113, 66, 29))
                page.fill(75..<100, 60..<110, (250, 250, 250))
            }
        }.picturesMoveOn()
        #expect(result.detections.isEmpty, "\(result.text)")
    }

    @Test(arguments: [15.0, 30, 60]) func aSheetPasses(_ fps: Double) {
        let result = film(fps) { page, t in
            for row in 0..<10 { page.fill(5..<95, (row * 20 + 4)..<(row * 20 + 14), row % 2 == 0 ? Self.green : Self.blue) }
            let u = min(1, max(0, (t - 1) / 0.35)), top = 200 - Int(180 * (1 - pow(1 - u, 3)))
            if top < 200 {
                page.fill(0..<100, top..<200, (240, 240, 245))
                for row in 0..<6 { page.fill(10..<90, (top + 10 + row * 30)..<(top + 30 + row * 30), (90, 90, 200)) }
            }
        }.picturesMoveOn()
        #expect(result.detections.isEmpty, "\(result.text)")
    }

    /// Drawn too slowly, a fade could have come and gone: never a cut, and never silent about it.
    @Test func aBusyMacIsNeverACut() {
        let result = film(skip: { (0.9..<1.05).contains($0) }) { $0.show($1 < 1 ? Self.green : Self.blue, at: $1) }.picturesMoveOn()
        #expect(result.passed && result.text.contains("could not tell for 1 change"), "\(result.text)")
        // A wait just before, after which the old picture is filmed once more, or just after.
        for wait in [0.8..<0.95, 1.02..<1.2] {
            let near = film(skip: { wait.contains($0) }) { $0.show($1 < 1 ? Self.green : Self.blue, at: $1) }.picturesMoveOn()
            #expect(near.passed && near.text.contains("could not tell for 1 change"), "\(wait): \(near.text)")
        }
        // The next change was drawn in time, so it counts.
        let twice = film(for: 3, skip: { (0.9..<1.05).contains($0) }) { $0.show((1..<2).contains($1) ? Self.blue : Self.green, at: $1) }
        #expect(twice.picturesMoveOn().detections.count == 1, "\(twice.picturesMoveOn().text)")
    }

    /// A busy Mac films one drawing of a fade more than once before the app gets to the next. What was drawn when is from the two films of
    /// Poopalz's wheel that were called cuts, then one whose first drawing came late, and two with nothing left to draw after the big step (poopalz#822).
    @Test(arguments: [[(1.022, 0.24), (1.19, 0.95), (1.308, 1)], [(0.805, 0.19), (0.873, 0.57), (0.991, 0.95), (1.057, 1)], [(1, 0.95), (1.17, 1)], [(1.022, 0.24), (1.19, 1)], [(1.022, 0.04), (1.19, 1)]])
    func aFadeFilmedTwiceIsNeverACut(_ drawn: [(t: Double, u: Double)]) {
        // Filmed every 0.065 s, and as each was drawn.
        let times = drawn.map(\.t) + stride(from: 0.05, to: 2, by: 0.065).filter { t in !drawn.contains { abs($0.t - t) < 0.03 } }
        func film(_ u: (Double) -> Double) -> FeelPictures {
            var film = self.film { _, _ in }
            film.pictures = times.sorted().map { t in
                var page = Page()
                page.show(mix(u(t)), at: t)
                return .init(t: t, pixels: Data(page.pixels))
            }
            return film
        }
        let faded = film { t in drawn.last { $0.t <= t }?.u ?? 0 }.picturesMoveOn()
        #expect(faded.passed && faded.text.contains("could not tell for 1 change"), "\(faded.text)")
        // Filmed at the same times with nothing drawn between, it's a cut.
        let cut = film { $0 < drawn[0].t ? 0 : 1 }.picturesMoveOn()
        #expect(cut.detections.count == 1, "\(cut.text)")
    }

    /// None of these is a step of the cut beside it, as its colours go another way: a cut to a third picture, a press that dims the old one, and
    /// a dim that lifts from the new one.
    @Test func aCutJustBesideAnotherChangeFails() {
        func shown(_ colour: (Int, Int, Int), _ light: Double = 1) -> (Int, Int, Int) {
            (Int(Double(colour.0) * light), Int(Double(colour.1) * light), Int(Double(colour.2) * light))
        }
        let dark = (40, 40, 120)
        let films: [(what: String, film: FeelPictures)] = [
            ("a third picture", film { $0.show($1 < 0.8 ? Self.green : $1 < 1 ? Self.blue : dark, at: $1) }),
            ("a press", film { $0.show($1 < 1 ? shown(Self.green, 1 - 0.15 * min(1, max(0, ($1 - 0.75) / 0.1))) : dark, at: $1) }),
            ("a dim that lifts", film { $0.show($1 < 1 ? shown(Self.green, 0.96) : shown(Self.blue, $1 < 1.15 ? 0.96 : 1), at: $1) }),
        ]
        for (what, film) in films {
            let result = film.picturesMoveOn()
            #expect(result.detections.count == 1, "\(what): \(result.text)")
        }
    }

    /// The film began while the keyboard was still leaving, so all that's on the page was read somewhere else (#905).
    @Test func aCutOnAPageThatMovedIsNeverSilent() {
        func page(up: Double) -> [FeelPictures.Thing] {
            [("Words", 180, 30), ("wheel.poo", 240, 200), ("Kind", 460, 20), ("Next", 500, 40)].map { .init(FeelSeen(key: $0.0, frame: CGRect(x: 100, y: $0.1 - up, width: 200, height: $0.2))) }
        }
        var film = film { $0.show($1 < 1 ? Self.green : Self.blue, at: $1) }
        for (up, says) in [(100.0, "could not tell for 1 change"), (0, "hard cut to another picture")] {
            film.moments = [.init(t: 0, things: page(up: up)), .init(t: 2, things: page(up: 0))]
            #expect(film.picturesMoveOn().text.contains(says), "\(up): \(film.picturesMoveOn().text)")
        }
    }

    /// The last picture before a wait has the page elsewhere, and the change comes just after the wait.
    @Test func aCutJustAfterAMoveAndAWaitIsNeverSilent() {
        let result = film(skip: { (0.8..<0.95).contains($0) }) { page, t in
            let up = t < 0.8 ? 40 : 0
            page.fill(25..<75, (60 - up)..<(110 - up), t < 1 ? Self.green : Self.blue)
            page.fill(40..<60, (75 - up)..<(100 - up), (113, 66, 29))
        }.picturesMoveOn()
        #expect(result.passed && result.text.contains("could not tell"), "\(result.text)")
    }

    /// A photo was still fading in as the film began, and nothing shows it had.
    @Test func aFilmThatStartsHalfwayThroughAFadeIsNeverACut() {
        let result = film(15) { $0.show(mix(0.7 + $1 / 0.2), at: $1) }.picturesMoveOn()
        #expect(result.passed && result.text.contains("could not tell for 1 change"), "\(result.text)")
        // Seen at rest first, the same step is one.
        let rested = film(15) { $0.show(mix($1 < 0.19 ? 0.7 : 1), at: $1) }.picturesMoveOn()
        #expect(rested.detections.count == 1, "\(rested.text)")
    }

    /// What should change at once.
    @Test func whatIsRightAtOncePasses() {
        func passes(_ what: String, chosen: Bool = false, _ draw: @escaping (inout Page, Double) -> Void) {
            var film = film { draw(&$0, $1) }
            if chosen { film.moments[1].things[0].isChosen = true }
            let result = film.picturesMoveOn()
            #expect(result.passed && result.findings.isEmpty, "\(what): \(result.text)")
        }
        // Lines of letters: strokes a pixel wide, two apart.
        func words(_ page: inout Page, _ n: Int) {
            for line in 0..<12 { for x in stride(from: 6 + (line * 7 + n) % 5, to: 94, by: 3 + (line + n) % 2) { page.fill(x..<(x + 1), (20 + line * 6)..<(23 + line * 6), (20, 20, 20)) } }
        }
        passes("words") { words(&$0, $1 < 1 ? 0 : 3) }
        passes("a photo arriving where a blank was") { $0.show($1 < 1 ? (225, 225, 225) : Self.blue, at: $1, face: $1 >= 1) }
        passes("a page that empties") { if $1 < 1 { $0.show(Self.blue, at: $1) } else { $0.fill(25..<75, 60..<110, (225, 225, 225)) } }
        passes("a swatch") { $0.show($1 < 1 ? Self.green : Self.blue, at: $1, face: false) }
        // Thin, then not quite: a frame round something that stays.
        for wide in [2, 3] {
            passes("a border \(wide) wide") { page, t in
                if t >= 1 { page.fill(25..<75, 60..<110, Self.blue) }
                page.fill((25 + wide)..<(75 - wide), (60 + wide)..<(110 - wide), Self.green)
                page.fill(40..<60, 75..<100, (113, 66, 29))
            }
        }
        passes("an icon") { page, t in
            page.fill(40..<57, 70..<87, t < 1 ? Self.green : Self.blue)
            page.fill(45..<52, 74..<83, t < 1 ? (250, 250, 250) : (250, 220, 90))
        }
        passes("a round button") { $0.circle(50, 80, 16, $1 < 1 ? Self.green : Self.blue) }
        passes("a photo arriving over a grey icon") { page, t in
            if t < 1 { page.fill(25..<75, 60..<110, (225, 225, 230)); page.circle(50, 85, 12, (190, 190, 196)) } else { page.show(Self.blue, at: t) }
        }
        passes("a press") { $0.show((1..<1.2).contains($1) ? Self.blue : Self.green, at: $1) }
        passes("a card you pick", chosen: true) { $0.show($1 < 1 ? Self.green : Self.blue, at: 0) }
        passes("other colours for the whole page") { page, t in
            page.fill(0..<100, 0..<200, t < 1 ? (250, 250, 250) : (20, 20, 24))
            for row in 0..<8 { page.fill(5..<60, (row * 24 + 6)..<(row * 24 + 16), t < 1 ? Self.green : Self.blue) }
            // A photo across the middle that stays as it is.
            page.fill(0..<100, 80..<110, (200, 120, 60))
        }
    }

    private func cards(_ page: inout Page, _ t: Double) {
        for row in 0..<2 { for column in 0..<2 {
            page.fill((column * 48 + 4)..<(column * 48 + 40), (row * 60 + 8)..<(row * 60 + 50), t < 1 ? Self.green : Self.blue)
            page.fill((column * 48 + 10)..<(column * 48 + 30), (row * 60 + 14)..<(row * 60 + 40), t < 1 ? (200, 40, 40) : (240, 230, 90))
        } }
    }
    private func things(_ names: [String], at place: (Int) -> CGRect, tabs: Int = 0) -> [FeelPictures.Thing] {
        let page = names.enumerated().map { FeelPictures.Thing(FeelSeen(key: $1, frame: place($0))) }
        return page + (0..<5).map { .init(FeelSeen(key: "Tab \($0)", frame: CGRect(x: 80 * $0, y: 750, width: 80, height: 50)), isChosen: $0 == tabs, isTab: true) }
    }

    /// Other pages and other tabs, whose pictures aren't the same picture changed. What stays in the tab bar says nothing about the page.
    @Test func anotherPagePasses() {
        func place(_ n: Int) -> CGRect { CGRect(x: 16 + 192 * (n % 2), y: 32 + 240 * (n / 2), width: 144, height: 168) }
        var film = film { cards(&$0, $1) }
        film.moments = [.init(t: 0, things: things(["Toast", "Soup", "Stew", "Eggs"], at: place)), .init(t: 2, things: things(["Flour", "Milk", "Oats"], at: { place($0).offsetBy(dx: 0, dy: 30) }))]
        #expect(film.picturesMoveOn().passed, "a page: \(film.picturesMoveOn().text)")
        film.moments = [.init(t: 0, things: things(["Toast", "Soup", "Stew", "Eggs"], at: place)), .init(t: 2, things: things(["Flour", "Milk", "Oats", "Rice"], at: place, tabs: 1))]
        #expect(film.picturesMoveOn().passed, "a tab laid out the same: \(film.picturesMoveOn().text)")
    }

    /// A photo and its date give way to the next: other names, in the same places.
    @Test func aPageWhoseNamesChangeIsTheSamePage() {
        var film = film { $0.show($1 < 1 ? Self.green : Self.blue, at: $1) }
        func photo(_ name: String, _ n: Int) -> [FeelPictures.Thing] {
            [(name, 240, 200), ("\(name), 3 June", 460, 20), ("\(n) of 12", 500, 20), ("Next", 560, 44)].map { .init(FeelSeen(key: $0.0, frame: CGRect(x: 100, y: $0.1, width: 200, height: $0.2))) }
        }
        film.moments = [.init(t: 0, things: photo("Beach", 3)), .init(t: 2, things: photo("Hill", 4))]
        #expect(film.picturesMoveOn().detections.count == 1, "\(film.picturesMoveOn().text)")
    }

    /// A step on and a step back end as they began, so what was picked is read at each turn.
    @Test func aCardPickedByATurnPasses() {
        var film = film(for: 3) { $0.show((0.7..<2.1).contains($1) ? Self.blue : Self.green, at: 0) }
        film.turned = ["Cards"]
        let card = FeelSeen(key: "wheel.poo", frame: CGRect(x: 100, y: 240, width: 200, height: 200))
        film.moments = [(0, false), (0.3, false), (1.7, true), (3, false)].map { .init(t: $0.0, things: [.init(card, isChosen: $0.1)]) }
        #expect(film.picturesMoveOn().passed, "\(film.picturesMoveOn().text)")
        film.moments = film.moments.map { .init(t: $0.t, things: [.init(card)]) }
        #expect(film.picturesMoveOn().detections.count == 1, "\(film.picturesMoveOn().text)")
    }

    /// Pressed, it dims at once and stays so while the finger is down, then fades into the next.
    @Test func aPictureYouPressThatFadesPasses() {
        func dim(_ colour: (Int, Int, Int)) -> (Int, Int, Int) { ((colour.0 + 250) / 2, (colour.1 + 250) / 2, (colour.2 + 250) / 2) }
        let result = film { page, t in
            page.show(t < 1 ? Self.green : t < 1.13 ? dim(Self.green) : mix((t - 1.13) / 0.25), at: 0)
            if t >= 1, t < 1.13 { page.fill(40..<60, 75..<100, dim((113, 66, 29))) }
        }.picturesMoveOn()
        #expect(result.passed && result.findings.isEmpty, "\(result.text)")
    }

    /// Something that uncovers what's under it, which never moves, a hand's width a frame.
    @Test func aCurtainPasses() {
        let result = film(15) { page, t in
            let edge = Int(100 * min(1, max(0, (t - 1) / 0.3)))
            for (x, on) in [(0..<edge, true), (edge..<100, false)] where !x.isEmpty {
                page.fill(x, 40..<110, on ? Self.blue : Self.green)
                for column in stride(from: 4, to: 100, by: 16) { page.fill((column..<(column + 8)).clamped(to: x), 50..<100, on ? (250, 220, 90) : (113, 66, 29)) }
            }
        }.picturesMoveOn()
        #expect(result.detections.isEmpty, "\(result.text)")
    }

    /// Tapped, a ring turns round the picture as it cuts, as Poopalz's wheel does. The ring's movement isn't the picture's.
    @Test(arguments: [15.0, 30]) func aCutInsideATurningRingFails(_ fps: Double) {
        let colours = [(155, 156, 0), (170, 20, 39), (47, 98, 156), (248, 152, 54), (98, 157, 28), (81, 85, 77)]
        let result = film(fps) { page, t in
            let turned = 60 * min(1, max(0, (t - 1) / 0.3))
            for y in 40..<130 {
                for x in 5..<95 {
                    let far = hypot(Double(x) - 50, Double(y) - 85), angle = (atan2(Double(y) - 85, Double(x) - 50) * 180 / .pi + 360 - turned).truncatingRemainder(dividingBy: 360)
                    if far > 32, far < 45 { page.fill(x..<(x + 1), y..<(y + 1), colours[Int(angle / 60 + 6) % 6]) }
                }
            }
            page.circle(50, 85, 28, t < 1 ? Self.green : Self.blue)
            page.fill(40..<60, 75..<100, (113, 66, 29))
        }.picturesMoveOn()
        #expect(result.detections.count == 1 && result.text.contains("wheel.poo"), "\(result.text)")
    }

    @Test func aFilmThatEndsEarlySaysSo() {
        var short = film { $0.show(mix(($1 - 1) / 0.3), at: $1) }
        short.ended = "the screen changed size"
        #expect(!short.picturesMoveOn().passed && short.picturesMoveOn().detections.isEmpty && short.picturesMoveOn().text.contains("the screen changed size"))
    }

    /// The ground in one frame and whoever stands on it in the next is no movement.
    @Test func aCutInTwoHalvesFails() {
        let result = film { page, t in
            page.fill(25..<75, 60..<85, t < 1 ? Self.green : Self.blue)
            page.fill(25..<75, 85..<110, t < 1.03 ? Self.blue : Self.green)
            page.fill(35..<60, 65..<105, (250, 220, 90))
        }.picturesMoveOn()
        #expect(!result.detections.isEmpty, "\(result.text)")
    }

    /// A settings page where only a knob moves.
    @Test func aTurnThatChangesLittlePasses() {
        var film = film { $0.fill(($1 < 1 ? 40 : 48)..<($1 < 1 ? 47 : 55), 100..<107, Self.blue) }
        film.turned = ["Text size"]
        #expect(film.picturesMoveOn().passed && film.picturesMoveOn().text.contains("nothing as big as a picture changed"), "\(film.picturesMoveOn().text)")
    }

    @Test func whatCannotBeJudgedSaysSo() {
        let still = film { $0.show(Self.green, at: 0 * $1) }.picturesMoveOn()
        #expect(!still.passed && still.detections.isEmpty && still.text.contains("nothing as big as a picture changed"), "\(still.text)")
        // As Spoonjoy's search came out, once the keyboard had been up: a black window lay over the app.
        var black = film { page, _ in page.fill(0..<100, 0..<200, (0, 0, 0)) }
        for turned in [[], ["wheel"]] {
            black.turned = turned
            #expect(!black.picturesMoveOn().passed && black.picturesMoveOn().text.contains("in one colour"), "\(black.picturesMoveOn().text)")
        }
        // Black from part way, over a cut nobody could see.
        let covered = film { page, t in if t < 0.7 { page.show(Self.green, at: t) } else { page.fill(0..<100, 0..<200, (0, 0, 0)) } }.picturesMoveOn()
        #expect(!covered.passed && covered.detections.isEmpty && covered.text.contains("in one colour"), "\(covered.text)")
        // The only wheel had gone by its turn: that's no reason to fail, and no reason to say there was none.
        var gone = film { $0.show(Self.green, at: 0 * $1) }
        gone.notTurned = 1
        #expect(gone.picturesMoveOn().passed && gone.picturesMoveOn().text.contains("1 more could be turned"), "\(gone.picturesMoveOn().text)")
        var short = film { $0.show(Self.green, at: 0 * $1) }
        (short.turned, short.ended) = (["wheel"], "the screen changed size")
        #expect(!short.picturesMoveOn().passed && short.picturesMoveOn().text.contains("the screen changed size"))
        var bare = film { page, t in if t < 1 { page.show(Self.green, at: t) } }
        bare.moments[1].things = []
        #expect(bare.picturesMoveOn().passed, "an empty page is one colour too: \(bare.picturesMoveOn().text)")
        let empty = FeelPictures(width: 100, height: 200, screen: .zero).picturesMoveOn()
        #expect(!empty.passed && empty.text.contains("recorded no pictures"))
        var cut = film { $0.show($1 < 1 ? Self.green : Self.blue, at: $1) }
        cut.isStill = true
        #expect(cut.picturesMoveOn().passed)
        (cut.isStill, cut.isWithoutAnimations) = (false, true)
        #expect(!cut.picturesMoveOn().passed && cut.picturesMoveOn().detections.isEmpty)
    }

    @Test func aFilmIsTheSameOnceUnpacked() throws {
        let film = film(for: 0.5) { $0.show(Self.green, at: $1) }
        let packed = try #require(film.packed)
        #expect(packed.count < 100_000 && FeelPictures(packed: packed) == film)
    }
}
