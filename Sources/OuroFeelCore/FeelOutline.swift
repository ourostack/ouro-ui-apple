public import CoreGraphics

/// Curves meet smoothly, under the content is the canvas: where a drawn outline runs into or out of a curve, it either
/// carries straight on or turns a corner anyone can see was meant.
///
/// From Poopalz's teardrop (Ari, 2026-12-25: "sorta janky no?"), whose sides left its circle 24 degrees off the circle's
/// own direction. The outline itself is read, so no picture is judged; a unit test hands over each shape the app draws.
public enum FeelOutline {
    /// Turns between these, in degrees, look like a mistake: too much to be smooth, too little to be a corner. Our
    /// judgement, from the teardrop's 24 and its tip's 124, not a published figure.
    public static let kink: ClosedRange<CGFloat> = 5...50

    /// - Parameter shape: What the report calls it, such as "Teardrop".
    public static func check(_ path: CGPath, named shape: String) -> FeelResult {
        let joints = joints(in: path)
        var findings = joints.filter { $0.curved && kink.contains($0.turn) }.map {
            FeelFinding(what: "\(shape) bends \(FeelResult.number($0.turn.rounded())) degrees at (\(FeelResult.number(FeelTargets.round1($0.at.x))), "
                + "\(FeelResult.number(FeelTargets.round1($0.at.y)))), where a curve should carry straight on")
        }
        if joints.isEmpty { findings.append(.couldNotCheck("\(shape) has no two lines that meet")) }
        return FeelResult.judged(check: FeelCheck.curvesMeetSmoothly.name,
                                 passing: "\(shape)'s \(joints.count) joints are smooth or plainly corners",
                                 failing: { "\(shape) has \($0) \($0 == 1 ? "joint" : "joints") that look like a mistake" },
                                 measures: ["joints": Double(joints.count)], findings: findings)
    }

    struct Joint { var at: CGPoint, turn: CGFloat, curved: Bool }
    private struct Piece { var start: CGPoint, end: CGPoint, leaves: CGVector, arrives: CGVector, curved: Bool }

    static func joints(in path: CGPath) -> [Joint] {
        var joints: [Joint] = [], pieces: [Piece] = [], first = CGPoint.zero, at = CGPoint.zero
        func add(_ points: [CGPoint]) {
            let all = [at] + points
            at = all[all.count - 1]
            // A control point on top of an end gives no direction, so the next one along does.
            guard let leaves = all.dropFirst().lazy.compactMap({ direction(all[0], $0) }).first,
                  let arrives = all.dropLast().reversed().lazy.compactMap({ direction($0, all[all.count - 1]) }).first else { return }
            pieces.append(Piece(start: all[0], end: at, leaves: leaves, arrives: arrives, curved: points.count > 1))
        }
        func finish(closed: Bool) {
            for (a, b) in zip(pieces, pieces.dropFirst()) { joints.append(joint(a, b)) }
            if closed, pieces.count > 1 { joints.append(joint(pieces[pieces.count - 1], pieces[0])) }
            pieces = []
        }
        path.applyWithBlock { element in
            let p = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint: finish(closed: false); first = p[0]; at = p[0]
            case .addLineToPoint: add([p[0]])
            case .addQuadCurveToPoint: add([p[0], p[1]])
            case .addCurveToPoint: add([p[0], p[1], p[2]])
            case .closeSubpath: add([first]); finish(closed: true)
            @unknown default: break
            }
        }
        finish(closed: false)
        return joints
    }

    private static func joint(_ a: Piece, _ b: Piece) -> Joint {
        let cross = a.arrives.dx * b.leaves.dy - a.arrives.dy * b.leaves.dx, dot = a.arrives.dx * b.leaves.dx + a.arrives.dy * b.leaves.dy
        return Joint(at: a.end, turn: abs(atan2(cross, dot)) * 180 / .pi, curved: a.curved || b.curved)
    }

    private static func direction(_ a: CGPoint, _ b: CGPoint) -> CGVector? {
        let d = CGVector(dx: b.x - a.x, dy: b.y - a.y)
        return hypot(d.dx, d.dy) > 0.01 ? d : nil
    }
}
