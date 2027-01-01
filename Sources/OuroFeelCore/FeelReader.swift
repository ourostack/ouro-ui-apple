public import Foundation

extension FeelFilm {
    /// What happened to the person reading `list`, by the shared spec's measures, from a film of every frame the app drew.
    ///
    /// The reader's row is the one nearest the middle of the list. It is followed into the next frame, and then chosen
    /// again, as the web driver does (ourostack/ouro-ui, `feel/probe/probe.ts`). The film must hold no scrolling by the
    /// person: every move counts as the app's. When that row leaves the film, as a lazy list's does after a big jump, how far
    /// it went is unknown, so its measures are unmeasured and fail their limits. The film has to name the list and every row, those that arrive during it too.
    ///
    /// A frame that shows the list with no row in it is blank, once the film has a row in any frame.
    public func readersPlace(in list: String, rows: Set<String>) -> FeelRun {
        var jumps = 0, shifts = 0, blankFrames = 0, followed = 0, framesWithRows = 0
        var jumped = 0.0, drift = 0.0, farthest = 0.0
        var reader: (key: String, top: Double)?
        var lost = false
        var framesWithoutList = 0
        var known: Set<String>?, mounted: Set<String> = []
        for frame in frames {
            guard let box = frame.seen.first(where: { $0.key == list })?.frame, box.height > 0 else {
                framesWithoutList += 1
                lost = lost || reader != nil
                reader = nil
                continue
            }
            let here = frame.seen.filter { rows.contains($0.key) && $0.frame.height > 0 }
            guard !here.isEmpty else {
                blankFrames += 1
                lost = lost || reader != nil
                reader = nil
                continue
            }
            framesWithRows += 1
            let keys = Set(here.map(\.key))
            if let known { mounted.formUnion(keys.subtracting(known)) } else { known = keys }

            if let was = reader, let now = here.first(where: { $0.key == was.key }) {
                followed += 1
                let move = Double(now.frame.minY - box.minY) - was.top
                if abs(move) >= 100 { jumps += 1; jumped += abs(move) }
                if abs(move) >= 8 { shifts += 1 }
                drift += move
                farthest = max(farthest, abs(drift))
            } else if reader != nil {
                lost = true
            }
            let inView = here.filter { $0.frame.maxY >= box.minY && $0.frame.minY <= box.maxY }
            reader = inView.min { abs($0.frame.midY - box.midY) < abs($1.frame.midY - box.midY) }.map { ($0.key, Double($0.frame.minY - box.minY)) }
            let points = (1...5).map { CGPoint(x: box.midX, y: box.minY + box.height * CGFloat($0) / 6) }
            if !points.contains(where: { point in inView.contains { $0.frame.minY <= point.y && point.y < $0.frame.maxY } }) { blankFrames += 1 }
        }
        var run = FeelRun(settled: stalledAt == nil && restsAtTheEnd(rows))
        if framesWithRows == 0 {
            for name in ["blankFrames", "rowsMounted"] { run.unmeasured[name] = "no frame held \"\(list)\" with a row in it" }
        } else {
            run.measures = ["rowsMounted": Double(mounted.count)]
            if framesWithoutList == 0 {
                run.measures["blankFrames"] = Double(blankFrames)
            } else {
                run.unmeasured["blankFrames"] = "\"\(list)\" was not on screen in \(framesWithoutList) of \(frames.count) frames"
            }
        }
        if lost || followed == 0 {
            let why = lost ? "the reader's row left the list, so how far it moved is unknown" : "the reader's row was never followed from one frame to the next"
            for name in ["jumps", "shifts", "anchorShiftPx", "anchorMovePx"] { run.unmeasured[name] = why }
        } else {
            run.measures.merge(["jumps": Double(jumps), "shifts": Double(shifts), "anchorShiftPx": jumped.rounded(), "anchorMovePx": round1(farthest)]) { $1 }
        }
        return run
    }

    /// Whether no row moved in the film's last 0.3 seconds.
    private func restsAtTheEnd(_ rows: Set<String>) -> Bool {
        guard let last = frames.last, let first = frames.first, last.t - first.t >= 0.3 else { return false }
        let places = Dictionary(last.seen.filter { rows.contains($0.key) }.map { ($0.key, $0.frame) }) { $1 }
        return frames.reversed().prefix { last.t - $0.t <= 0.3 }.allSatisfy { frame in
            frame.seen.allSatisfy { seen in places[seen.key].map { Self.distance($0, seen.frame) <= 0.5 } ?? !rows.contains(seen.key) }
        }
    }
}
