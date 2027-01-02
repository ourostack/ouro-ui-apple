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
        /// When `from` was last drawn, where it was drawn for a few frames.
        var left = 0.0
        var time: Double { end - start }
        var length: Double { FeelFilm.distance(from, to) }
        var speed: Double { length / time }
        /// How far it goes in a frame: a step from a place drawn for one frame too many skipped a place, so it covers two.
        var pace: Double { left > start && left - start < 0.03 ? length / 2 : length }
        /// How far `other` goes the way this one does, in points; less than zero is back.
        func along(_ other: Step) -> Double {
            func way(_ s: Step) -> [Double] {
                [s.to.minX - s.from.minX, s.to.minY - s.from.minY, s.to.maxX - s.from.maxX, s.to.maxY - s.from.maxY].map(Double.init)
            }
            func dot(_ a: [Double], _ b: [Double]) -> Double { zip(a, b).map { $0 * $1 }.reduce(0, +) }
            return dot(way(self), way(other)) / dot(way(self), way(self)) * length
        }
    }

    /// The longest between two frames, in seconds, that still counts as every frame drawn.
    private static let drawnWithin = 0.049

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

    /// From one place to the next. SwiftUI can draw one place for a few frames, then where the movement has got to, so a step
    /// lasts from when its place was first drawn. With `stopsApart`, a place drawn for longer than 0.075 s, in five frames or
    /// more and none of them late, is where it stood still: that is a step of its own, of no length, and the next one lasts only
    /// from the last frame there.
    private static func steps(_ track: ArraySlice<(t: Double, frame: CGRect)>, stopsApart: Bool = false) -> [Step] {
        var steps: [Step] = [], since = track.startIndex
        for i in track.indices.dropFirst() where distance(track[since].frame, track[i].frame) > 0.1 {
            let place = track[since].frame, left = track[i - 1].t
            var start = track[since].t
            if stopsApart {
                var stood = i - 1
                while stood > since, track[stood].t - track[stood - 1].t <= drawnWithin { stood -= 1 }
                if i - 1 - stood >= 4, left - track[stood].t > 0.075 {
                    if stood > since { steps.append(Step(start: start, end: track[stood].t, from: place, to: place)) }
                    steps.append(Step(start: track[stood].t, end: left, from: place, to: place))
                    start = left
                }
            }
            steps.append(Step(start: start, end: track[i].t, from: place, to: track[i].frame, left: left))
            since = i
        }
        return steps
    }

    /// Whether something going from `start` to `end` passes `place` on its way.
    private static func passes(_ place: CGRect, from start: CGRect, to end: CGRect) -> Bool {
        [\CGRect.minX, \.minY, \.maxX, \.maxY].allSatisfy {
            let (a, b) = (start[keyPath: $0], end[keyPath: $0])
            return place[keyPath: $0] >= min(a, b) - 0.1 && place[keyPath: $0] <= max(a, b) + 0.1
        }
    }

    /// Whether frame `i` is out of place, by up to three times `limit`, between two at `rest` that are a frame or so apart.
    private static func isOdd(_ i: Int, in track: [(t: Double, frame: CGRect)], at rest: CGRect, limit: Double) -> Bool {
        let away = distance(track[i].frame, rest)
        return distance(track[i - 1].frame, rest) < 1 && distance(track[i + 1].frame, rest) < 1
            && away > 1 && away <= 3 * limit && track[i + 1].t - track[i - 1].t < 0.1
    }

    /// The step that skipped `place` as the movement last went by it, and how far it usually went in a frame around then.
    private static func skipped(_ place: CGRect, on way: [Step], after cut: Double) -> (step: Step, usual: Double)? {
        guard let j = way.lastIndex(where: { passes(place, from: $0.from, to: $0.to) }), j > 0, j + 1 < way.count else { return nil }
        let step = way[j], next = way[j + 1].pace
        let usual = step.pace < step.length ? next : max(way[j - 1].pace, next)
        guard step.start > cut, step.end - step.left < 0.03, step.length >= 1.5 * usual,
              distance(place, step.from) > 0.1, distance(place, step.to) > 0.1 else { return nil }
        return (step, usual)
    }

    /// The track with each place the simulator reported late put back where the frame before it was, for the checks that ask
    /// whether something at rest moved. The rule is ``keepsMoving(_:limit:)``'s: one frame, once each time it comes to rest,
    /// at a place it skipped on its way there. Here it must also be seen to stay for 0.1 s after, and the skip must be within the
    /// last second and at most four times the usual step, as nothing else in these checks would catch a hard cut.
    static func withoutLateFrames(_ track: [(t: Double, frame: CGRect)], limit: Double = 8) -> [(t: Double, frame: CGRect)] {
        var track = track
        for i in track.indices.dropFirst().dropLast() where distance(track[i - 1].frame, track[i + 1].frame) < 2 {
            guard let still = track.indices[(i + 1)...].first(where: { j in
                track[track.count - 1].t - track[j].t > 0.09 && track[j...].prefix { $0.t - track[j].t <= 0.1 }.allSatisfy { distance($0.frame, track[j].frame) <= 0.1 }
            }) else { continue }
            let rest = track[still].frame
            func isNear(_ place: CGRect) -> Bool { distance(place, rest) <= 3 * limit }
            guard isOdd(i, in: track, at: rest, limit: limit), track[(i + 1)...still].allSatisfy({ distance($0.frame, rest) < 1 }) else { continue }
            let came = track[..<i].lastIndex { !isNear($0.frame) } ?? 0, left = track[i...].firstIndex { !isNear($0.frame) } ?? track.count - 1
            guard (came + 1..<left).filter({ isOdd($0, in: track, at: rest, limit: limit) }).count == 1,
                  let (step, usual) = skipped(track[i].frame, on: steps(track[..<i]), after: -.infinity),
                  track[i].t - step.end <= 1, step.length <= 4 * usual else { continue }
            track[i].frame = track[i - 1].frame
        }
        return track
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

        // A busy simulator can show an old frame once more, exactly where it was as it turned, and then carry on. That is where
        // it was interrupted, or, within `limit` of it, the furthest it drifted on to or the first place on its way back.
        // Once only, for one frame: any more is a flicker, and one back anywhere else is a jump.
        if let cutAt = track.lastIndex(where: { $0.t <= cut }) {
            let turned = track[cutAt].frame
            let before = track.last { $0.t < cut && Self.distance($0.frame, turned) > 0.1 }?.frame
            func onward(from old: CGRect, to next: CGRect) -> Double {
                before.map { Step(start: 0, end: 1, from: $0, to: turned).along(Step(start: 0, end: 1, from: old, to: next)) } ?? 0
            }
            if let again = track.indices.dropFirst(2).dropLast().first(where: { i in
                let (old, last, next) = (track[i].frame, track[i - 1].frame, track[i + 1].frame)
                guard track[i].t > cut, track[i + 1].t - track[i].t < 0.05, Self.distance(last, old) > 0.1, Self.distance(next, old) > 0.1 else { return false }
                if Self.distance(old, turned) < 0.1 {
                    return track[..<(i - 1)].contains { track[i].t - $0.t <= 0.1 && Self.distance($0.frame, turned) < 0.1 }
                }
                guard Self.distance(old, turned) <= limit, onward(from: old, to: last) < 0, onward(from: old, to: next) < 0,
                      let drawn = track[..<(i - 1)].lastIndex(where: { Self.distance($0.frame, old) < 0.1 }),
                      track[drawn].t > cut, track[i].t - track[drawn].t <= 0.1,
                      let furthest = (cutAt..<i).max(by: { onward(from: turned, to: track[$0].frame) < onward(from: turned, to: track[$1].frame) }),
                      furthest <= drawn else { return false }
                let back = Self.steps(track[furthest...drawn]).count
                return back == 0 || back == 1 && drawn == i - 2
            }) { track.remove(at: again) }
        }

        // As a movement comes to rest, the simulator can report a place late, for one frame that the screen never shows: one it
        // skipped as it last went by, 6 to 21 pt back. Once only, within 1 pt of rest, no further than three times `limit`, and
        // only between two places a frame apart, in a step half as long again as the pace around it, or as the pace after it where
        // the place it left was drawn for a frame too many, as the step before can have skipped a place too. Anywhere else is a jump.
        if let end = track.last?.frame {
            let strays = track.indices.dropFirst().dropLast().filter { track[$0].t > cut && Self.isOdd($0, in: track, at: end, limit: limit) }
            if strays.count == 1, Self.skipped(track[strays[0]].frame, on: Self.steps(track[..<strays[0]]), after: cut) != nil { track.remove(at: strays[0]) }
        }

        let steps = Self.steps(track[...], stopsApart: true)
        guard let first = steps.firstIndex(where: { $0.end > cut }), let before = steps[..<first].last(where: { $0.length > 0 }),
              before.end >= cut - 0.1 else {
            return result([.couldNotCheck("\"\(key)\" was not seen moving both before and after it was interrupted: it didn't move, or it was gone at once")])
        }

        var findings: [FeelFinding] = []
        for i in first..<steps.count {
            let step = steps[i]
            // A slow frame can draw the time the one before it missed, unless that was spent standing still. What was held any
            // longer proves nothing, and nor does a late frame after it stood still: it can have set off meanwhile.
            let stood = steps[i - 1].length == 0
            let held = step.time + (stood ? 0 : max(0, steps[i - 1].time - 1.0 / 60))
            let speed = [i - 1, i + 1].filter { $0 < steps.count && steps[$0].along(step) > 0 }.map { steps[$0].speed }.max() ?? 0
            func isTooFar(at speed: Double) -> Bool { step.length > speed * 1.5 * (min(held, 0.1) + 1.0 / 60) + limit }
            guard isTooFar(at: speed) else { continue }
            // What a late frame drew can be old, so it seems slower than it was: its speed is also measured with the step before it.
            var fastest = speed
            if i > 1, steps[i - 1].time > 1.5 / 60, steps[i - 2].along(steps[i - 1]) > 0, steps[i - 1].along(step) > 0 {
                fastest = (steps[i - 2].length + steps[i - 1].length) / (steps[i - 1].end - steps[i - 2].start)
            }
            let at = "\(FeelResult.number(round3(step.end - cut))) s after it was interrupted"
            findings.append(held < (stood ? Self.drawnWithin : 0.075) && isTooFar(at: fastest)
                ? FeelFinding(what: "\"\(key)\" jumped \(FeelResult.number(round3(step.length))) pt \(at)")
                : .couldNotCheck("\"\(key)\" was drawn in one place for \(FeelResult.number(round3(held))) s, \(at), too long to tell a jump from a busy machine"))
        }

        // Its speed the same way until it gets there, over at least 50 ms at a time.
        let had = before.speed, end = steps[steps.count - 1]
        // The app can draw nothing for a moment, then a place from before the wait, and get to where it should be only a frame
        // later. So the two are measured together where the second was a catch-up and they kept more than half its speed. Being
        // slow before the wait still counts, and a longer wait proves nothing.
        func caughtUp(after i: Int) -> Step? {
            guard i + 1 < steps.count, steps[i].time > 0.049, steps[i].time < 0.075, steps[i + 1].time < 0.049,
                  before.along(steps[i + 1]) / steps[i + 1].time > had * 1.5,
                  !track.contains(where: { $0.t > steps[i].start && $0.t < steps[i].end }) else { return nil }
            let both = Step(start: steps[i].start, end: steps[i + 1].end, from: steps[i].from, to: steps[i + 1].to)
            return before.along(both) / both.time > had / 2 ? steps[i + 1] : nil
        }
        // Standing still is drawn every frame; a frozen app draws nothing. So only a stretch with its frames drawn shows a fault,
        // and one without them leaves it open, wherever else the app was late.
        var slowest = Double.infinity, slowestDrawn = Double.infinity, frozen = 0.0, unclear: FeelFinding?
        for i in first..<steps.count where findings.allSatisfy(\.unchecked) {
            guard before.along(Step(start: 0, end: 1, from: steps[i].from, to: end.to)) > limit,
                  let last = steps[i...].firstIndex(where: { $0.end - steps[i].start >= 0.05 }) else { break }
            let to = (last == i ? caughtUp(after: i) : nil) ?? steps[last]
            let whole = Step(start: steps[i].start, end: to.end, from: steps[i].from, to: to.to)
            let speed = before.along(whole) / whole.time
            let gap = zip(track, track.dropFirst()).filter { $1.t > whole.start && $0.t < whole.end }.map { $1.t - $0.t }.max() ?? 0
            slowest = min(slowest, speed)
            if speed < had / 3 { frozen = max(frozen, gap) }
            if gap <= Self.drawnWithin { slowestDrawn = min(slowestDrawn, speed) }
            guard speed > had / 2 else { continue }
            if slowestDrawn < had / 3 {
                findings.append(FeelFinding(what: "\"\(key)\" lost its speed and picked it up again: \(Int(had)) pt/s when it was interrupted, "
                    + "\(Int(max(0, slowestDrawn))) after"))
            } else if slowest < had / 3, unclear == nil {
                unclear = .couldNotCheck("the app drew nothing for \(FeelResult.number(round3(frozen))) s while \"\(key)\" moved")
            }
        }
        if findings.isEmpty, let unclear { findings.append(unclear) }
        return result(findings, ["speed": Double(Int(had)), "frames": Double(track.count)])
    }
}
