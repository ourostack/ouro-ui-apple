import CoreGraphics

/// Nothing jumps and comes back, under motion and chrome never surprise: what you didn't touch stays where it is while
/// the app handles your tap.
///
/// From Poopalz (2026-12-27, ouro-ui-apple#631): as a poo was sent, a row appeared for a moment and everything under it
/// jumped down and back. No picture taken before or after shows it.
extension FeelFilm {
    /// Judges a film of the whole page, recorded inside the app (``OuroFeel/nothingJumpsAndComesBack(for:ignoring:during:)``
    /// makes one). It fails when two things or more that start and end at the same place were together, the same size,
    /// `limit` points or more higher or lower in between. Fewer than two could be the thing you pressed; at different
    /// distances or sizes, something swelled, as a card does under a finger.
    public func nothingJumpsAndComesBack(limit: Double = 4, ignoring: [String] = []) -> FeelResult {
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
        if home.count < 2 {
            return judged([.couldNotCheck("fewer than two things were in the same place before and after; "
                + "call it for a tap that leaves the page open")])
        }

        /// The biggest group that is out of place by the same distance in this frame.
        func moved(_ look: [String: [FeelSeen]]) -> (by: Double, names: [String]) {
            let out = home.compactMap { key, rest -> (by: Double, seen: FeelSeen)? in
                guard let now = look[key]?.first, abs(now.frame.width - rest.width) <= 1, abs(now.frame.height - rest.height) <= 1,
                      abs(now.frame.midX - rest.midX) <= 1 else { return nil }
                let by = Double(now.frame.midY - rest.midY)
                return abs(by) >= limit ? (by, now) : nil
            }.sorted { ($0.by, $0.seen.key) < ($1.by, $1.seen.key) }
            let groups = out.map { one in out.filter { $0.by >= one.by && $0.by - one.by <= 1 } }
            guard let most = groups.max(by: { $0.count < $1.count }), Self.apart(most.map(\.seen)) else { return (0, []) }
            return (most[0].by, Self.names(most.map(\.seen)))
        }
        let moves = looks.map(moved)
        guard let start = moves.firstIndex(where: { !$0.names.isEmpty }) else {
            guard let (at, gap) = widestGap, gap > 0.3 else { return judged([], still: home.count) }
            return judged([.couldNotCheck("nothing was seen to jump, but the app was held for \(FeelResult.number(round3(gap))) s "
                + "(from \(FeelResult.number(round3(at))) s), long enough to miss one; rerun on a less busy machine")])
        }
        let back = moves[start...].firstIndex { $0.names.isEmpty } ?? moves.count - 1
        let worst = (start..<back).max { abs(moves[$0].by) < abs(moves[$1].by) } ?? start
        let (by, names) = moves[worst]
        // What was there only while it was out of place is most likely why.
        let guests = Self.names(looks[worst].values.compactMap(\.first).filter { first[$0.key] == nil && last[$0.key] == nil })
        func quoted(_ names: [String]) -> String {
            names.prefix(4).map { "\"\($0)\"" }.joined(separator: ", ") + (names.count > 4 ? " and \(names.count - 4) more" : "")
        }
        return judged([FeelFinding(what: "\(quoted(names)) jumped \(by > 0 ? "down" : "up") \(FeelResult.number(round3(abs(by)))) pt at "
            + "\(FeelResult.number(round3(frames[start].t))) s and came back \(FeelResult.number(round3(frames[back].t - frames[start].t))) s later"
            + (guests.isEmpty ? "" : ", while \(quoted(guests)) came and went"))])
    }

    /// What people read on each, from the top down, once.
    private static func names(_ seen: [FeelSeen]) -> [String] {
        seen.sorted { ($0.frame.minY, $0.key) < ($1.frame.minY, $1.key) }.map { $0.label.isEmpty ? $0.key : $0.label }
            .reduce(into: []) { names, name in if !names.contains(name) { names.append(name) } }
    }
}
