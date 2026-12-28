import Foundation

/// An app says only what it knows, under the content is the canvas: nothing it says while it waits for an answer turns out
/// to be a guess once the answer is in.
///
/// From Housesitter, which told a Mac's owner that only its owner could see its screen until the Mac answered (2026-12-27,
/// ouro-ui-apple#666). The web's near relative is Ouro check's `first-paint-swap`, which judges controls in a page's first
/// frames.
public enum FeelKnown {
    /// Words on the screen, or what a control is called.
    public struct Line: Equatable, Sendable {
        public var words: String
        public var isControl: Bool

        public init(_ words: String, isControl: Bool = false) { (self.words, self.isControl) = (words, isControl) }

        /// VoiceOver reads a row as one button, "Studio, Up", so a button is judged by its parts.
        var parts: [String] { words.components(separatedBy: CharacterSet(charactersIn: ",\n")).map(FeelKnown.plain).filter { !$0.isEmpty } }
    }

    /// - Parameters:
    ///   - before: what was on screen with the answers held back; nil when it couldn't be read.
    ///   - after: everything on the page once they were in, scrolled out of view included; nil when it couldn't be read.
    ///   - answered: whether the answers came.
    ///   - when: what the app had to go on, as a finding says it.
    public static func check(before: [Line]?, after: [Line]?, answered: Bool, when: String, ignoring: [String] = []) -> FeelResult {
        var findings: [FeelFinding] = []
        let first = before ?? [], then = after ?? []
        if first.isEmpty { findings.append(.couldNotCheck("nothing could be read on screen before the answers, on \(when)")) }
        if !answered {
            findings.append(.couldNotCheck("the answers never came, on \(when)"))
        } else if then.isEmpty {
            findings.append(.couldNotCheck("nothing could be read on screen after the answers, on \(when)"))
        }
        var judged = 0
        if answered, !first.isEmpty, !then.isEmpty {
            let still = Set(then.flatMap { [plain($0.words)] + $0.parts }), ignored = Set(ignoring.map(plain))
            var told: Set<String> = []
            for line in first where told.insert(plain(line.words)).inserted && !ignored.contains(plain(line.words)) {
                judged += 1
                let gone = still.contains(plain(line.words)) ? [] : line.parts.filter { !still.contains($0) && !ignored.contains($0) }
                if gone.isEmpty || carriesItsTime(line.words) { continue }
                let guesses = line.isControl ? gone.filter { !isWaiting($0) } : isWaiting(line.words) ? [] : gone
                if guesses.isEmpty { continue }
                let what = line.isControl ? "the button \"\(line.words.prefix(120))\"" : "\"\(line.words.prefix(120))\""
                findings.append(FeelFinding(what: "\(what) was on screen before any answer came and gone after it, on \(when)"))
            }
            if Set(first.map { plain($0.words) }) == Set(then.map { plain($0.words) }) {
                findings.append(.note("the answers changed nothing on screen, so make sure they were held back, on \(when)"))
            }
        }
        return FeelResult.judged(check: FeelCheck.saysOnlyWhatItKnows.name,
                                 passing: "all \(judged) things it said before the answers still held after them, on \(when)",
                                 failing: { "\($0) \($0 == 1 ? "thing" : "things") it said before it could know \($0 == 1 ? "was" : "were") gone once the answers came" },
                                 measures: ["said": Double(judged)], findings: findings)
    }

    static func plain(_ words: String) -> String {
        words.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Whether words say the app is still finding out. English only.
    public static func isWaiting(_ words: String) -> Bool {
        words.range(of: #"^\W*(still |now )?(loading|connecting|reconnecting|checking|looking|finding|searching|fetching|getting|opening|starting|updating|refreshing|syncing|waiting|one moment|please wait|hang on)\b"#,
                    options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Whether words say when they were true, such as "Last heard from it 5 minutes ago". English only.
    public static func carriesItsTime(_ words: String) -> Bool {
        words.range(of: #"\b(ago|just now|yesterday|as of|last (known|heard|seen|checked|updated|synced|looked))\b|\b(today|updated|since) at \d"#,
                    options: [.regularExpression, .caseInsensitive]) != nil
    }
}
