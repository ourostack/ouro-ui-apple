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
        /// Whether a person could see it, and not only VoiceOver reach it further down.
        public var onScreen: Bool
        /// What it is set to, as a person would say it: "on", "50%", ``selected``. nil when it has no value.
        public var value: String?
        /// Whether a control can be used now, and isn't dimmed.
        public var isEnabled: Bool

        public init(_ words: String, isControl: Bool = false, onScreen: Bool = true) {
            self.init(words, isControl: isControl, onScreen: onScreen, value: nil, isEnabled: true)
        }

        public init(_ words: String, isControl: Bool = false, onScreen: Bool = true, value: String?, isEnabled: Bool) {
            (self.words, self.isControl, self.onScreen, self.value, self.isEnabled) = (words, isControl, onScreen, value, isEnabled)
        }

        /// The value of one choice of several. Only the one that was picked is judged: the other changes with it.
        public static let selected = "selected", notSelected = "not selected"

        /// VoiceOver reads a row as one button, "Studio, Up", so a row is judged by its parts.
        var parts: [String] { words.components(separatedBy: CharacterSet(charactersIn: ",\n")).map(FeelKnown.plain).filter { !$0.isEmpty } }
    }

    /// - Parameters:
    ///   - before: everything the page read out with the answers held back; nil when it couldn't be read. What was on screen
    ///     is judged, and the rest only counted, so the same words further down hide no guess.
    ///   - after: everything the page still reads out once they were in; nil when it couldn't be read. A lazy list leaves out
    ///     rows far out of view, so a row the answers pushed that far reads as gone.
    ///   - answered: whether the answers came.
    ///   - when: what the app had to go on, as a finding says it.
    public static func check(before: [Line]?, after: [Line]?, answered: Bool, when: String, ignoring: [String] = []) -> FeelResult {
        var findings: [FeelFinding] = []
        let all = before ?? [], first = all.filter(\.onScreen), then = after ?? []
        if first.isEmpty { findings.append(.couldNotCheck("nothing could be read on screen before the answers, on \(when)")) }
        if !answered {
            findings.append(.couldNotCheck("the answers never came, on \(when)"))
        } else if then.isEmpty {
            findings.append(.couldNotCheck("nothing could be read on screen after the answers, on \(when)"))
        }
        var judged = 0
        if answered, !first.isEmpty, !then.isEmpty {
            let ignored = Set(ignoring.map(plain)), was = Set(all.map { plain($0.words) })
            // A row said just as it was is that row still, so it is no match for another that changed.
            let changed = then.filter { !was.contains(plain($0.words)) }.map(\.parts), alone = Set(changed.filter { $0.count == 1 }.flatMap { $0 })
            func times(_ part: String, _ lines: [Line]) -> Int { lines.filter { $0.parts.contains(part) }.count }
            var told: Set<String> = []
            for line in first where told.insert(plain(line.words)).inserted && !ignored.contains(plain(line.words)) {
                judged += 1
                let words = plain(line.words), parts = line.parts
                let said = all.filter { plain($0.words) == words }.count, still = then.filter { plain($0.words) == words }.count
                let gone: [String]
                if still >= said {
                    gone = []
                } else if parts.count > 1, let row = sameRow(as: parts, in: changed) {
                    gone = parts.filter { !row.contains($0) && !alone.contains($0) }
                } else {
                    // Counted in rows too, so a name that moved into its row is still there.
                    gone = parts.filter { times($0, then) < times($0, all) }
                }
                if carriesItsTime(line.words) || !line.isControl && (isWaiting(line.words) || trailsOff(line.words)) { continue }
                if gone.allSatisfy({ isWaiting($0) || ignored.contains($0) }) { continue }
                let what = line.isControl ? "the button \"\(line.words.prefix(120))\"" : "\"\(line.words.prefix(120))\""
                let went = said > 1 ? "there \(said) times before any answer came and fewer after" : "on screen before any answer came and gone after it"
                findings.append(FeelFinding(what: "\(what) was \(went), on \(when)"))
            }
            findings += turned(from: all, to: then, ignoring: ignored).map { FeelFinding(what: "\($0), on \(when)") }
            func state(_ lines: [Line]) -> Set<String> { Set(lines.map { "\(plain($0.words))\n\($0.value ?? "")\n\($0.isEnabled)" }) }
            if state(all) == state(then) {
                findings.append(.note("the answers changed nothing on screen, so make sure they were held back, on \(when)"))
            }
        }
        return FeelResult.judged(check: FeelCheck.saysOnlyWhatItKnows.name,
                                 passing: "all \(judged) things it said before the answers still held after them, on \(when)",
                                 failing: { "\($0) \($0 == 1 ? "thing" : "things") it said before it could know \($0 == 1 ? "was" : "were") taken back once the answers came" },
                                 measures: ["said": Double(judged)], findings: findings)
    }

    /// What kept its name and changed what it is set to, or was dimmed and works now with nothing saying why it was.
    private static func turned(from all: [Line], to then: [Line], ignoring ignored: Set<String>) -> [String] {
        let findingOut = all.contains { $0.onScreen && ($0.parts.contains(where: isWaiting) || !$0.isControl && trailsOff($0.words)) }
        let choice = [Line.selected, Line.notSelected]
        var seen: [String: Int] = [:], found: [String] = []
        for line in all {
            // A heading can share a switch's name, so each is matched with its own kind.
            func alike(_ lines: [Line], _ matches: (Line) -> Bool) -> [Line] { lines.filter { $0.isControl == line.isControl && matches($0) } }
            let words = plain(line.words), key = "\(line.isControl) \(words)", at = seen[key, default: 0]
            seen[key] = at + 1
            guard line.isControl || line.value != nil, line.onScreen, let name = line.parts.first, !ignored.contains(words), !ignored.contains(name) else { continue }
            let before = alike(all) { plain($0.words) == words }, same = alike(then) { plain($0.words) == words }
            let namesakes = alike(then) { $0.parts.first == name }
            let now: Line
            if same.count == before.count {
                now = same[at]
            } else if same.isEmpty, alike(all, { $0.parts.first == name }).count == 1, namesakes.count == 1, let only = namesakes.first {
                // The rest of its words changed: "Notifications, Checking…".
                now = only
            } else { continue }
            if let was = line.value, let value = now.value, plain(was) != plain(value) {
                // A picked tab that gains a badge is still picked.
                if was == Line.notSelected || choice.contains(was) != choice.contains(value) || isWaiting(was) || carriesItsTime(was) { continue }
                found.append("\"\(line.words.prefix(120))\" said \(was) before any answer came, and \(value) after")
            } else if line.isControl, !line.isEnabled, now.isEnabled, !findingOut {
                found.append("\"\(line.words.prefix(120))\" was dimmed before any answer came and works after it, with nothing on screen saying the app was still finding out")
            }
        }
        return found
    }

    /// The row that shares the most with this one, its name first of all.
    private static func sameRow(as parts: [String], in rows: [[String]]) -> [String]? {
        func shared(_ row: [String]) -> Int { parts.filter(row.contains).count * 2 + (row.first == parts.first ? 1 : 0) }
        return rows.filter { shared($0) > 0 }.max { shared($0) < shared($1) }
    }

    static func plain(_ words: String) -> String {
        words.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Whether words say the app is still finding out, and nothing that an answer could take back: "Connecting isn't
    /// allowed" is a "no". English only.
    public static func isWaiting(_ words: String) -> Bool {
        !saysNo(words) && words.range(of: #"^\W*(still |now )?(loading|connecting|reconnecting|checking|looking|finding|searching|fetching|getting(?! started)|opening(?! hours)|starting|updating|refreshing|syncing|waiting|one moment|please wait|hang on)\b"#,
                    options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Whether words trail off, as a loading line in an app's own voice does ("The shelf is dusting itself off…"), in any
    /// language, unless they say "no" in English ("No Macs yet…"). Not for a control, where "Open…" says that more is asked next.
    static func trailsOff(_ words: String) -> Bool {
        let end = words.trimmingCharacters(in: .whitespacesAndNewlines)
        return !saysNo(words) && (end.hasSuffix("…") || end.hasSuffix("..."))
    }

    /// Whether words refuse, or say there is nothing. English only.
    static func saysNo(_ words: String) -> Bool {
        words.range(of: #"\b(no|not|none|nothing|nobody|never|cannot|failed|denied|unavailable)\b|n['’]t\b"#,
                    options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Whether words say when they were true, such as "Last heard from it 5 minutes ago". English only.
    public static func carriesItsTime(_ words: String) -> Bool {
        let time = #"\b(ago|just now|yesterday|as of|last (known|heard|seen|checked|updated|sync|synced|looked))\b|\b(today|updated|since) at \d|\b(updated|checked|synced|seen|since|at) \d{1,2}[:.]\d{2}\b"#
        func says(_ pattern: String) -> Bool { words.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        return says(time) && !says(#"\b(never|nobody|no one)\b"#)
    }
}
