public import CoreGraphics

/// The room between two pieces of a floating bar, and what the picture shows in it.
public struct FeelBarGap: Codable, Equatable, Sendable {
    public var left: String
    public var right: String
    public var frame: CGRect
    /// How many edges as sharp as a letter's the picture has there; nil when it could not be read.
    public var edges: Int?

    public init(left: String, right: String, frame: CGRect, edges: Int? = nil) {
        self.left = left
        self.right = right
        self.frame = frame
        self.edges = edges
    }
}

/// No loose letters in a bar, under the content is the canvas: words that scroll behind a bar never show in the gaps
/// between its pieces, where only bits of them are left.
///
/// From Anyhoo's reader, 2026-12-27 (ourostack/anyhoo#1475): its bar was three pieces of glass 10 points apart, and in
/// scroll mode a stray "d" of the book stood beside its Contents button.
public enum FeelBar {
    /// Pieces further apart than this are separate controls, not one bar (our judgement). Frames leave out the glass drawn
    /// round a control, so two pieces 10 points apart read as up to 30.
    public static let reach: CGFloat = 40
    /// How far apart two neighbouring points of the picture are, of 255, at a letter's edge. Glass and its shadow change
    /// more softly.
    public static let sharp = 48
    /// Fewer sharp edges than this is a speck, not a letter.
    public static let letter = 3

    /// The gaps between pieces that stand side by side, as tall as the taller of the two. Ones wider than `reach` are here
    /// too, so that `check` can say they weren't judged.
    public static func gaps(_ pieces: [FeelElement]) -> [FeelBarGap] {
        let row = pieces.filter { !$0.frame.isEmpty }.sorted { $0.frame.minX < $1.frame.minX }
        return row.compactMap { left in
            func shared(_ other: FeelElement) -> CGFloat { min(left.frame.maxY, other.frame.maxY) - max(left.frame.minY, other.frame.minY) }
            guard let right = row.first(where: { $0.frame.minX >= left.frame.maxX && shared($0) > 0 }) else { return nil }
            // In whole points inside the gap: rounded outward, it took in the edge of the piece beside it.
            let from = left.frame.maxX.rounded(.up), to = right.frame.minX.rounded(.down)
            guard to - from > 1 else { return nil }
            let top = min(left.frame.minY, right.frame.minY).rounded(.up), bottom = max(left.frame.maxY, right.frame.maxY).rounded(.down)
            return FeelBarGap(left: left.key, right: right.key, frame: CGRect(x: from, y: top, width: to - from, height: bottom - top))
        }
    }

    /// Sharp edges along each row of `gray`, a picture `width` points wide with one value a point.
    public static func edges(_ gray: [UInt8], width: Int) -> Int {
        guard width > 1 else { return 0 }
        return gray.indices.count { $0 % width > 0 && abs(Int(gray[$0]) - Int(gray[$0 - 1])) >= sharp }
    }

    /// A picture with nothing in it: the bar's own controls are drawn there, so one shade throughout is not a picture of
    /// the bar. On an open iPhone Duo it can be the dark front screen's.
    public static func blank(_ gray: [UInt8]) -> Bool {
        guard let least = gray.min(), let most = gray.max() else { return true }
        return Int(most) - Int(least) < sharp
    }

    /// `found` is how many of the `named` pieces were on screen.
    public static func check(_ gaps: [FeelBarGap], found: Int, named: Int) -> FeelResult {
        var findings: [FeelFinding] = []
        if found < named { findings.append(.couldNotCheck("\(found) of the \(named) pieces named were on screen")) }
        if gaps.isEmpty { findings.append(.couldNotCheck("no gap of 1 to \(Int(reach)) pt was found between two pieces side by side")) }
        for gap in gaps {
            let place = "between \"\(gap.left)\" and \"\(gap.right)\", at \(FeelLayout.describe(gap.frame))"
            guard gap.frame.width <= reach else {
                findings.append(.couldNotCheck("the room \(place), is wider than \(Int(reach)) pt, so the two are separate controls and not one bar"))
                continue
            }
            guard let edges = gap.edges else {
                findings.append(.couldNotCheck("the picture \(place), could not be read"))
                continue
            }
            // The picture says something is drawn there; that it is letters is inference.
            if edges >= letter { findings.append(FeelFinding(what: "bits of what is behind the bar show \(place)", inferred: true)) }
        }
        return FeelResult.judged(check: FeelCheck.noLooseLetters.name,
                                 passing: "nothing behind the bar shows between its pieces",
                                 failing: { "\($0) of \(gaps.count) gaps in the bar show bits of what is behind it" },
                                 measures: ["gaps": Double(gaps.count)], findings: findings)
    }
}
