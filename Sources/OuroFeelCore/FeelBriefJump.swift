import CoreGraphics

/// Nothing jumps and comes back, under motion and chrome never surprise: what you didn't touch stays where it is while
/// the app handles your tap.
///
/// From Poopalz (2026-12-27, ouro-ui-apple#631): as a poo was sent, a row appeared for a moment and everything under it
/// jumped down and back. No picture taken before or after shows it.
extension FeelFilm {
    /// Judges a film of the whole page, recorded inside the app (``OuroFeel/nothingJumpsAndComesBack(for:ignoring:during:)``
    /// makes one). It fails when two things or more that start and end at the same place were together `limit` points or
    /// more higher or lower in between, or when one alone, at rest and keeping its width, was put 20 points or more away
    /// from one frame to the next. One alone passes when it moves less, glides there or goes on by a quarter or more
    /// within the next 0.1 s, gets wider or narrower, changes height first or keeps its top or bottom within 20 points, or had
    /// moved a little already: it could be the thing you pressed. If the app drew nothing for over 0.06 s
    /// before it was found elsewhere, it could have glided there, so that says "could not check". At different distances, or all scaled, something
    /// swelled or shrank, as a card does under a finger. `tabs` are the names in the tab bar. They
    /// stay put when a tap opens another page, so neither they nor what `ignoring` names show that the page is still there.
    public func nothingJumpsAndComesBack(limit: Double = 4, ignoring: [String] = [], tabs: [String] = []) -> FeelResult {
        let check = FeelCheck.nothingJumpsAndComesBack.name
        func judged(_ findings: [FeelFinding], still: Int = 0) -> FeelResult {
            timed(.judged(check: check, passing: "\(still) things stayed where they were through \(frames.count) frames",
                          failing: { _ in "the page jumped and came back" }, findings: findings))
        }
        if frames.isEmpty {
            return judged([.couldNotCheck("the app recorded nothing: link OuroFeelRecorder into it, call installIfRequested() at launch, "
                + "and launch it with OuroFeel.recorderEnvironment")])
        }
        if let finding = stall() ?? tooSparse(0.15) { return judged([finding]) }

        // Where each thing is in each frame. A name shown in two places at once can't be followed; a button and its own words are one.
        let looks = frames.map { frame in Dictionary(grouping: frame.seen.filter(visible), by: \.key) }
        let twice = Set(looks.flatMap { $0.filter { Self.apart($0.value) }.keys })
        let first = looks[0], last = looks[looks.count - 1]
        let home: [String: CGRect] = first.reduce(into: [:]) { home, one in
            guard !twice.contains(one.key), let start = one.value.first, let end = last[one.key]?.first,
                  !ignoring.contains(one.key), !ignoring.contains(start.label),
                  Self.distance(start.frame, end.frame) <= 1 else { return }
            home[one.key] = start.frame
        }
        // Most of the page has to be there still, whatever its tabs do.
        let apart = Set(tabs + ignoring)
        let page = first.filter { one in !apart.contains(one.key) && !one.value.contains { apart.contains($0.label) } }
        let kept = page.keys.count(where: { last[$0] != nil })
        guard Self.apart(home.filter { page[$0.key] != nil }.map { FeelSeen(key: $0.key, frame: $0.value) }), kept * 2 > page.count else {
            return judged([.couldNotCheck("too little of the page was in the same place before and after; "
                + "call it for a tap that leaves the page open")])
        }

        /// The biggest group of separate things that is out of place by the same distance in this frame.
        func moved(_ look: [String: [FeelSeen]]) -> (by: Double, names: [String]) {
            let out = home.compactMap { key, rest -> (by: Double, edges: [Double], scaled: Bool, seen: FeelSeen)? in
                // SwiftUI stretches a thing's frame while it animates, from where it's drawn to where it's going: bigger
                // passes, and how far it has moved is the edge that moved less. One still edge is a thing that only grew.
                guard let now = look[key]?.first, now.hidden != true else { return nil }
                let wider = Double(now.frame.width - rest.width), taller = Double(now.frame.height - rest.height)
                guard wider >= -0.5, taller >= -0.5 else { return nil }
                let top = Double(now.frame.minY - rest.minY), bottom = Double(now.frame.maxY - rest.maxY)
                let by = abs(top) < abs(bottom) ? top : bottom
                guard top * bottom > 0, abs(by) >= limit else { return nil }
                // A press scales a card and what's on it: width and height by the same ratio.
                let width = Double(rest.width), height = Double(rest.height)
                let scaled = abs(wider) > 0.1 && abs(wider * height - taller * width) <= 0.1 * max(width, height)
                return (by, [top, bottom, Double(now.frame.minX - rest.minX), Double(now.frame.maxX - rest.maxX)], scaled, now)
            }.sorted { ($0.by, $0.seen.key) < ($1.by, $1.seen.key) }
            // A push moves everything by the same distance, sideways too when the row is wider than the rest, to the half point a
            // pixel is at most. What's on a card that scales moves by more the farther it is from the middle.
            // The button you pressed can be out of place too, beside its own words, so a group of one thing never hides another.
            let groups = out.map { one in out.filter { $0.by >= one.by && zip($0.edges, one.edges).allSatisfy { abs($0 - $1) <= 0.51 } } }
                .filter { group in !group.allSatisfy(\.scaled) && Self.apart(group.map { FeelSeen(key: $0.seen.key, frame: home[$0.seen.key] ?? .zero) }) }
            guard let most = groups.max(by: { $0.count < $1.count }) else { return (0, []) }
            return (most[0].by, Self.names(most.map(\.seen)))
        }
        /// One thing put somewhere else from one frame to the next. A glide seen on its way goes on by much the same again.
        /// When the app drew nothing meanwhile, a quick glide looks the same as a jump.
        func alone() -> FeelFinding? {
            var unsure: FeelFinding?
            for (key, seen) in first.sorted(by: { $0.key < $1.key }) where !twice.contains(key) && !ignoring.contains(key) {
                guard let start = seen.first, !ignoring.contains(start.label), let end = last[key]?.first?.frame,
                      case let rest = start.frame, abs(end.minY - rest.minY) <= 1, abs(end.minX - rest.minX) <= 1 else { continue }
                let places = looks.map { look in look[key]?.first.flatMap { $0.hidden == true ? nil : $0.frame } }
                for i in places.indices.dropFirst() {
                    guard let before = places[i - 1], Self.distance(before, rest) < limit, let now = places[i] else { continue }
                    // Both edges the same way, no wider: what grows keeps an edge or its middle, and what's on a card that scales
                    // scales with it. Its height can change, as what's in it does.
                    let top = Double(now.minY - rest.minY), bottom = Double(now.maxY - rest.maxY)
                    let by = abs(top) < abs(bottom) ? top : bottom
                    guard top * bottom > 0, abs(by) >= 20, abs(now.width - rest.width) <= 0.5 else { continue }
                    // SwiftUI's frame reaches to where a thing is going, so one edge can be there already: the other still moves.
                    let onward = places.indices.dropFirst(i + 1).prefix { $0 == i + 1 || frames[$0].t - frames[i].t <= 0.1 }.compactMap { places[$0] }
                        .map { Double(max(($0.minY - now.minY) * (by > 0 ? 1 : -1), ($0.maxY - now.maxY) * (by > 0 ? 1 : -1))) }.max() ?? 0
                    guard onward < abs(by) / 4 else { continue }
                    let name = start.label.isEmpty ? key : start.label, gap = frames[i].t - frames[i - 1].t
                    if gap > 0.06 {
                        unsure = unsure ?? .couldNotCheck("\"\(name)\" was \(FeelResult.number(round3(abs(by)))) pt away after the app drew nothing for "
                            + "\(FeelResult.number(round3(gap))) s, long enough to have glided there; rerun on a less busy machine")
                        continue
                    }
                    let back = places[i...].firstIndex { $0.map { Self.distance($0, rest) < limit } ?? true } ?? places.count - 1
                    return FeelFinding(what: jumped([name], by: by, from: i, to: back))
                }
            }
            return unsure
        }
        func quoted(_ names: [String]) -> String {
            names.prefix(4).map { "\"\($0)\"" }.joined(separator: ", ") + (names.count > 4 ? " and \(names.count - 4) more" : "")
        }
        func jumped(_ names: [String], by: Double, from start: Int, to back: Int) -> String {
            "\(quoted(names)) jumped \(by > 0 ? "down" : "up") \(FeelResult.number(round3(abs(by)))) pt at "
                + "\(FeelResult.number(round3(frames[start].t))) s and came back \(FeelResult.number(round3(frames[back].t - frames[start].t))) s later"
        }
        let moves = looks.map(moved)
        guard let start = moves.firstIndex(where: { !$0.names.isEmpty }) else {
            if let finding = alone() { return judged([finding]) }
            guard let (at, gap) = widestGap, gap > 0.3 else { return judged([], still: home.count) }
            return judged([.couldNotCheck("nothing was seen to jump, but the app was held for \(FeelResult.number(round3(gap))) s "
                + "(from \(FeelResult.number(round3(at))) s), long enough to miss one; rerun on a less busy machine")])
        }
        let back = moves[start...].firstIndex { $0.names.isEmpty } ?? moves.count - 1
        let worst = (start..<back).max { abs(moves[$0].by) < abs(moves[$1].by) } ?? start
        let (by, names) = moves[worst]
        // What was there only while it was out of place is most likely why.
        let guests = Self.names(looks[worst].values.compactMap(\.first).filter { first[$0.key] == nil && last[$0.key] == nil })
        return judged([FeelFinding(what: jumped(names, by: by, from: start, to: back)
            + (guests.isEmpty ? "" : ", while \(quoted(guests)) came and went"))])
    }

    /// What people read on each, from the top down, once.
    private static func names(_ seen: [FeelSeen]) -> [String] {
        seen.sorted { ($0.frame.minY, $0.key) < ($1.frame.minY, $1.key) }.map { $0.label.isEmpty ? $0.key : $0.label }
            .reduce(into: []) { names, name in if !names.contains(name) { names.append(name) } }
    }
}
