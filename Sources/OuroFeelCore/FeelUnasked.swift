import Foundation

/// What was open over the page in one look at an app nobody has touched.
public struct FeelUnaskedLook: Equatable, Sendable {
    /// Seconds since the first look.
    public var t: Double
    /// Sheets, covers, alerts, dialogs, popovers and iOS's own questions, each by its title or first words.
    public var popups: [String]
    /// Cards drawn in the page itself, over what scrolls, each by the button that puts it away.
    public var cards: [String]

    public init(t: Double, popups: [String] = [], cards: [String] = []) {
        (self.t, self.popups, self.cards) = (t, popups, cards)
    }
}

/// Nothing opens unasked, under your intent is the unit: until the person does something, nothing opens over their screen.
///
/// From the news sheet Poopalz showed at launch (Ari, 2026-12-25: "popups just answer a question nobody had asked yet").
/// The rule is core's `standard/hx/opens-when-asked.md`.
public enum FeelUnasked {
    public static func check(_ looks: [FeelUnaskedLook], ignoring: [String] = []) -> FeelResult {
        // A toast goes by itself; a card is still there at the end.
        let staying = Set(looks.last?.cards ?? [])
        var findings: [FeelFinding] = [], told = Set(ignoring)
        for look in looks {
            let seen = "with nothing tapped, seen \(FeelResult.number(FeelTargets.round1(look.t))) s into the watch"
            for name in look.popups where told.insert(name).inserted {
                findings.append(FeelFinding(what: "\"\(name)\" opened over the screen \(seen)"))
            }
            for name in look.cards where staying.contains(name) && told.insert(name).inserted {
                findings.append(FeelFinding(what: "a card floats over the page until somebody presses \"\(name)\", \(seen)"))
            }
        }
        let watched = (looks.last?.t ?? 0) - (looks.first?.t ?? 0)
        if looks.count < 2 { findings.append(.couldNotCheck("the app's screen could not be read twice")) }
        return FeelResult.judged(check: FeelCheck.nothingOpensUnasked.name,
                                 passing: "nothing opened by itself in \(FeelResult.number(FeelTargets.round1(watched))) s",
                                 failing: { "\($0) \($0 == 1 ? "thing" : "things") opened with nothing tapped" },
                                 measures: ["looks": Double(looks.count), "seconds": round3(watched)], findings: findings)
    }

    /// Nothing opened over a screen between two looks at it, `seconds` apart. What was open already is the screen being
    /// looked at. It goes by how many are open, worded or not: a sheet whose first words change, or that had none yet
    /// (nil), is the same sheet, and one with another sheet over it can lose its words while it stays open (#869). Only
    /// what has words is reported.
    public static func check(before: [String?], now: [String?], seconds: Double) -> FeelResult {
        let more = max(0, now.count - before.count)
        var new = now.compactMap { $0 }
        for case let name? in before { if let i = new.firstIndex(of: name) { new.remove(at: i) } }
        // With no new words, what opened says what was open already: the front ones are the new ones.
        let opened = new.isEmpty ? now.suffix(more).compactMap { $0 } : Array(new.suffix(more))
        return FeelResult.judged(check: FeelCheck.nothingOpensUnasked.name,
                                 passing: "no sheet, alert or question opened by itself while this screen was looked at",
                                 failing: { "\($0) \($0 == 1 ? "thing" : "things") opened with nothing tapped" },
                                 measures: ["looks": 2, "seconds": round3(seconds)],
                                 findings: opened.map { FeelFinding(what: "\"\($0)\" opened over the screen while it was looked at, with nothing tapped") })
    }

    /// Whether a button's name says it puts something away. English only.
    public static func putsAway(_ name: String) -> Bool {
        let words = name.lowercased().replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return ["close", "dismiss", "not now", "no thanks", "maybe later", "later", "got it", "skip", "×", "✕", "x"].contains(words)
    }
}
