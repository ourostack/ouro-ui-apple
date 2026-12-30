package import CoreGraphics

/// A movement carries on when interrupted, under motion and chrome never surprise: told to go somewhere else halfway, it
/// goes there from where it is drawn, and one that goes on the same way keeps its speed.
///
/// The rule is the one Smooth's motion crate tests (`interrupting_does_not_jump`, https://github.com/fursonek/smooth).
/// It is judged on what each frame drew, over the time the frame took, so a slow machine's fewer frames read as the same
/// movement. A movement that turns back must shed its speed, and a spring does it within 50 ms, so only its place is judged.
extension FeelFilm {
    private struct Step {
        var start: Double, end: Double
        var from: CGRect, to: CGRect
        var time: Double { end - start }
        var length: Double { FeelFilm.distance(from, to) }
        var speed: Double { length / time }
        /// How far `other` goes the way this one does, in points; less than zero is back.
        func along(_ other: Step) -> Double {
            func way(_ s: Step) -> [Double] {
                [s.to.minX - s.from.minX, s.to.minY - s.from.minY, s.to.maxX - s.from.maxX, s.to.maxY - s.from.maxY].map(Double.init)
            }
            func dot(_ a: [Double], _ b: [Double]) -> Double { zip(a, b).map { $0 * $1 }.reduce(0, +) }
            return dot(way(self), way(other)) / dot(way(self), way(self)) * length
        }
    }

    /// Whether it is far enough on its way to interrupt: every frame moved it, for three frames and 0.045 s or more, by 8 pt
    /// or more. A press only shrinks a control about its middle by a few percent, which is 9 pt on a wide one, so that doesn't
    /// count. It looks back 0.1 s, or three frames where a busy simulator draws them slower than that.
    package static func isUnderWay(_ places: [(t: Double, frame: CGRect)]) -> Bool {
        guard let last = places.last else { return false }
        var start = places.count - 1
        while start > 0, last.t - places[start - 1].t <= 0.1 || places.count - start < 3,
              distance(places[start - 1].frame, places[start].frame) > 0.1 { start -= 1 }
        let from = places[start].frame, to = last.frame
        let pressed = abs(from.midX - to.midX) < 1 && abs(from.midY - to.midY) < 1
            && min(from.width, to.width) >= 0.94 * max(from.width, to.width)
            && min(from.height, to.height) >= 0.94 * max(from.height, to.height)
        return places.count - start >= 3 && last.t - places[start].t > 0.045 && distance(from, to) >= 8 && !pressed
    }

    /// Whether something going from `start` to `end` passes `place` on its way.
    private static func passes(_ place: CGRect, from start: CGRect, to end: CGRect) -> Bool {
        [\CGRect.minX, \.minY, \.maxX, \.maxY].allSatisfy {
            let (a, b) = (start[keyPath: $0], end[keyPath: $0])
            return place[keyPath: $0] >= min(a, b) - 0.1 && place[keyPath: $0] <= max(a, b) + 0.1
        }
    }

    /// Judges a film the app recorded while something interrupted `key` (``interruptedAt``). A frame may move it half as
    /// far again as its speed that way just before or after explains, over a frame more than it took, and `limit` points
    /// besides: further is a jump. Going on the same way, it never falls below a third of its speed only to pick it up again.
    public func keepsMoving(_ key: String, limit: Double = 8) -> FeelResult {
        func result(_ findings: [FeelFinding], _ measures: [String: Double] = [:]) -> FeelResult {
            timed(.judged(check: FeelCheck.movementCarriesOn.name, passing: "\"\(key)\" carried on from where it was when it was interrupted",
                          failing: { _ in "\"\(key)\" did not carry on when it was interrupted" }, measures: measures, findings: findings))
        }
        if let stall = stall() { return result([stall]) }
        // Off the window counts too, since a jump can end there.
        var track = frames.compactMap { f in f.seen.first { $0.key == key }.map { (t: f.t, frame: $0.frame) } }
        if track.isEmpty { return result([.couldNotCheck("nothing that draws \"\(key)\" was seen moving")]) }
        guard let cut = interruptedAt else { return result([.couldNotCheck("\"\(key)\" was never interrupted while it moved")]) }

        // A busy simulator can show an old frame once more, exactly where it was as it turned, and then carry on. It can drift
        // on a point or so after it is interrupted, so that is anywhere it was drawn within `limit` of its place then.
        // Once only, for one frame: any more is a flicker, and one back where the movement set off from is a jump.
        if let turned = track.last(where: { $0.t <= cut })?.frame,
           let old = track.indices.dropFirst(2).dropLast().first(where: { i in
               let old = track[i].frame
               return track[i].t > cut && Self.distance(old, turned) <= limit && Self.distance(track[i - 1].frame, old) > 0.1
                   && Self.distance(track[i + 1].frame, old) > 0.1 && track[i + 1].t - track[i].t < 0.05
                   && track[..<(i - 1)].contains { track[i].t - $0.t <= 0.1 && $0.t <= cut + 0.05 && Self.distance($0.frame, old) < 0.1 }
           }) { track.remove(at: old) }

        // As a movement comes to rest, the simulator can report a place late, for one frame that the screen never shows: the
        // place it skipped on its way, 6 to 21 pt back. Once only, within 1 pt of rest, and only where the movement skipped one:
        // a step half as long again as those around it, in no more than a frame's time. Anywhere else is a jump.
        if let end = track.last?.frame {
            let strays = track.indices.dropFirst().dropLast().filter { i in
                track[i].t > cut && Self.distance(track[i - 1].frame, end) < 1 && Self.distance(track[i + 1].frame, end) < 1
                    && Self.distance(track[i].frame, end) > 1 && track[i + 1].t - track[i - 1].t < 0.1
                    && track[..<i].indices.dropFirst(2).dropLast().contains { j in
                        let skipped = Self.distance(track[j - 1].frame, track[j].frame)
                        return track[j - 1].t > cut && track[j].t - track[j - 1].t < 0.03
                            && skipped >= 1.5 * Self.distance(track[j - 2].frame, track[j - 1].frame)
                            && skipped >= 1.5 * Self.distance(track[j].frame, track[j + 1].frame)
                            && Self.passes(track[i].frame, from: track[j - 1].frame, to: track[j].frame)
                    }
            }
            if strays.count == 1 { track.remove(at: strays[0]) }
        }

        // From one place to the next. SwiftUI can draw one place for a few frames, then where the movement has got to, so
        // a step lasts from when its place was first drawn.
        var steps: [Step] = []
        var since = track[0]
        for next in track.dropFirst() where Self.distance(since.frame, next.frame) > 0.1 {
            steps.append(Step(start: since.t, end: next.t, from: since.frame, to: next.frame))
            since = next
        }
        guard let first = steps.firstIndex(where: { $0.end > cut }), first > 0, steps[first - 1].end >= cut - 0.1 else {
            return result([.couldNotCheck("\"\(key)\" was not seen moving both before and after it was interrupted: it didn't move, or it was gone at once")])
        }

        var findings: [FeelFinding] = []
        for i in first..<steps.count {
            let step = steps[i]
            // A slow frame can draw the time the one before it missed. What was held any longer proves nothing.
            let held = step.time + max(0, steps[i - 1].time - 1.0 / 60)
            let speed = [i - 1, i + 1].filter { $0 < steps.count && steps[$0].along(step) > 0 }.map { steps[$0].speed }.max() ?? 0
            guard step.length > speed * 1.5 * (min(held, 0.1) + 1.0 / 60) + limit else { continue }
            let at = "\(FeelResult.number(round3(step.end - cut))) s after it was interrupted"
            findings.append(held < 0.075
                ? FeelFinding(what: "\"\(key)\" jumped \(FeelResult.number(round3(step.length))) pt \(at)")
                : .couldNotCheck("\"\(key)\" was drawn in one place for \(FeelResult.number(round3(held))) s, \(at), too long to tell a jump from a busy machine"))
        }

        // Its speed the same way until it gets there, over at least 50 ms at a time.
        let before = steps[first - 1], had = before.speed, end = steps[steps.count - 1]
        var slowest = Double.infinity
        for i in first..<steps.count where findings.isEmpty {
            guard before.along(Step(start: 0, end: 1, from: steps[i].from, to: end.to)) > limit,
                  let to = steps[i...].first(where: { $0.end - steps[i].start >= 0.05 }) else { break }
            let whole = Step(start: steps[i].start, end: to.end, from: steps[i].from, to: to.to)
            let speed = before.along(whole) / whole.time
            slowest = min(slowest, speed)
            if slowest < had / 3, speed > had / 2 {
                // Standing still is drawn every frame; a frozen app draws nothing.
                let frozen = zip(track, track.dropFirst()).filter { $1.t > cut }.map { $1.t - $0.t }.max() ?? 0
                findings.append(frozen > 0.049
                    ? .couldNotCheck("the app drew nothing for \(FeelResult.number(round3(frozen))) s while \"\(key)\" moved")
                    : FeelFinding(what: "\"\(key)\" lost its speed and picked it up again: \(Int(had)) pt/s when it was interrupted, "
                        + "\(Int(max(0, slowest))) after"))
            }
        }
        return result(findings, ["speed": Double(Int(had)), "frames": Double(track.count)])
    }
}
