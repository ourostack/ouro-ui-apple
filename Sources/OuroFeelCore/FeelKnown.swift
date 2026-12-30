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
        /// How far down the screen its middle is, which tells a row's words from those of the row beside it; nil when not known.
        public var middle: Double?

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
        let findingOut = wasFindingOut(all, then), rows = Rows(all, then)
        // A heading can share a switch's name, so each is matched with its own kind.
        // A spinner in a button can be read before the button's name.
        func key(_ line: Line) -> String { "\(line.isControl) \(line.parts.first { !isWaiting($0) } ?? line.parts.first ?? "")" }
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
            let (pairs, rest, others, doubt) = rows.pairs(was, after[key] ?? [], costs: costs)
            if let doubt { unsure[doubt] = whichIsWhich(doubt); continue }
            for (at, now) in pairs where costs(at, now) { judge(at, now: now) }
            guard !others.isEmpty else {
                for at in rest where isJudged(all[at], ignored) && isGoneFromItsName(all[at], all, then) {
                    found[at] = ["\"\(all[at].words.prefix(120))\" could be used before any answer came, and only its name is left after"]
                }
                continue
            }
            // Which became which can't be told, so only what changed whichever did is named: what is left once as many as can be
            // are matched with one that says the same. One that has gone is named by its words.
            let kept = Rows.match(rest.map { at in others.indices.filter { !costs(at, others[$0]) } })
            let changed = rest.indices.filter { kept[$0] == nil }, free = others.indices.filter { !kept.values.contains($0) }
            for (at, now) in zip(changed, free) { judge(rest[at], now: others[now]) }
            if changed.isEmpty || free.isEmpty, let one = rest.first(where: { at in others.contains { costs(at, $0) } }) {
                unsure[one] = whichIsWhich(one)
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

    /// Which control became which, among those with one name.
    private struct Rows {
        let all: [Line], then: [Line]
        /// What is said once before and once after, so it can tell one row from another.
        let marks: Set<String>
        /// What is said once before and nowhere after.
        let lost: Set<String>
        /// Whether the answers sorted the page.
        let moved: Bool

        init(_ all: [Line], _ then: [Line]) {
            let was = Self.counts(all), now = Self.counts(then), marks = Set(was.keys.filter { was[$0] == 1 && now[$0] == 1 })
            func order(_ lines: [Line]) -> [String] { lines.flatMap(\.parts).filter(marks.contains) }
            (self.all, self.then, self.marks) = (all, then, marks)
            lost = Set(was.keys.filter { was[$0] == 1 && now[$0] == nil && !isWaiting($0) })
            moved = order(all) != order(then)
        }

        /// On how many lines each part is said.
        private static func counts(_ lines: [Line]) -> [String: Int] {
            lines.reduce(into: [:]) { sum, line in Set(line.parts).forEach { sum[$0, default: 0] += 1 } }
        }

        /// `doubt` is one whose words are in two rows now, when it matters which is its own.
        private typealias Told = (pairs: [(Int, Int)], gone: Set<Int>, doubt: Int?)

        /// Those that can be told: by their row, else in their order when nothing was sorted. Then what is left on each side, or
        /// one that may have changed when its row can be read two ways.
        func pairs(_ was: [Int], _ now: [Int], costs: (Int, Int) -> Bool) -> (pairs: [(Int, Int)], was: [Int], now: [Int], doubt: Int?) {
            if was.count == 1, now.count == 1 { return ([(was[0], now[0])], [], [], nil) }
            // One that says its own row, as "Alerts, Kitchen" does, needs no other words.
            let own = (old: was.map { Set(all[$0].parts) }, new: now.map { Set(then[$0].parts) })
            var best = told(was, now, own.old, own.new, costs: costs)
            if !best.pairs.isEmpty {
                best.doubt = best.doubt ?? crossed(best.pairs, now, own.old + own.new, costs: costs)
            } else if let (old, new) = level(was, now) {
                best = told(was, now, old, new, costs: costs)
                best.doubt = best.doubt ?? crossed(best.pairs, now, old + new, costs: costs)
            } else {
                // Where they are doesn't say, so read the rows both ways: a row's words come before its control in one app and
                // after it in another. A way that leaves a control with no words, or finds no row again, isn't this app's.
                let ways: [Told] = [true, false].compactMap { wordsFirst in
                    guard let (old, new) = rows(was, now, wordsFirst: wordsFirst) else { return nil }
                    let way = told(was, now, old, new, costs: costs)
                    return way.pairs.isEmpty ? nil : way
                }
                let turned = ways.map { way in way.pairs.filter { costs($0.0, $0.1) }.map(\.0) }
                if ways.count == 2, turned[0].isEmpty != turned[1].isEmpty { return ([], [], [], turned[0].first ?? turned[1].first) }
                let isSecond = ways.count == 2 && (ways[1].pairs.count, -turned[1].count) > (ways[0].pairs.count, -turned[0].count)
                if let way = isSecond ? ways.last : ways.first { best = way }
                best.doubt = ways.compactMap(\.doubt).first
            }
            if let doubt = best.doubt { return ([], [], [], doubt) }
            var pairs = best.pairs
            var restWas = was.filter { at in !best.gone.contains(at) && !pairs.contains { $0.0 == at } }
            var restNow = now.filter { at in !pairs.contains { $0.1 == at } }
            func take(_ at: Int, _ next: Int) {
                pairs.append((at, next))
                restWas.removeAll { $0 == at }
                restNow.removeAll { $0 == next }
            }
            if !moved {
                for (words, old) in Dictionary(grouping: restWas, by: { plain(all[$0].words) }) {
                    let new = restNow.filter { plain(then[$0].words) == words }
                    if new.count == old.count { zip(old, new).forEach(take) }
                }
            }
            if restWas.count == 1, restNow.count == 1 { take(restWas[0], restNow[0]) }
            return (pairs, restWas, restNow, nil)
        }

        /// Each control's row, as the words level with it and those nearer to it than halfway to the next control. nil when one has
        /// no words of its own level with it: how near a word is doesn't say whether it is above its control or below another's.
        private func level(_ was: [Int], _ now: [Int]) -> (old: [Set<String>], new: [Set<String>])? {
            func middles(_ at: [Int], _ lines: [Line]) -> [Double]? {
                let known = at.compactMap { lines[$0].middle }
                return known.count == at.count ? known : nil
            }
            guard let wasAt = middles(was, all), let nowAt = middles(now, then) else { return nil }
            let gaps = [wasAt.sorted(), nowAt.sorted()].flatMap { side in zip(side, side.dropFirst()).map { $1 - $0 } }
            let half = (gaps.min() ?? 0) / 2
            let slack = 8.0
            guard half > slack else { return nil }
            func read(_ at: [Int], _ middles: [Double], _ lines: [Line]) -> [Set<String>]? {
                func words(_ one: Int, within reach: Double) -> Set<String> {
                    var said: Set<String> = []
                    for (line, its) in lines.enumerated() where line != at[one] {
                        if let middle = its.middle, abs(middle - middles[one]) < reach { said.formUnion(its.parts) }
                    }
                    return said
                }
                let beside = at.indices.map { words($0, within: slack) }
                let times = beside.reduce(into: [String: Int]()) { sum, row in row.forEach { sum[$0, default: 0] += 1 } }
                guard beside.allSatisfy({ row in row.contains { times[$0] == 1 } }) else { return nil }
                return at.indices.map { words($0, within: half) }
            }
            guard let old = read(was, wasAt, all), let new = read(now, nowAt, then) else { return nil }
            return (old, new)
        }

        /// One that went past words that stayed where they were, such as another card's name, when the control now in its old
        /// place says something else: what told it may be a status that moved from one card to the other.
        private func crossed(_ pairs: [(Int, Int)], _ now: [Int], _ rows: [Set<String>], costs: (Int, Int) -> Bool) -> Int? {
            let stood = marks.subtracting(rows.flatMap { $0 })
            func before(_ at: Int, _ lines: [Line]) -> [String] { lines[..<at].flatMap(\.parts).filter(stood.contains) }
            guard before(all.count, all) == before(then.count, then) else { return nil }
            return pairs.first { at, next in
                let place = before(at, all)
                return before(next, then) != place && now.contains { before($0, then) == place && costs(at, $0) != costs(at, next) }
            }?.0
        }

        /// Each control's row, as all the words before it or all those after it; nil when that leaves one with none.
        private func rows(_ was: [Int], _ now: [Int], wordsFirst: Bool) -> (old: [Set<String>], new: [Set<String>])? {
            // The first row of a page has the page's title above it, and the last one its footer below: they are cut to the
            // longest row between two controls.
            let longest = [was, now].flatMap { zip($0, $0.dropFirst()).map { $1 - $0 - 1 } }.max() ?? 0
            func read(_ at: [Int], _ lines: [Line]) -> [Set<String>]? {
                var rows: [Set<String>] = []
                for one in at.indices {
                    let start = wordsFirst ? (one == 0 ? 0 : at[one - 1] + 1) : at[one] + 1
                    let end = wordsFirst ? at[one] : (one + 1 < at.count ? at[one + 1] : lines.count)
                    guard start < end else { return nil }
                    let row = lines[start..<end]
                    rows.append(Set((wordsFirst ? row.suffix(longest) : row.prefix(longest)).flatMap(\.parts)))
                }
                return rows
            }
            guard let old = read(was, all), let new = read(now, then) else { return nil }
            return (old, new)
        }

        /// Those whose rows share words, and those whose row went with all its words, which are named as gone.
        private func told(_ was: [Int], _ now: [Int], _ old: [Set<String>], _ new: [Set<String>], costs: (Int, Int) -> Bool) -> Told {
            func alone(_ rows: [Set<String>]) -> Set<String> {
                Set(rows.reduce(into: [String: Int]()) { sum, row in row.forEach { sum[$0, default: 0] += 1 } }.filter { $0.value == 1 }.keys)
            }
            // A word can be a row's own and still be said elsewhere on the page, as a room's name is in the title too.
            let telling = alone(old).intersection(alone(new)).filter { !isWaiting($0) }
            func candidates(_ one: Int) -> [Int] {
                func shared(_ next: Int) -> Int { old[one].intersection(new[next]).intersection(telling).count }
                // The one in the same place first, when two share as much.
                return new.indices.filter { shared($0) > 0 }.sorted { (-shared($0), abs($0 - one)) < (-shared($1), abs($1 - one)) }
            }
            let choices = old.indices.map(candidates), found = Self.match(choices)
            let pairs = found.sorted { $0.key < $1.key }.map { (was[$0.key], now[$0.value]) }
            let gone = pairs.isEmpty ? [] : Set(old.indices.filter { found[$0] == nil && !old[$0].isDisjoint(with: lost) && old[$0].isDisjoint(with: marks) }.map { was[$0] })
            let doubt = old.indices.first { one in Set(choices[one].map { costs(was[one], now[$0]) }).count > 1 }
            return (pairs, gone, doubt.map { was[$0] })
        }

        /// As many as can be matched, each with one of its `choices`, the earlier ones first.
        static func match(_ choices: [[Int]]) -> [Int: Int] {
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
    }

    private static func isJudged(_ line: Line, _ ignored: Set<String>) -> Bool {
        (line.isControl || line.value != nil || line.isPicked != nil) && line.onScreen && !ignored.contains(plain(line.words))
            && !line.parts.prefix(1).contains(where: ignored.contains)
    }

    private static func isUndimmed(_ line: Line, _ now: Line) -> Bool { line.isControl && !line.isEnabled && now.isEnabled }

    private static func isWithdrawn(_ line: Line, _ now: Line) -> Bool { line.isControl && line.isEnabled && !now.isEnabled }

    /// Whether a control went and its words stayed, as words only. Words that went too are named as gone.
    private static func isGoneFromItsName(_ line: Line, _ all: [Line], _ then: [Line]) -> Bool {
        func times(_ part: String, _ lines: [Line]) -> Int { lines.filter { $0.parts.contains(part) }.count }
        func asWords(_ lines: [Line]) -> Int { times(line.parts.first ?? "", lines.filter { !$0.isControl }) }
        return line.isControl && (line.isEnabled || line.value != nil) && !isWaiting(line.words)
            && line.parts.allSatisfy { part in times(part, then) >= times(part, all) }
            && asWords(then) > asWords(all)
    }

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
        let said = words.replacingOccurrences(of: #"(^|,\s*)"# + name + #"(?=\s*(,|$))"#, with: "$1Loading…", options: [.regularExpression, .caseInsensitive])
        return parts(said).contains(where: isWaiting) ? said : said.isEmpty ? "Loading…" : "\(said), Loading…"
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
