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

        /// VoiceOver reads a row as one button, "Studio, Up", so a row is judged by its parts.
        var parts: [String] { words.components(separatedBy: CharacterSet(charactersIn: ",\n")).map(FeelKnown.plain).filter { !$0.isEmpty } }
    }

    /// - Parameters:
    ///   - before: what was on screen with the answers held back; nil when it couldn't be read.
    ///   - after: everything the page still reads out once they were in; nil when it couldn't be read. A lazy list leaves out
    ///     rows far out of view, so a row the answers pushed that far reads as gone.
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
            let ignored = Set(ignoring.map(plain)), was = Set(first.map { plain($0.words) })
            // A row said just as it was is that row still, so it is no match for another that changed.
            let changed = then.filter { !was.contains(plain($0.words)) }.map(\.parts), alone = Set(changed.filter { $0.count == 1 }.flatMap { $0 })
            func times(_ part: String, _ lines: [Line]) -> Int { lines.filter { $0.parts.contains(part) }.count }
            var told: Set<String> = []
            for line in first where told.insert(plain(line.words)).inserted && !ignored.contains(plain(line.words)) {
                judged += 1
                let words = plain(line.words), parts = line.parts
                let said = first.filter { plain($0.words) == words }.count, still = then.filter { plain($0.words) == words }.count
                let gone: [String]
                if still >= said {
                    gone = []
                } else if parts.count > 1, let row = sameRow(as: parts, in: changed) {
                    gone = parts.filter { !row.contains($0) && !alone.contains($0) }
                } else {
                    // Counted in rows too, so a name that moved into its row is still there.
                    gone = parts.filter { times($0, then) < times($0, first) }
                }
                if carriesItsTime(line.words) || !line.isControl && (isWaiting(line.words) || trailsOff(line.words)) { continue }
                if gone.allSatisfy({ isWaiting($0) || ignored.contains($0) }) { continue }
                let what = line.isControl ? "the button \"\(line.words.prefix(120))\"" : "\"\(line.words.prefix(120))\""
                let went = said > 1 ? "there \(said) times before any answer came and fewer after" : "on screen before any answer came and gone after it"
                findings.append(FeelFinding(what: "\(what) was \(went), on \(when)"))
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

    /// The row that shares the most with this one, its name first of all.
    private static func sameRow(as parts: [String], in rows: [[String]]) -> [String]? {
        func shared(_ row: [String]) -> Int { parts.filter(row.contains).count * 2 + (row.first == parts.first ? 1 : 0) }
        return rows.filter { shared($0) > 0 }.max { shared($0) < shared($1) }
    }

    static func plain(_ words: String) -> String {
        words.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Whether words say the app is still finding out. English only.
    public static func isWaiting(_ words: String) -> Bool {
        words.range(of: #"^\W*(still |now )?(loading|connecting|reconnecting|checking|looking|finding|searching|fetching|getting|opening|starting|updating|refreshing|syncing|waiting|one moment|please wait|hang on)\b"#,
                    options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Whether words trail off, as a loading line in an app's own voice does ("The shelf is dusting itself off…"), in any
    /// language. Not for a control, where "Open…" says that more is asked next.
    static func trailsOff(_ words: String) -> Bool {
        let end = words.trimmingCharacters(in: .whitespacesAndNewlines)
        return end.hasSuffix("…") || end.hasSuffix("...")
    }

    /// Whether words say when they were true, such as "Last heard from it 5 minutes ago". English only.
    public static func carriesItsTime(_ words: String) -> Bool {
        words.range(of: #"\b(ago|just now|yesterday|as of|last (known|heard|seen|checked|updated|synced|looked))\b|\b(today|updated|since) at \d"#,
                    options: [.regularExpression, .caseInsensitive]) != nil
    }
}
