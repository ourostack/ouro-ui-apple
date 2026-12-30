import Foundation

// Port of ouro-ui-core's src/turn.mts. Turn is a preview; its cases are pinned in core-provenance.json.
enum OuroTurn {
    struct Turning: Equatable {
        var rotation: Double
        var speed: Double
        var angle: Double
        var at: Double
    }

    static let friction = 0.18
    static let fastest = 2_400.0
    static let slowest = 40.0
    static let heldFor = 0.08
    static let tapWithin = 8.0
    static let springResponse = 0.38
    static let springDamping = 0.55
    static let reducedFor = 0.15

    private static func wrap(_ index: Int, count: Int) -> Int {
        ((index % count) + count) % count
    }

    private static func short(_ angle: Double) -> Double {
        angle - 360 * (angle / 360).rounded()
    }

    static func place(index: Int, count: Int) -> (angle: Double, x: Double, y: Double) {
        let angle = Double(index) * 360 / Double(count)
        let radians = angle * .pi / 180
        return (angle, sin(radians), -cos(radians))
    }

    static func angleOf(x: Double, y: Double) -> Double {
        atan2(x, -y) * 180 / .pi
    }

    static func onTop(rotation: Double, count: Int) -> Int {
        wrap(Int((-rotation * Double(count) / 360).rounded()), count: count)
    }

    static func under(angle: Double, rotation: Double, count: Int) -> Int {
        wrap(Int(((angle - rotation) * Double(count) / 360).rounded()), count: count)
    }

    static func nearestStop(rotation: Double, count: Int) -> Double {
        (rotation * Double(count) / 360).rounded() * 360 / Double(count)
    }

    static func stopFor(index: Int, rotation: Double, count: Int) -> Double {
        nearestStop(rotation: rotation + short(-Double(index) * 360 / Double(count) - rotation), count: count)
    }

    static func grab(rotation: Double, angle: Double, at: Double) -> Turning {
        Turning(rotation: rotation, speed: 0, angle: angle, at: at)
    }

    static func follow(_ turning: Turning, angle: Double, at: Double) -> Turning {
        let moved = short(angle - turning.angle)
        let time = max(at - turning.at, 1 / 240)
        let kept = pow(0.6, time * 60)
        return Turning(rotation: turning.rotation + moved,
                       speed: turning.speed * kept + moved / time * (1 - kept),
                       angle: angle, at: at)
    }

    static func coast(_ turning: Turning, time: Double) -> Double {
        let start = max(-fastest, min(fastest, turning.speed))
        return turning.rotation + start * (pow(friction, time) - 1) / log(friction)
    }

    static func release(_ turning: Turning, at: Double, count: Int, reduced: Bool = false)
        -> (rest: Double, stopsAt: Double, coastFor: Double) {
        let speed = min(abs(turning.speed), fastest)
        let flicked = !reduced && at - turning.at <= heldFor && speed > slowest
        let coastFor = flicked ? log(slowest / speed) / log(friction) : 0
        let stopsAt = coast(turning, time: coastFor)
        return (nearestStop(rotation: stopsAt, count: count), stopsAt, coastFor)
    }

    /// How far along Turn's spring is, from 0 to 1 and a little past it, this long after it left at rest.
    static func spring(_ time: Double) -> Double {
        let omega = 2 * Double.pi / springResponse
        let damped = omega * (1 - springDamping * springDamping).squareRoot()
        return 1 - exp(-springDamping * omega * time) * (cos(damped * time) + springDamping * omega / damped * sin(damped * time))
    }

    /// The most Turn's spring can still be from its stop, as a share of where it began.
    static func swing(_ time: Double) -> Double {
        exp(-springDamping * 2 * Double.pi / springResponse * time) / (1 - springDamping * springDamping).squareRoot()
    }

    /// How far along the reduced-motion ease is, from 0 to 1.
    static func ease(_ time: Double) -> Double {
        let share = min(max(time / reducedFor, 0), 1)
        return 1 - (1 - share) * (1 - share)
    }
}
