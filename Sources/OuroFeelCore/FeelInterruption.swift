import CoreGraphics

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
    }

    /// Judges a film the app recorded while something interrupted `key` (``interruptedAt``): no frame moved it more than
    /// `limit` points further than its speed on either side explains or away from both movements, and going on the same way it never fell below a
    /// third of its speed only to pick it up again.
    public func keepsMoving(_ key: String, limit: Double = 8) -> FeelResult {
        func result(_ findings: [FeelFinding], _ measures: [String: Double] = [:]) -> FeelResult {
            timed(.judged(check: FeelCheck.movementCarriesOn.name, passing: "\"\(key)\" carried on from where it was when it was interrupted",
                          failing: { _ in "\"\(key)\" did not carry on when it was interrupted" }, measures: measures, findings: findings))
        }
        if let stall = stall() { return result([stall]) }
        // Off the window counts too, since a jump can end there.
        let track = frames.compactMap { f in f.seen.first { $0.key == key }.map { (t: f.t, frame: $0.frame) } }
        if track.isEmpty { return result([.couldNotCheck("nothing that draws \"\(key)\" was seen moving")]) }
        guard let cut = interruptedAt else { return result([.couldNotCheck("\"\(key)\" was never interrupted while it moved")]) }

        // From one place to the next. SwiftUI can draw one place for a few frames, then where the movement has got to, so
        // a step lasts from when its place was first drawn; a rest before a movement is not part of the movement.
        var steps: [Step] = []
        var since = track[0]
        for (last, next) in zip(track, track.dropFirst()) where Self.distance(since.frame, next.frame) > 0.1 {
            let rested = since.t > cut && last.t - since.t > 0.5
            steps.append(Step(start: rested ? last.t : since.t, end: next.t, from: since.frame, to: next.frame))
            since = next
        }
        guard let first = steps.firstIndex(where: { $0.end > cut }), first > 0, steps[first - 1].end >= cut - 0.1, let end = steps.last?.to else {
            return result([.couldNotCheck("\"\(key)\" was not seen moving both before and after it was interrupted")])
        }

        let before = steps[first - 1]
        // How far from one place to another along the way it was going.
        let way = [before.to.minX - before.from.minX, before.to.minY - before.from.minY, before.to.maxX - before.from.maxX, before.to.maxY - before.from.maxY]
        let size = way.map { $0 * $0 }.reduce(0, +)
        func along(_ a: CGRect, _ b: CGRect) -> Double {
            zip(way, [b.minX - a.minX, b.minY - a.minY, b.maxX - a.maxX, b.maxY - a.maxY]).map { Double($0 * $1) }.reduce(0, +) / Double(size) * before.length
        }
        var findings: [FeelFinding] = []
        for i in first..<steps.count {
            let step = steps[i]
            // The frame after a slow one can draw the time that one missed.
            let owed = i > first ? max(0, steps[i - 1].time - 1.0 / 60) : 0
            let speed = max(steps[i - 1].speed, i + 1 < steps.count ? steps[i + 1].speed : 0, i <= first + 1 ? before.speed : 0)
            // Half as fast again, for a spring picking up speed, and a frame more, for a place read late.
            func explained(_ time: Double) -> Double { speed * 1.5 * (time + 1.0 / 60) + limit }
            let at = "\(FeelResult.number(round3(step.end - cut))) s after it was interrupted"
            // Away from where it was going, and from where it ends up: neither movement goes there, however long the frame.
            let astray = i == first && along(step.from, step.to) < -limit && along(step.from, end) > -limit
            if astray || step.length > explained(step.time + owed) {
                findings.append(FeelFinding(what: "\"\(key)\" jumped \(FeelResult.number(round3(step.length))) pt \(at)"))
            } else if step.length > explained(min(step.time + owed, 0.1)) {
                findings.append(.couldNotCheck("\"\(key)\" was drawn in one place for \(FeelResult.number(round3(step.time))) s, \(at), "
                    + "too long to tell a jump from a busy machine"))
            }
        }

        // Its speed the same way, over at least 50 ms at a time.
        let had = before.speed
        if findings.isEmpty, along(steps[first].from, end) > limit {
            let speeds = (first..<steps.count).compactMap { i -> Double? in
                guard let j = (i..<steps.count).first(where: { steps[$0].end - steps[i].start >= 0.05 }) else { return nil }
                return along(steps[i].from, steps[j].to) / (steps[j].end - steps[i].start)
            }
            var slowest = Double.infinity
            for speed in speeds {
                slowest = min(slowest, speed)
                if slowest < had / 3, speed > had / 2 {
                    findings.append(FeelFinding(what: "\"\(key)\" lost its speed and picked it up again: \(Int(had)) pt/s when it was interrupted, "
                        + "\(Int(max(0, slowest))) after"))
                    break
                }
            }
        }
        // What a frozen app draws next is where the movement has got to by then, so it proves nothing.
        var frozen = 0.0
        for (last, next) in zip(track, track.dropFirst()) where last.t >= cut - 0.1 && last.t < steps[steps.count - 1].end {
            frozen = max(frozen, next.t - last.t)
        }
        if !findings.isEmpty, frozen > 0.1 {
            findings = [.couldNotCheck("the app drew nothing for \(FeelResult.number(round3(frozen))) s while \"\(key)\" moved")]
        }
        return result(findings, ["speed": Double(Int(had)), "frames": Double(track.count)])
    }
}
