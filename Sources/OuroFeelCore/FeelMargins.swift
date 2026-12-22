public import CoreGraphics

/// Words keep a margin from the screen's sides, under the content is the canvas: no line of text on screen starts or
/// ends closer to the window's side than ``minimum``.
///
/// The web's half is Ouro check's `edge-gutter`, from a page of Ari's that shipped with its words against the edge of
/// the phone (2026-12-22, ouro-ui#6922). The rule and its numbers are core's decision record, 2026-12-22, page margins.
public enum FeelMargins {
    /// The margin `edge-gutter` holds words to, and Material's on the smallest screens: 16 points.
    public static let minimum: CGFloat = 16
    /// Windows wider than this are not judged, as on web: a wide window's edge is a column's, not a hand's.
    public static let maximumWidth: CGFloat = 1024

    public static func check(_ words: [FeelElement], window: CGRect, minimum: CGFloat = minimum, pose: String) -> FeelResult {
        let shown = words.filter { !$0.scrollsHorizontally && FeelCover.visible($0.frame, in: window) }
        var findings: [FeelFinding] = []
        for w in shown where window.width <= maximumWidth {
            let sides = [("left", w.frame.minX - window.minX), ("right", window.maxX - w.frame.maxX)]
                .filter { $0.1 < minimum - FeelLayout.tolerance }
                .map { "\(FeelResult.number(FeelTargets.round1($0.1))) pt from the \($0.0) side" }
            if sides.isEmpty { continue }
            findings.append(FeelFinding(what: "\(w.type) \"\(w.key)\" is \(sides.joined(separator: " and ")), under the "
                + "\(FeelResult.number(minimum)) pt margin, in \(pose)", inferred: true))
        }
        if shown.isEmpty { findings.append(.couldNotCheck("no words were on screen in \(pose)")) }
        if window.width > maximumWidth { findings.append(.note("the window is wider than \(FeelResult.number(maximumWidth)) pt in \(pose), so its margins were not judged")) }
        return FeelResult.judged(check: FeelCheck.wordsKeepMargin.name,
                                 passing: "all \(shown.count) pieces of text keep a \(FeelResult.number(minimum)) pt margin in \(pose)",
                                 failing: { "\($0 == 1 ? "1 piece of text is" : "\($0) pieces of text are") too close to a side in \(pose)" },
                                 measures: ["words": Double(shown.count)], findings: findings)
    }

    /// Several poses as one result: it passes only if every pose does.
    public static func combine(_ results: [FeelResult]) -> FeelResult {
        guard results.count > 1 else { return results.first ?? check([], window: .zero, pose: "no pose") }
        let failed = results.filter { !$0.passed }.count
        return FeelResult.judged(check: FeelCheck.wordsKeepMargin.name,
                                 passing: "words keep their margin in \(results.count) poses",
                                 failing: { _ in "words too close to a side in \(failed) of \(results.count) poses" },
                                 measures: ["poses": Double(results.count)],
                                 findings: results.flatMap(\.findings), environment: results.first?.environment)
    }
}
