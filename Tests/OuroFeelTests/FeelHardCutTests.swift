import CoreGraphics
import Foundation
import Testing
@testable import OuroFeelCore

/// A made-up phone, 100 by 200 pixels of 4 points each, drawn a picture at a time.
@Suite struct FeelHardCutTests {
    private struct Page {
        var pixels = [UInt8](repeating: 250, count: 100 * 200 * 3)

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
        film.before = [.init(FeelSeen(key: "wheel.poo", frame: CGRect(x: 100, y: 240, width: 200, height: 200)))]
        film.after = film.before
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

    @Test func aSheetPasses() {
        let result = film(30) { page, t in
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
        // The next change was drawn in time, so it counts.
        let twice = film(for: 3, skip: { (0.9..<1.05).contains($0) }) { $0.show((1..<2).contains($1) ? Self.blue : Self.green, at: $1) }
        #expect(twice.picturesMoveOn().detections.count == 1, "\(twice.picturesMoveOn().text)")
    }

    /// What should change at once.
    @Test func whatIsRightAtOncePasses() {
        func passes(_ what: String, chosen: Bool = false, _ draw: @escaping (inout Page, Double) -> Void) {
            var film = film { draw(&$0, $1) }
            if chosen { film.after[0].isChosen = true }
            let result = film.picturesMoveOn()
            #expect(result.passed && result.findings.isEmpty, "\(what): \(result.text)")
        }
        // Lines of letters: strokes a pixel wide, two apart.
        func words(_ page: inout Page, _ n: Int) {
            for line in 0..<12 { for x in stride(from: 6 + (line * 7 + n) % 5, to: 94, by: 3 + (line + n) % 2) { page.fill(x..<(x + 1), (20 + line * 6)..<(23 + line * 6), (20, 20, 20)) } }
        }
        passes("words") { words(&$0, $1 < 1 ? 0 : 3) }
        passes("a photo arriving where a blank was") { $0.show($1 < 1 ? (225, 225, 225) : Self.blue, at: $1, face: $1 >= 1) }
        passes("a swatch") { $0.show($1 < 1 ? Self.green : Self.blue, at: $1, face: false) }
        passes("a press") { $0.show((1..<1.2).contains($1) ? Self.blue : Self.green, at: $1) }
        passes("a card you pick", chosen: true) { $0.show($1 < 1 ? Self.green : Self.blue, at: 0) }
        passes("other colours for the whole page") { page, t in
            page.fill(0..<100, 0..<200, t < 1 ? (250, 250, 250) : (20, 20, 24))
            for row in 0..<8 { page.fill(5..<60, (row * 24 + 6)..<(row * 24 + 16), t < 1 ? Self.green : Self.blue) }
        }
    }

    /// Other pages, whose pictures aren't the same picture changed.
    @Test func anotherPagePasses() {
        var film = film { page, t in
            for row in 0..<3 { for column in 0..<2 {
                page.fill((column * 48 + 4)..<(column * 48 + 44), (row * 60 + 8)..<(row * 60 + 56), t < 1 ? Self.green : Self.blue)
                page.fill((column * 48 + 10)..<(column * 48 + 30), (row * 60 + 14)..<(row * 60 + 40), t < 1 ? (200, 40, 40) : (240, 230, 90))
            } }
        }
        film.before = ["Toast", "Soup", "Stew", "Kitchen", "Pantry"].enumerated().map { .init(FeelSeen(key: $1, frame: CGRect(x: 16, y: 30 + 100 * $0, width: 160, height: 90))) }
        film.after = ["Eggs", "Flour", "Kitchen", "Pantry"].enumerated().map { .init(FeelSeen(key: $1, frame: CGRect(x: 16, y: 30 + 100 * $0, width: 160, height: 90))) }
        #expect(film.picturesMoveOn().passed, "\(film.picturesMoveOn().text)")
    }

    @Test func whatCannotBeJudgedSaysSo() {
        let still = film { $0.show(Self.green, at: 0 * $1) }.picturesMoveOn()
        #expect(!still.passed && still.detections.isEmpty && still.text.contains("nothing on screen changed"), "\(still.text)")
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
