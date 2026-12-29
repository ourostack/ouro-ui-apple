import Foundation

/// One part of the status area (the clock, the battery) in one picture of the screen: how light its ink and what is
/// painted behind it are, as relative luminance from 0 to 1.
public struct FeelStatusLook: Equatable, Sendable {
    public var t: Double
    public var part: String
    public var ink: Double
    public var paper: Double
    public var moving: Bool

    public init(t: Double, part: String, ink: Double, paper: Double, moving: Bool) {
        self.t = t
        self.part = part
        self.ink = ink
        self.paper = paper
        self.moving = moving
    }

    /// Reads a part from the pixels in its frame, as red, green, blue and one more byte each: the paper is the middle
    /// pixel by lightness, the ink the lightest or darkest hundredth, whichever stands out more. Nil with no pixels.
    public init?(t: Double, part: String, rgba: [UInt8], moving: Bool) {
        let light = stride(from: 0, to: rgba.count - 3, by: 4).map { Self.luminance(rgba[$0], rgba[$0 + 1], rgba[$0 + 2]) }.sorted()
        guard !light.isEmpty else { return nil }
        let paper = light[light.count / 2], dark = light[light.count / 100], pale = light[light.count - 1 - light.count / 100]
        let ink = Self.contrast(dark, paper) > Self.contrast(pale, paper) ? dark : pale
        self.init(t: t, part: part, ink: ink, paper: paper, moving: moving)
    }

    /// The top half of the battery's ring in a square picture centred on the symbol inside it, `width` pixels across and
    /// ``ringReach`` points to each side: the ring and what is behind it, without the symbol or the signal dots below. So a
    /// white symbol never hides a black ring.
    public static func ring(in rgba: [UInt8], width: Int) -> [UInt8] {
        guard width > 0, rgba.count >= width * 4 else { return [] }
        let height = rgba.count / 4 / width, middle = (x: Double(width) / 2, y: Double(height) / 2)
        return (0..<height * width).filter { i in
            let x = Double(i % width) + 0.5 - middle.x, y = Double(i / width) + 0.5 - middle.y
            let away = (x * x + y * y).squareRoot() / middle.x
            return y < 0 && (0.5...1).contains(away)
        }.flatMap { rgba[$0 * 4..<$0 * 4 + 4] }
    }

    /// Past the ring, 17 to 20.5 points from its middle on the iPhone Duo's cover, and short of the clock above it.
    public static let ringReach = 24.0

    public var contrast: Double { Self.contrast(ink, paper) }

    static func contrast(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }

    static func luminance(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> Double {
        func linear(_ v: UInt8) -> Double {
            let s = Double(v) / 255
            return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }
}

/// The clock and battery stay readable on what the app paints behind them, at rest and while the page scrolls. From
/// Ari's recording of a clock that went black on Poopalz's brown and back (2026-12-24).
public enum FeelStatus {
    /// WCAG 1.4.11's least contrast for a graphic.
    public static let minimum = 3.0

    /// One low look between two readable ones while the page moves is iOS fading from one colour to the other. Two in a
    /// row, or one at rest, is a clock a person can't read. `scrolled` says a list was dragged: with no look taken
    /// meanwhile, that is "could not check".
    public static func check(_ looks: [FeelStatusLook], scrolled: Bool = false, minimum: Double = minimum) -> FeelResult {
        var findings: [FeelFinding] = []
        for part in Set(looks.map(\.part)).sorted() {
            let seen = looks.filter { $0.part == part }
            let low = seen.indices.filter { i in
                seen[i].contrast < minimum && (!seen[i].moving || i + 1 == seen.count || seen[i + 1].contrast < minimum || (i > 0 && seen[i - 1].contrast < minimum))
            }.map { seen[$0] }
            guard let worst = low.min(by: { $0.contrast < $1.contrast }) else { continue }
            let when = low.contains(where: \.moving) ? (low.contains { !$0.moving } ? "while scrolling and at rest" : "while scrolling") : "at rest"
            findings.append(FeelFinding(what: "\(part) read at \(String(format: "%.1f", worst.contrast)):1 \(when), in \(low.count) of \(seen.count) looks"))
        }
        if looks.isEmpty {
            findings = [.couldNotCheck("no clock or battery could be read from the screen")]
        } else if scrolled, !looks.contains(where: \.moving) {
            findings.append(.couldNotCheck("no picture was taken while the page moved"))
        }
        return FeelResult.judged(check: FeelCheck.clockStaysReadable.name, passing: "the clock and battery read at \(FeelResult.number(minimum)):1 or more in every look",
                                 failing: { "\($0) \($0 == 1 ? "part of the status area is" : "parts of the status area are") too faint to read" },
                                 measures: looks.map(\.contrast).min().map { ["lowest contrast": $0, "looks": Double(looks.count)] } ?? [:],
                                 findings: findings)
    }
}
