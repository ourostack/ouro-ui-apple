/// A field on screen as ``FeelTyping`` read it. `words` never go in a report.
public struct FeelTypingField: Equatable, Sendable {
    public var words: String
    public var hasCaret: Bool

    public init(words: String, hasCaret: Bool) {
        self.words = words
        self.hasCaret = hasCaret
    }
}

/// What ``FeelTyping`` read around one change of the window's shape.
public struct FeelTypingRead: Sendable {
    /// What changed the shape, as a phrase that starts a sentence: "opening the Duo".
    public var change: String
    /// The words in the field before, and how many characters in the caret was (nil when that wasn't found out).
    public var before: String
    public var caret: Int?
    public var quit: Bool
    public var shapeChanged: Bool
    /// The fields after: the one named, or every one on screen.
    public var fields: [FeelTypingField]
    /// The character typed after the change, and the words in the field with the caret then.
    public var typed: Character?
    public var after: String?
    /// Whether iOS sent the keys to the app; nil when nobody asked.
    public var appHasKeys: Bool?

    public init(change: String, before: String, caret: Int? = nil, quit: Bool = false, shapeChanged: Bool = true,
                fields: [FeelTypingField] = [], typed: Character? = nil, after: String? = nil, appHasKeys: Bool? = nil) {
        self.change = change
        self.before = before
        self.caret = caret
        self.quit = quit
        self.shapeChanged = shapeChanged
        self.fields = fields
        self.typed = typed
        self.after = after
        self.appHasKeys = appHasKeys
    }
}

/// What you're typing survives a new shape, under your place is yours: open, shut or turn the device in the middle of a
/// word and the app is still running, with your words, and the caret where it was.
///
/// From Spoonjoy, 2026-12-28 (ouro-ui-apple#694): opening an iPhone Duo with the caret in Search quit the app, and every
/// check passed, since none changed the shape while somebody was typing.
public enum FeelTyping {
    /// A character that isn't in `words`, so that where it lands can only be read one way. Digits first: any keyboard has
    /// them, and iOS never corrects them.
    public static func character(notIn words: String) -> Character? { "1357902468abcdefghijklmnopqrstuvwxyz".first { !words.contains($0) } }

    /// How many characters into `before` the caret was when `typed` turned it into `after`; nil when that isn't all that changed.
    public static func caret(before: String, after: String, typed: Character) -> Int? {
        let was = Array(before), now = Array(after)
        return now.indices.first { now[$0] == typed && Array(now[..<$0]) + Array(now[($0 + 1)...]) == was }
    }

    /// `problems` are what kept a change from being tried; `notes` don't decide it.
    public static func judge(_ reads: [FeelTypingRead], problems: [String] = [], notes: [String] = []) -> FeelResult {
        var findings = reads.flatMap(judge) + problems.map { FeelFinding.couldNotCheck($0) }
        if reads.isEmpty && problems.isEmpty { findings.append(.couldNotCheck("nothing changed the window's shape")) }
        findings += notes.map { FeelFinding.note($0) }
        return .judged(check: FeelCheck.typingSurvives.name,
                       passing: "the app kept running, with the words and the caret, through \(reads.count) new \(reads.count == 1 ? "shape" : "shapes")",
                       failing: { "\($0 == 1 ? "one thing" : "\($0) things") lost in the middle of typing" },
                       measures: ["shapes": Double(reads.count)], findings: findings)
    }

    private static func judge(_ read: FeelTypingRead) -> [FeelFinding] {
        let place = read.before.isEmpty ? "an empty field" : "a field with words in it"
        func found(_ what: String) -> FeelFinding { FeelFinding(what: "\(read.change) with the caret in \(place) \(what)") }
        func unknown(_ why: String) -> FeelFinding { .couldNotCheck("\(read.change) with the caret in \(place): \(why)") }
        let iOSKeptTheKeys = "iOS kept the keys from the app, which an app can't change (ouro-ui-apple#460)"

        if read.quit { return [found("made the app quit")] }
        guard read.shapeChanged else { return [unknown("the window kept its shape")] }
        var findings: [FeelFinding] = []
        let kept = read.fields.contains { $0.words == read.before }
        if !kept {
            findings.append(found(read.fields.isEmpty ? "took the field away"
                : read.before.isEmpty ? "put words in the field"
                : "lost the words: \(read.before.count) characters before, \(read.fields.first(where: \.hasCaret)?.words.count ?? read.fields[0].words.count) after"))
        }
        guard let holder = read.fields.first(where: \.hasCaret) else {
            // With no field there is nowhere for a caret, and that is said already.
            if read.fields.isEmpty { return findings }
            return findings + [read.appHasKeys == false ? unknown(iOSKeptTheKeys) : found("lost the caret: no field has it")]
        }
        guard holder.words == read.before else { return kept ? findings + [found("moved the caret to another field")] : findings }
        guard let caret = read.caret, let typed = read.typed, let after = read.after else { return findings }
        if after == read.before {
            findings.append(read.appHasKeys == false ? unknown(iOSKeptTheKeys)
                : read.appHasKeys == true ? found("left a caret that takes no typing")
                : unknown("what was typed next never reached the field; pass appHasKeys: to tell the app's doing from iOS's (ouro-ui-apple#460)"))
        } else if let now = Self.caret(before: read.before, after: after, typed: typed) {
            if now != caret { findings.append(found("moved the caret from \(caret) characters in to \(now), of \(read.before.count)")) }
        } else {
            findings.append(found("changed the words as typing went on: \(read.before.count) characters before, \(after.count) after one more"))
        }
        return findings
    }
}
