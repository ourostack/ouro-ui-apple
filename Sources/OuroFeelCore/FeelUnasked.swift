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

    /// Nothing opened over a screen between two looks at it, `seconds` apart: each thing open over it by its title or
    /// first words, nil for one with no words yet, the front one last.
    public static func check(before: [String?], now: [String?], seconds: Double) -> FeelResult {
        check(before: before.map { FeelOpen(.sheet, $0) }, now: now.map { FeelOpen(.sheet, $0) }, seconds: seconds)
    }

    /// What was open already is the screen being looked at. It goes by how many of each kind are open: a sheet whose first
    /// words change is the same sheet, and one with another sheet over it can lose its words while it stays open (#869).
    /// A sheet that another sheet replaces reads as the first one with new words, so a pass doesn't say none opened.
    package static func check(before: [FeelOpen], now: [FeelOpen], seconds: Double) -> FeelResult {
        let opened = FeelOpen.Kind.allCases.flatMap { kind -> ArraySlice<FeelOpen> in
            let was = before.filter { $0.kind == kind }
            var new = now.filter { $0.kind == kind }
            let more = max(0, new.count - was.count)
            // iOS lists its questions in no order it promises, and their words stay. Anything else opens in front.
            if kind == .question { for open in was { if let i = new.firstIndex(of: open) { new.remove(at: i) } } }
            return new.suffix(more)
        }
        return FeelResult.judged(check: FeelCheck.nothingOpensUnasked.name,
                                 passing: "nothing more was open over this screen after it was looked at than before",
                                 failing: { "\($0) \($0 == 1 ? "thing" : "things") opened with nothing tapped" },
                                 measures: ["looks": 2, "seconds": round3(seconds)],
                                 findings: opened.map { open in
                                     let what = open.title.map { "\"\($0)\"" } ?? "something with no words yet"
                                     return FeelFinding(what: "\(what) opened over the screen while it was looked at, with nothing tapped")
                                 })
    }

    /// Whether a button's name says it puts something away. English only.
    public static func putsAway(_ name: String) -> Bool {
        let words = name.lowercased().replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return ["close", "dismiss", "not now", "no thanks", "maybe later", "later", "got it", "skip", "×", "✕", "x"].contains(words)
    }
}
