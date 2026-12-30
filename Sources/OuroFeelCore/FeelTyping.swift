/// A field on screen as ``FeelTyping`` read it. `words` never go in a report.
public struct FeelTypingField: Equatable, Sendable {
    public var words: String
    public var hasCaret: Bool

    public init(words: String, hasCaret: Bool) {
        self.words = words
        self.hasCaret = hasCaret
    }
}

/// Who iOS sent the keys to after a change of shape: the app, or iOS itself (ouro-ui-apple#460).
public enum FeelTypingKeys: Sendable {
    case notAsked, app, iOS, unknown

    /// Whether iOS kept the keys, or nobody could tell who has them.
    package var mayBeWithIOS: Bool { self == .iOS || self == .unknown }

    package init(asking appHasKeys: (() -> Bool?)?) {
        guard let appHasKeys else { self = .notAsked; return }
        self = appHasKeys().map { $0 ? .app : .iOS } ?? .unknown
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
    /// Whether the caret is in another field than before.
    public var inAnotherField: Bool
    /// The character typed after the change, and the words in the field with the caret then, nil when none has it.
    public var typed: Character?
    public var after: String?
    public var keys: FeelTypingKeys

    public init(change: String, before: String, caret: Int? = nil, quit: Bool = false, shapeChanged: Bool = true,
                fields: [FeelTypingField] = [], inAnotherField: Bool = false, typed: Character? = nil, after: String? = nil,
                keys: FeelTypingKeys = .notAsked) {
        self.change = change
        self.before = before
        self.caret = caret
        self.quit = quit
        self.shapeChanged = shapeChanged
        self.fields = fields
        self.inAnotherField = inAnotherField
        self.typed = typed
        self.after = after
        self.keys = keys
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

    private static let iOSKeptTheKeys = "iOS kept the keys from the app, which an app can't change (ouro-ui-apple#460)"

    /// The problem when the field never showed the first text typed in it. The changes tried with the field empty come before
    /// that text, so iOS may have kept its keys too (ouro-ui-apple#797). Words that changed at all did get keys, so what became
    /// of them is the app's doing.
    package static func neverShowed(before: String?, after: String?, appHasKeys: (() -> Bool?)?) -> String {
        let changed = before != nil && after != nil && after != before
        let keys = changed ? .app : FeelTypingKeys(asking: appHasKeys)
        let what = "the field never showed what was typed in it, so what it keeps can't be read"
        return switch keys {
        case .iOS: "\(what): \(iOSKeptTheKeys)"
        case .unknown: "\(what), and who had the keys couldn't be read either (ouro-ui-apple#460)"
        case .app, .notAsked: what
        }
    }

    /// `problems` are what kept a change from being tried.
    public static func judge(_ reads: [FeelTypingRead], problems: [String] = []) -> FeelResult {
        var findings = reads.flatMap(judge) + problems.map { FeelFinding.couldNotCheck($0) }
        if reads.isEmpty && problems.isEmpty { findings.append(.couldNotCheck("nothing changed the window's shape")) }
        let atTheEnd = reads.contains { !$0.before.isEmpty && $0.caret == $0.before.count }
        if atTheEnd { findings.append(.note("the caret was at the end of the words, so one put back at the end would not show")) }
        return .judged(check: FeelCheck.typingSurvives.name,
                       passing: "the app kept running, with the words and the caret\(atTheEnd ? " at their end" : ""), through \(reads.count) new \(reads.count == 1 ? "shape" : "shapes")",
                       failing: { "\($0 == 1 ? "one thing" : "\($0) things") lost in the middle of typing" },
                       measures: ["shapes": Double(reads.count)], findings: findings)
    }

    private static func judge(_ read: FeelTypingRead) -> [FeelFinding] {
        let place = read.before.isEmpty ? "an empty field" : "a field with words in it"
        func found(_ what: String) -> FeelFinding { FeelFinding(what: "\(read.change) with the caret in \(place) \(what)") }
        func unknown(_ why: String) -> FeelFinding { .couldNotCheck("\(read.change) with the caret in \(place): \(why)") }
        // A caret or a letter that went missing is the app's doing only when iOS sent the app the keys.
        func missing(_ what: String) -> FeelFinding {
            switch read.keys {
            case .app: found(what)
            case .iOS: unknown(iOSKeptTheKeys)
            case .unknown: unknown("it \(what), and whether iOS kept the keys for itself couldn't be read (ouro-ui-apple#460)")
            case .notAsked: found(what + "; if this was a fold, pass appHasKeys: to tell the app's doing from iOS's (ouro-ui-apple#460)")
            }
        }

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
            return findings + [missing("lost the caret")]
        }
        if read.inAnotherField { return findings + [found("moved the caret to another field")] }
        guard holder.words == read.before else { return kept ? findings + [found("moved the caret to another field")] : findings }
        // A caret whose place isn't known can still be judged by whether it takes typing.
        guard let typed = read.typed, read.caret != nil || read.after != nil else { return findings }
        guard let after = read.after else { return findings + [missing("lost the caret as typing went on")] }
        if after == read.before {
            findings.append(missing("left a caret that takes no typing"))
        } else if let now = Self.caret(before: read.before, after: after, typed: typed) {
            if let caret = read.caret, now != caret { findings.append(found("moved the caret from \(caret) characters in to \(now), of \(read.before.count)")) }
        } else {
            findings.append(found("changed the words as typing went on: \(read.before.count) characters before, \(after.count) after one more"))
        }
        return findings
    }
}
