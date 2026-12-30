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
        /// What it is set to or says beside its name, as a person would say it: "on", "50%", "3 new". nil when it has none.
        public var value: String?
        /// Whether it is the one picked, for something that can be picked.
        public var isPicked: Bool?
        /// Whether a control can be used now, and isn't dimmed.
        public var isEnabled: Bool

        public init(_ words: String, isControl: Bool = false, onScreen: Bool = true) {
            self.init(words, isControl: isControl, onScreen: onScreen, value: nil, isPicked: nil, isEnabled: true)
        }

        public init(_ words: String, isControl: Bool = false, onScreen: Bool = true, value: String?, isPicked: Bool?, isEnabled: Bool) {
            (self.words, self.isControl, self.onScreen, self.value, self.isPicked, self.isEnabled) = (words, isControl, onScreen, value, isPicked, isEnabled)
        }

        /// Whether everything but its words is the same.
        func hasState(of other: Line) -> Bool {
            FeelKnown.plain(value ?? "") == FeelKnown.plain(other.value ?? "") && isPicked == other.isPicked && isEnabled == other.isEnabled
        }

        /// VoiceOver reads a row as one button, "Studio, Up", so a row is judged by its parts.
        var parts: [String] { FeelKnown.parts(words) }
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
            let (reversed, unsure) = turned(from: all, to: then, ignoring: ignored)
            findings += reversed.map { FeelFinding(what: "\($0), on \(when)") }
            findings += unsure.map { .couldNotCheck("which \"\($0.prefix(120))\" is which after the answers, on \(when)") }
            func state(_ lines: [Line]) -> Set<String> { Set(lines.map { "\(plain($0.words))\n\($0.value ?? "")\n\($0.isPicked.map(String.init) ?? "")\n\($0.isEnabled)" }) }
            if state(all) == state(then) {
                findings.append(.note("the answers changed nothing on screen, so make sure they were held back, on \(when)"))
            }
        }
        return FeelResult.judged(check: FeelCheck.saysOnlyWhatItKnows.name,
                                 passing: "all \(judged) things it said before the answers still held after them, on \(when)",
                                 failing: { "\($0) \($0 == 1 ? "thing" : "things") it said before it could know \($0 == 1 ? "was" : "were") taken back once the answers came" },
                                 measures: ["said": Double(judged)], findings: findings)
    }

    /// What kept its name and changed what it is set to or whether it is picked, or was dimmed and works now with nothing
    /// saying why it was; and the names of those that can't be told apart.
    private static func turned(from all: [Line], to then: [Line], ignoring ignored: Set<String>) -> (found: [String], unsure: [String]) {
        let findingOut = wasFindingOut(all, then)
        // A heading can share a switch's name, so each is matched with its own kind.
        func key(_ line: Line) -> String { "\(line.isControl) \(line.parts.first ?? "")" }
        let before = Dictionary(grouping: all.indices, by: { key(all[$0]) }), after = Dictionary(grouping: then.indices, by: { key(then[$0]) })
        var found: [Int: [String]] = [:], unpicked: [(at: Int, now: Int)] = [], picked: [(at: Int, now: Int)] = [], unsure: [Int: String] = [:]

        func judge(_ at: Int, now: Int) {
            let line = all[at], next = then[now], state = changes(line, next)
            if let state {
                if line.isPicked == true, next.isPicked == false { unpicked.append((at, now)) }
                if line.isPicked == false, next.isPicked == true { picked.append((at, now)) }
                found[at, default: []].append("\"\(line.words.prefix(120))\" said \(state.was) before any answer came, and \(state.now) after")
            }
            if isUndimmed(line, next), !findingOut {
                found[at, default: []].append("\"\(line.words.prefix(120))\" was dimmed before any answer came and works after it, with nothing on screen saying the app was still finding out")
            }
        }

        for (key, was) in before {
            let (same, rest, others) = pairs(was, after[key] ?? [], all, then)
            for (at, now) in same where isJudged(all[at], ignored) { judge(at, now: now) }
            if rest.count == 1, others.count == 1 {
                if isJudged(all[rest[0]], ignored) { judge(rest[0], now: others[0]) }
                continue
            }
            // Fewer or more of them than before: a change is named when it is one whichever became which. One that has gone is
            // named by its words.
            let seen = rest.filter { isJudged(all[$0], ignored) }
            let differs = seen.map { at in others.filter { changes(all[at], then[$0]) != nil || isUndimmed(all[at], then[$0]) && !findingOut }.count }
            guard let first = seen.first, differs.contains(where: { $0 > 0 }) else { continue }
            let certain = min(seen.count, others.count - (rest.count - seen.count))
            if certain > 0, differs.allSatisfy({ $0 == others.count }) {
                for (at, now) in zip(seen.prefix(certain), others) { judge(at, now: now) }
            } else {
                unsure[first] = all[first].words
            }
        }

        // One pick that moved is said once, by what lost it. It went to the nearest one that gained it.
        for one in unpicked.sorted(by: { $0.at < $1.at }) {
            guard let to = picked.indices.min(by: { abs(picked[$0].at - one.at) < abs(picked[$1].at - one.at) }) else { break }
            let gained = picked.remove(at: to)
            found[one.at]?[0] += ", with \"\(all[gained.at].words.prefix(120))\" selected instead"
            if !isTakenBack(all[gained.at].value, by: then[gained.now].value, staysPicked: false) { found[gained.at]?.removeFirst() }
        }
        return (found.keys.sorted().flatMap { found[$0] ?? [] }, unsure.keys.sorted().compactMap { unsure[$0] })
    }

    /// Those that still have all their words, matched in order; then what is left on each side once any that is just as it was
    /// is matched with itself.
    private static func pairs(_ was: [Int], _ now: [Int], _ all: [Line], _ then: [Line]) -> (same: [(Int, Int)], was: [Int], now: [Int]) {
        var same: [(Int, Int)] = [], restWas: [Int] = [], restNow = now
        for (words, old) in Dictionary(grouping: was, by: { plain(all[$0].words) }) {
            let new = now.filter { plain(then[$0].words) == words }
            guard new.count == old.count else { restWas += old; continue }
            same += zip(old, new)
            restNow.removeAll(where: new.contains)
        }
        restWas = restWas.sorted().filter { at in
            guard let still = restNow.firstIndex(where: { then[$0].hasState(of: all[at]) }) else { return true }
            same.append((at, restNow.remove(at: still)))
            return false
        }
        return (same, restWas, restNow)
    }

    private static func isJudged(_ line: Line, _ ignored: Set<String>) -> Bool {
        (line.isControl || line.value != nil || line.isPicked != nil) && line.onScreen && !ignored.contains(plain(line.words))
            && !line.parts.prefix(1).contains(where: ignored.contains)
    }

    private static func isUndimmed(_ line: Line, _ now: Line) -> Bool { line.isControl && !line.isEnabled && now.isEnabled }

    /// What it said and what it says now, when the answer took some of that back.
    private static func changes(_ line: Line, _ now: Line) -> (was: String, now: String)? {
        if carriesItsTime(line.words) { return nil }
        let moved = line.isPicked != nil && now.isPicked != nil && line.isPicked != now.isPicked
        let retold = isTakenBack(line.value, by: now.value, staysPicked: line.isPicked == true && now.isPicked == true)
        guard moved || retold else { return nil }
        func says(_ one: Line) -> String {
            let value = retold ? one.value ?? (moved ? nil : "nothing") : nil
            let pick = moved ? (one.isPicked == true ? "selected" : "not selected") : nil
            return [value, pick].compactMap { $0 }.joined(separator: ", ")
        }
        return (says(line), says(now))
    }

    /// Whether a value said something that the new one doesn't, and that it could know.
    private static func isTakenBack(_ was: String?, by now: String?, staysPicked: Bool) -> Bool {
        guard let was, plain(was) != plain(now ?? ""), !carriesItsTime(was) else { return false }
        // A tab's place among the others.
        if isPlace(was), now.map(isPlace) ?? true { return false }
        // A badge.
        if staysPicked, isCount(was), now.map(isCount) ?? true { return false }
        let still = parts(now ?? "")
        return parts(was).contains { !still.contains($0) && !isWaiting($0) && !trailsOff($0) }
    }

    private static func isPlace(_ value: String) -> Bool { matches(value, #"^\W*(tab|page|item|row) \d+ of \d+\W*$"#) }

    private static func isCount(_ value: String) -> Bool { matches(value, #"^\W*\d[\d.,]*\+?( [^\d,:%]+)?$"#) }

    /// Whether something a person could see said that the app was finding out, and no longer does once the answers are in: what
    /// still stands was about something else.
    private static func wasFindingOut(_ all: [Line], _ then: [Line]) -> Bool {
        func waits(_ line: Line) -> [String] {
            let words = line.isControl ? line.parts.filter { isWaiting($0) } : line.parts.filter { isWaiting($0) || trailsOff($0) }
            return words + parts(line.value ?? "").filter { isWaiting($0) || trailsOff($0) }.map { "\(line.parts.first ?? ""): \($0)" }
        }
        func times(_ words: String, _ lines: [Line]) -> Int { lines.reduce(0) { $0 + waits($1).filter { $0 == words }.count } }
        return Set(all.filter(\.onScreen).flatMap(waits)).contains { times($0, then) < times($0, all) }
    }

    /// The row that shares the most with this one, its name first of all.
    private static func sameRow(as parts: [String], in rows: [[String]]) -> [String]? {
        func shared(_ row: [String]) -> Int { parts.filter(row.contains).count * 2 + (row.first == parts.first ? 1 : 0) }
        return rows.filter { shared($0) > 0 }.max { shared($0) < shared($1) }
    }

    static func parts(_ words: String) -> [String] {
        words.components(separatedBy: CharacterSet(charactersIn: ",\n")).map(plain).filter { !$0.isEmpty }
    }

    static func matches(_ words: String, _ pattern: String) -> Bool { words.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }

    static func plain(_ words: String) -> String {
        words.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Whether words say the app is still finding out, and nothing that an answer could take back: "Connecting isn't
    /// allowed" is a "no". English only.
    public static func isWaiting(_ words: String) -> Bool {
        !saysNo(words) && words.range(of: #"^\W*(still |now )?(loading|connecting|reconnecting|checking|looking(?! (forward|good|great|back|after))|finding|searching|fetching|getting(?! started)|opening(?! (hours|times|night|day|soon))|starting(?! (at|from|on|soon|today|tomorrow))|updating|refreshing|syncing|waiting(?! (list|room))|one moment|please wait|hang on)\b"#,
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
