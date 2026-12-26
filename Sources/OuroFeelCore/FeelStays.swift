import Foundation

/// A page stays until you close it, under your intent is the unit: picking an answer never closes the page it is on.
///
/// From Poopalz's "How was it?", which closed itself 0.7 s after one answer, with the other questions still on it (Ari,
/// 2026-12-26: "clicked my thing on the scale and whole thing got dismissed!"). The rule is `OA-05` in core's
/// `standard/hx/opens-when-asked.md`.
public enum FeelStays {
    /// One look at the page after the choice: seconds since the tap, and whether the rest of the page was still there.
    public struct Look: Equatable, Sendable {
        public var t: Double
        public var there: Bool

        public init(t: Double, there: Bool) { (self.t, self.there) = (t, there) }
    }

    /// `before` is whether the rest of the page was there before the tap: without it there was nothing to lose.
    public static func check(_ looks: [Look], choice: String, rest: String, before: Bool = true) -> FeelResult {
        var findings: [FeelFinding] = []
        if !before {
            findings.append(.couldNotCheck("\"\(rest)\" was not on the page before \"\(choice)\" was tapped"))
        } else if looks.count < 2 {
            findings.append(.couldNotCheck("the page could not be read twice after \"\(choice)\" was tapped"))
        } else if looks.last?.there == false {
            // A page that redraws can be missing from one look; one that closed is missing from every look after it.
            let gone = looks[(looks.lastIndex(where: \.there).map { $0 + 1 } ?? 0)].t
            findings.append(FeelFinding(what: "picking \"\(choice)\" closed the page: \"\(rest)\" was gone \(FeelResult.number(FeelTargets.round1(gone))) s after the tap"))
        }
        let watched = looks.last?.t ?? 0
        return FeelResult.judged(check: FeelCheck.pageStaysOpen.name,
                                 passing: "the page was still open \(FeelResult.number(FeelTargets.round1(watched))) s after \"\(choice)\" was picked",
                                 failing: { _ in "the page went away with nobody closing it" },
                                 measures: ["looks": Double(looks.count), "seconds": round3(watched)], findings: findings)
    }
}
