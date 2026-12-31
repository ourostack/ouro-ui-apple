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
            findings += unsure.map { .couldNotCheck("\($0), on \(when)") }
            func state(_ lines: [Line]) -> [String] { lines.map { "\(plain($0.words))\n\($0.value ?? "")\n\($0.isPicked.map(String.init) ?? "")\n\($0.isEnabled)" } }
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
    /// saying why it was; and what can't be told.
    private static func turned(from all: [Line], to then: [Line], ignoring ignored: Set<String>) -> (found: [String], unsure: [String]) {
        let findingOut = wasFindingOut(all, then), places = Places(all, then)
        // A heading can share a switch's name, so each is matched with its own kind.
        func key(_ line: Line) -> String { "\(line.isControl) \(name(line))" }
        let before = Dictionary(grouping: all.indices, by: { key(all[$0]) }), after = Dictionary(grouping: then.indices, by: { key(then[$0]) })
        var found: [Int: [String]] = [:], unpicked: [(at: Int, now: Int)] = [], picked: [(at: Int, now: Int)] = [], unsure: [Int: String] = [:]

        func judge(_ at: Int, now: Int) {
            let line = all[at], next = then[now], state = changes(line, next)
            if let state {
                if line.isPicked == true, next.isPicked == false { unpicked.append((at, now)) }
                if line.isPicked == false, next.isPicked == true { picked.append((at, now)) }
                found[at, default: []].append("\"\(line.words.prefix(120))\" said \(state.was) before any answer came, and \(state.now) after")
            }
            if isUndimmed(line, next) {
                let name = "\"\(line.words.prefix(120))\"", dimmed = "\(name) was dimmed before any answer came and works after it"
                switch findingOut {
                case .yes: break
                case .no: found[at, default: []].append("\(dimmed), with nothing on screen saying the app was still finding out")
                case .stands(let words): found[at, default: []].append("\(dimmed), and \"\(words.prefix(120))\" was on screen all along")
                case .unclear(let words): unsure[at] = "whether \"\(words.prefix(120))\", there before the answers and after them, said why \(name) was dimmed"
                }
            }
            if isWithdrawn(line, next) {
                found[at, default: []].append("\"\(line.words.prefix(120))\" could be used before any answer came, and is dimmed after")
            }
        }
        func whichIsWhich(_ at: Int) -> String { "which \"\(all[at].words.prefix(120))\" is which after the answers" }
        func differ(_ at: Int, _ now: Int) -> Bool {
            changes(all[at], then[now]) != nil || isUndimmed(all[at], then[now]) && findingOut != .yes || isWithdrawn(all[at], then[now])
        }

        for (key, was) in before where was.contains(where: { isJudged(all[$0], ignored) }) {
            func costs(_ at: Int, _ now: Int) -> Bool { isJudged(all[at], ignored) && differ(at, now) }
            var gone: [Int] = [], came: [Int] = []
            let now = after[key] ?? []
            // A control whose name is only words now, while another row brought one of its name: which one went can't be told.
            let lost = was.filter { isJudged(all[$0], ignored) && isGoneFromItsName(all[$0], all, then) && !isStillThere($0, now, all, then, alone: was.count == 1 && now.count == 1) }
            let worded = lost.first.map { asWords(all[$0], then) - asWords(all[$0], all) } ?? 0
            let hidden = max(0, min(lost.count, worded, worded + now.count - was.count))
            for place in places.split(was, now) {
                // Which became which can't be told inside a place, so only what changed whichever did is named: what is left once
                // as many as can be are matched with one that says the same.
                let kept = match(place.was.map { at in place.now.indices.filter { !costs(at, place.now[$0]) } })
                let changed = place.was.indices.filter { kept[$0] == nil }.map { place.was[$0] }
                let free = place.now.indices.filter { !kept.values.contains($0) }.map { place.now[$0] }
                // Each row that may have given way to another could have taken its control along, and accounts for one change. So
                // does each control lost here whose place another took. The only one of its name is still that one,
                // unless only it moved: its row may have gone, and one that came elsewhere brought another.
                let replaced = was.count == 1 && now.count == 1 && !places.onlyItMoved(name(all[was[0]])) ? 0 : places.replaced
                let taken = min(hidden, max(0, place.was.filter(lost.contains).count - max(0, place.was.count - place.now.count)))
                let pairs = Array(zip(changed, free)), certain = max(0, pairs.count - replaced - taken)
                for (at, now) in pairs.prefix(certain) { judge(at, now: now) }
                for (at, _) in pairs.dropFirst(certain) { unsure[at] = whichIsWhich(at) }
                if changed.isEmpty || free.isEmpty, let one = place.was.first(where: { at in place.now.contains { costs(at, $0) } }) {
                    unsure[one] = whichIsWhich(one)
                }
                gone += changed.dropFirst(free.count)
                came += free.dropFirst(changed.count)
            }
            if let one = gone.first(where: { at in came.contains { costs(at, $0) } }) { unsure[one] = whichIsWhich(one) }
            for at in gone where came.isEmpty && isJudged(all[at], ignored) && isGoneFromItsName(all[at], all, then) {
                found[at] = ["\"\(all[at].words.prefix(120))\" could be used before any answer came, and only its name is left after"]
            }
            if hidden > 0, let one = lost.first(where: { found[$0] == nil && unsure[$0] == nil }) {
                unsure[one] = "whether the answers left only the name of \"\(all[one].words.prefix(120))\", since another has it too"
            }
        }

        // One pick that moved among a few side by side is said once, by what lost it. When more than one of them turned, which
        // belongs to which can't be read, so each is said by itself.
        for one in unpicked {
            func isPickable(_ at: Int) -> Bool { all.indices.contains(at) && all[at].isPicked != nil }
            var from = one.at, to = one.at
            while isPickable(from - 1) { from -= 1 }
            while isPickable(to + 1) { to += 1 }
            let gains = picked.filter { (from...to).contains($0.at) }
            guard let gained = gains.first, gains.count == 1, (from...to).filter({ all[$0].isPicked == true }).count == 1 else { continue }
            found[one.at]?[0] += ", with \"\(all[gained.at].words.prefix(120))\" selected instead"
            if !isTakenBack(all[gained.at], by: then[gained.now]) { found[gained.at]?.removeFirst() }
        }
        return (found.keys.sorted().flatMap { found[$0] ?? [] }, unsure.keys.sorted().compactMap { unsure[$0] })
    }

    /// Where each control is among the words that stayed. Whose words are whose is never guessed: a row's can be before its
    /// control or after it. A control that didn't move past any of them is still between the same two.
    private struct Places {
        /// How many of the words that stayed come before each line's end.
        private let old: [Int], new: [Int]
        /// Whether the answers changed the order of what stayed, so where a control was says nothing of where it is.
        private let sorted: Bool
        /// On a page that was sorted, how many rows may have gone while others came: no more than the words that did.
        let replaced: Int
        /// The words that stayed, in their order before and after.
        private let orders: (old: [String], new: [String])

        init(_ all: [Line], _ then: [Line]) {
            func counts(_ lines: [Line]) -> [String: Int] { lines.flatMap(\.parts).reduce(into: [:]) { $0[$1, default: 0] += 1 } }
            let was = counts(all), now = counts(then)
            // A loading line or a time comes and goes, and says nothing about where a row went.
            let same = Set(was.keys.filter { was[$0] == now[$0] && !isWaiting($0) && !carriesItsTime($0) }), once = same.filter { was[$0] == 1 }
            func order(_ lines: [Line]) -> [String] { lines.flatMap(\.parts).filter(same.contains) }
            func places(_ lines: [Line]) -> [Int] {
                var sum = 0
                return lines.map { line in
                    sum += line.parts.filter(once.contains).count
                    return sum
                }
            }
            orders = (order(all), order(then))
            sorted = orders.old != orders.new
            func more(_ some: [String: Int], than others: [String: Int]) -> Int {
                func counted(_ part: String) -> String? {
                    guard isCount(part) || isNone(part) else { return nil }
                    let what = part.drop { !$0.isLetter }
                    return String(what.hasSuffix("s") ? what.dropLast() : what)
                }
                // "3 items" that became "4 items" is no row. "6 eggs" that became "2 lemons" is.
                let same = Set(others.keys.compactMap(counted))
                func isNoRow(_ part: String) -> Bool { isWaiting(part) || carriesItsTime(part) || counted(part).map(same.contains) ?? false }
                return some.reduce(0) { isNoRow($1.key) ? $0 : $0 + max(0, $1.value - others[$1.key, default: 0]) }
            }
            replaced = sorted ? min(more(was, than: now), more(now, than: was)) : 0
            (old, new) = (places(all), places(then))
        }

        /// Whether this went past words that all stayed in their order.
        func onlyItMoved(_ called: String) -> Bool {
            orders.old.firstIndex(of: called) != orders.new.firstIndex(of: called)
                && orders.old.filter { $0 != called } == orders.new.filter { $0 != called }
        }

        /// Those with one name, by the place they are in. All in one when the page was sorted.
        func split(_ was: [Int], _ now: [Int]) -> [(was: [Int], now: [Int])] {
            if sorted || was.count == 1 && now.count == 1 { return [(was, now)] }
            let before = Dictionary(grouping: was, by: { old[$0] }), after = Dictionary(grouping: now, by: { new[$0] })
            return Set(before.keys).union(after.keys).sorted().map { (before[$0] ?? [], after[$0] ?? []) }
        }
    }

    /// As many as can be matched, each with one of its `choices`, the earlier ones first.
    private static func match(_ choices: [[Int]]) -> [Int: Int] {
        var owner: [Int: Int] = [:]
        func give(_ one: Int, _ tried: inout Set<Int>) -> Bool {
            for choice in choices[one] where tried.insert(choice).inserted {
                if let other = owner[choice], !give(other, &tried) { continue }
                owner[choice] = one
                return true
            }
            return false
        }
        for one in choices.indices {
            var tried: Set<Int> = []
            _ = give(one, &tried)
        }
        return Dictionary(uniqueKeysWithValues: owner.map { ($1, $0) })
    }

    private static func isJudged(_ line: Line, _ ignored: Set<String>) -> Bool {
        (line.isControl || line.value != nil || line.isPicked != nil) && line.onScreen && !ignored.contains(plain(line.words))
            && !(line.parts.prefix(1) + [name(line)]).contains(where: ignored.contains)
    }

    private static func isUndimmed(_ line: Line, _ now: Line) -> Bool { line.isControl && !line.isEnabled && now.isEnabled }

    private static func isWithdrawn(_ line: Line, _ now: Line) -> Bool { line.isControl && line.isEnabled && !now.isEnabled }

    /// Whether a control went and its words stayed, as words only. Words that went too are named as gone.
    private static func isGoneFromItsName(_ line: Line, _ all: [Line], _ then: [Line]) -> Bool {
        func times(_ part: String, _ lines: [Line]) -> Int { lines.filter { $0.parts.contains(part) }.count }
        return line.isControl && (line.isEnabled || line.value != nil) && !isWaiting(line.words)
            && line.parts.allSatisfy { part in times(part, then) >= times(part, all) }
            && asWords(line, then) > asWords(line, all)
    }

    /// How often a control's name is there as words only.
    private static func asWords(_ line: Line, _ lines: [Line]) -> Int {
        let called = name(line)
        return lines.filter { !$0.isControl && $0.parts.contains(called) }.count
    }

    /// What a control is called. A spinner in it can be read before its name, and its name can sound like waiting.
    private static func name(_ line: Line) -> String {
        let parts = line.parts
        return parts.first { !isWaiting($0) } ?? parts.first { $0 != plain(loading) } ?? parts.first ?? ""
    }

    /// Whether a control whose name came as words too is one of `now`, and the words are a heading or a title: they are right
    /// above one of its name, or one of its name is nearer than they are to what was beside it. With nothing beside it to go by,
    /// one that is `alone` with its name before and after is the same one.
    private static func isStillThere(_ at: Int, _ now: [Int], _ all: [Line], _ then: [Line], alone: Bool) -> Bool {
        func beside(_ lines: [Line], _ at: Int, _ step: Int) -> String? {
            guard lines.indices.contains(at + step) else { return nil }
            let said = name(lines[at + step])
            return said.isEmpty || isWaiting(said) || carriesItsTime(said) ? nil : said
        }
        /// Whether one of the tabs or segments side by side there is the one picked.
        func isInPicker(_ lines: [Line], _ at: Int) -> Bool {
            func run(_ step: Int) -> Bool {
                var here = at
                while lines.indices.contains(here), let isPicked = lines[here].isPicked {
                    if isPicked { return true }
                    here += step
                }
                return false
            }
            return run(1) || run(-1)
        }
        let before = beside(all, at, -1), after = beside(all, at, 1), called = name(all[at])
        if alone, before == nil, after == nil { return true }
        func near(_ here: Int) -> Int {
            (before != nil && before == beside(then, here, -1) ? 1 : 0) + (after != nil && after == beside(then, here, 1) ? 1 : 0)
        }
        let words = then.indices.filter { !then[$0].isControl && then[$0].parts.contains(called) && !now.contains($0 + 1) }
        guard let nearest = words.map(near).max() else { return true }
        // A tab stays among its tabs, though the page's title now has its name.
        return now.contains { near($0) > nearest || near($0) > 0 && isInPicker(all, at) && isInPicker(then, $0) }
    }

    package static let loading = "Loading…"

    /// What it said and what it says now, when the answer took some of that back.
    private static func changes(_ line: Line, _ now: Line) -> (was: String, now: String)? {
        if carriesItsTime(line.words) { return nil }
        let moved = line.isPicked != nil && now.isPicked != nil && line.isPicked != now.isPicked
        let retold = isTakenBack(line, by: now)
        guard moved || retold else { return nil }
        func says(_ one: Line) -> String {
            let value = retold ? one.value ?? (moved ? nil : "nothing") : nil
            let pick = moved ? (one.isPicked == true ? "selected" : "not selected") : nil
            return [value, pick].compactMap { $0 }.joined(separator: ", ")
        }
        return (says(line), says(now))
    }

    /// Whether a value said something that the new one doesn't, and that it could know.
    private static func isTakenBack(_ line: Line, by next: Line) -> Bool {
        let now = next.value
        guard let was = line.value, plain(was) != plain(now ?? ""), !carriesItsTime(was) else { return false }
        // A tab's place, when others come or go.
        if isPlace(was), now.map(isPlace) ?? true { return false }
        // A badge.
        if line.isPicked == true, next.isPicked == true, isCount(was), now.map({ isCount($0) || isNone($0) }) ?? true { return false }
        // iOS gives a picked tab the value 1, so a badge of 1 can't be read there once its tab is picked.
        if was == "1", now == nil, next.isPicked == true { return false }
        // In their order, so "1, 0" isn't still there in "0, 1".
        var still = parts(now ?? "")[...]
        return parts(was).filter { !isWaiting($0) && !trailsOff($0) }.contains { part in
            guard let at = still.firstIndex(of: part) else { return true }
            still = still[(at + 1)...]
            return false
        }
    }

    private static func isPlace(_ value: String) -> Bool { matches(value, #"^\W*tab \d+ of \d+\W*$"#) }

    private static func isCount(_ value: String) -> Bool { matches(value, #"^[1-9][\d.,]*\+?( [^\d,:%]+)?$"#) }

    private static func isNone(_ value: String) -> Bool { matches(value, #"^0( [^\d,:%]+)?$"#) }

    /// Whether something a person could see said that the app was finding out.
    private enum FindingOut: Equatable {
        /// It said so, and no longer does once the answers are in.
        case yes
        case no
        /// It still says so in the same place, so it was about something else.
        case stands(String)
        /// It says so somewhere else or in other words now: it may be the same line or another one.
        case unclear(String)
    }

    private static func wasFindingOut(_ all: [Line], _ then: [Line]) -> FindingOut {
        /// What waits on a line, each with its row's name, so a row that starts loading doesn't stand in for the page's own line.
        func waits(_ line: Line) -> [[String]] {
            func isSign(_ part: String) -> Bool { isWaiting(part) || !line.isControl && trailsOff(part) }
            let value = parts(line.value ?? "").filter { isWaiting($0) || trailsOff($0) }
            let name = line.parts.first { !isSign($0) } ?? ""
            return (line.parts.filter(isSign) + value).map { [name, $0] }
        }
        func times(_ words: [String], _ lines: [Line]) -> Int { lines.reduce(0) { $0 + waits($1).filter { $0 == words }.count } }
        let seen = all.indices.filter { all[$0].onScreen && !waits(all[$0]).isEmpty }
        guard let first = seen.first else { return .no }
        let gone = seen.filter { waits(all[$0]).contains { times($0, then) < times($0, all) } }
        if let reworded = gone.first {
            let new = Set(then.flatMap(waits).filter { times($0, then) > times($0, all) }.map { $0[0] })
            return gone.contains { !waits(all[$0]).contains { new.contains($0[0]) } } ? .yes : .unclear(all[reworded].words)
        }
        func place(_ at: Int, _ lines: [Line]) -> [String] {
            [at - 1, at, at + 1].map { lines.indices.contains($0) ? plain(lines[$0].words) : "" }
        }
        let places = Set(then.indices.map { place($0, then) })
        if let moved = seen.first(where: { !places.contains(place($0, all)) }) { return .unclear(all[moved].words) }
        return .stands(all[first].words)
    }

    /// The row that shares the most with this one, its name first of all.
    private static func sameRow(as parts: [String], in rows: [[String]]) -> [String]? {
        func shared(_ row: [String]) -> Int { parts.filter(row.contains).count * 2 + (row.first == parts.first ? 1 : 0) }
        return rows.filter { shared($0) > 0 }.max { shared($0) < shared($1) }
    }

    /// The words of a control that holds a spinner, saying that it loads. `spinner` is the system's own name for one, which reads
    /// like an answer.
    package static func words(_ words: String, holdingSpinner spinner: String) -> String {
        let name = NSRegularExpression.escapedPattern(for: spinner.isEmpty ? "In progress" : spinner)
        let said = words.replacingOccurrences(of: #"(^|,\s*)"# + name + #"(?=\s*(,|$))"#, with: "$1\(loading)", options: [.regularExpression, .caseInsensitive])
        // A name can sound like waiting, as "Checking" does, and says nothing of the spinner.
        return parts(said).contains(plain(loading)) ? said : said.isEmpty ? loading : "\(said), \(loading)"
    }

    /// What a control is set to, without the values of the spinners in it, which iOS adds to the control's own: "1" while one
    /// turns. A control that always has a value of its own, as a switch does (`hasOwn`), keeps the last one left.
    package static func value(_ value: String, holdingSpinnersSetTo spinners: [String], hasOwn: Bool = false) -> String {
        var said = value.components(separatedBy: ", ")
        for spinner in spinners where said.count > (hasOwn ? 1 : 0) {
            if let place = said.lastIndex(of: spinner) { said.remove(at: place) }
        }
        return said.joined(separator: ", ")
    }

    /// Whether text inside a control says that it loads, and the control's own words don't have it: a tab called "Checking"
    /// holds that word too.
    package static func isSign(_ text: String, inside control: String) -> Bool {
        isWaiting(text) && !Set(parts(text)).isSubset(of: parts(control))
    }

    static func parts(_ words: String) -> [String] {
        words.replacingOccurrences(of: #",(?!\d)"#, with: "\n", options: .regularExpression).components(separatedBy: "\n").map(plain).filter { !$0.isEmpty }
    }

    static func matches(_ words: String, _ pattern: String) -> Bool { words.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }

    package static func plain(_ words: String) -> String {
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
    package static func trailsOff(_ words: String) -> Bool {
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
