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
    /// first words, nil for one with no words. What was open already is the screen being looked at. It goes by how many
    /// are open. A sheet's words can change, and go while something covers it, so words alone don't always say which one
    /// is new: it names them only when nothing else in the second look could be.
    public static func check(before: [String?], now: [String?], seconds: Double) -> FeelResult {
        let more = max(0, now.count - before.count)
        var fresh = now
        for words in before { if let i = fresh.firstIndex(of: words) { fresh.remove(at: i) } }
        let certain = fresh.count == more && !now.contains(nil)
        return judged(opened: certain ? fresh.map { "\"\($0 ?? "")\"" } : Array(repeating: "something", count: more), seconds: seconds)
    }

    /// The same, for what ``FeelLayers`` read. Things open in front of each other, so the first of each reading is the same
    /// one, and so on up: its words can change, and go while something covers it (#869). It is another one only when both
    /// readings know its kind and they differ. A sheet that takes another sheet's place reads as the first one with new
    /// words, so a pass doesn't say none opened.
    package static func check(before: [FeelOpen], now: [FeelOpen], seconds: Double) -> FeelResult {
        let was = before.filter { $0.kind != .question }, layers = now.filter { $0.kind != .question }
        var opened = layers.enumerated().filter { i, open in
            guard i < was.count else { return true }
            guard let old = was[i].kind, let kind = open.kind else { return false }
            return old != kind
        }.map(\.element.title)
        // iOS promises no order for its questions, and their words stay.
        var questions = now.filter { $0.kind == .question }.map(\.title)
        for open in before where open.kind == .question { if let i = questions.firstIndex(of: open.title) { questions.remove(at: i) } }
        opened += questions
        return judged(opened: opened.map { $0.map { "\"\($0)\"" } ?? "something with no words yet" }, seconds: seconds)
    }

    private static func judged(opened: [String], seconds: Double) -> FeelResult {
        FeelResult.judged(check: FeelCheck.nothingOpensUnasked.name,
                          passing: "nothing more was open over this screen after it was looked at than before",
                          failing: { "\($0) \($0 == 1 ? "thing" : "things") opened with nothing tapped" },
                          measures: ["looks": 2, "seconds": round3(seconds)],
                          findings: opened.map { FeelFinding(what: "\($0) opened over the screen while it was looked at, with nothing tapped") })
    }

    /// Whether a button's name says it puts something away. English only.
    public static func putsAway(_ name: String) -> Bool {
        let words = name.lowercased().replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return ["close", "dismiss", "not now", "no thanks", "maybe later", "later", "got it", "skip", "×", "✕", "x"].contains(words)
    }
}
