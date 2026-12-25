import SwiftUI
import Testing
@testable import OuroFeelCore

@Suite struct FeelOutlineTests {
    /// Poopalz's teardrop: at f78ce89 its sides leave the circle at an angle, and as redrawn they set off along it.
    private func teardrop(redrawn: Bool) -> CGPath {
        let r: CGFloat = 50, c = CGPoint(x: 50, y: 50), spread: CGFloat = (redrawn ? 36 : 32) * .pi / 180, reach = 1.25 * r
        let out = sin(spread) * r, y = c.y - cos(spread) * r, tip = CGPoint(x: c.x, y: c.y - reach)
        var path = Path()
        path.move(to: CGPoint(x: c.x + out, y: y))
        path.addArc(center: c, radius: r, startAngle: .radians(-.pi / 2 + spread), endAngle: .radians(-.pi / 2 - spread + 2 * .pi), clockwise: false)
        if redrawn {
            let run = tan(spread) * r / 2, dx = cos(spread) * run, up = sin(spread) * run
            path.addCurve(to: tip, control1: CGPoint(x: c.x - out + dx, y: y - up), control2: CGPoint(x: tip.x - 0.112 * r, y: tip.y + 0.16 * r))
            path.addCurve(to: CGPoint(x: c.x + out, y: y), control1: CGPoint(x: tip.x + 0.112 * r, y: tip.y + 0.16 * r), control2: CGPoint(x: c.x + out - dx, y: y - up))
        } else {
            path.addQuadCurve(to: tip, control: CGPoint(x: c.x - out * 0.35, y: y - (reach - r) * 0.2))
            path.addQuadCurve(to: CGPoint(x: c.x + out, y: y), control: CGPoint(x: c.x + out * 0.35, y: y - (reach - r) * 0.2))
        }
        path.closeSubpath()
        return path.cgPath
    }

    @Test func aTeardropWhoseSidesLeaveItsCircleAtAnAngleFails() {
        let result = FeelOutline.check(teardrop(redrawn: false), named: "Teardrop")
        #expect(!result.passed)
        #expect(result.findings.count == 2, "\(result.text)")
        #expect(result.findings.allSatisfy { $0.what.contains("bends 24 degrees") }, "\(result.text)")
    }

    @Test func aTeardropWhoseSidesCarryTheCircleOnPassesWithItsPoint() {
        let result = FeelOutline.check(teardrop(redrawn: true), named: "Teardrop")
        #expect(result.passed, "\(result.text)")
    }

    @Test(arguments: [
        ("circle", Circle().path(in: CGRect(x: 0, y: 0, width: 80, height: 80))),
        ("ellipse", Ellipse().path(in: CGRect(x: 0, y: 0, width: 160, height: 40))),
        ("squircle", RoundedRectangle(cornerRadius: 18, style: .continuous).path(in: CGRect(x: 0, y: 0, width: 200, height: 60))),
        ("tight squircle", RoundedRectangle(cornerRadius: 30, style: .continuous).path(in: CGRect(x: 0, y: 0, width: 62, height: 60))),
        ("pill", Capsule(style: .continuous).path(in: CGRect(x: 0, y: 0, width: 200, height: 44))),
        ("ring slice", Path { p in
            p.addArc(center: .zero, radius: 90, startAngle: .degrees(0), endAngle: .degrees(60), clockwise: false)
            p.addArc(center: .zero, radius: 40, startAngle: .degrees(60), endAngle: .degrees(0), clockwise: true)
            p.closeSubpath()
        }),
        ("octagon", Path { p in
            p.addLines((0..<8).map { CGPoint(x: 50 * cos(CGFloat($0) * .pi / 4), y: 50 * sin(CGFloat($0) * .pi / 4)) })
            p.closeSubpath()
        }),
    ] as [(String, Path)])
    func smoothShapesAndPlainCornersPass(_ name: String, _ path: Path) {
        let result = FeelOutline.check(path.cgPath, named: name)
        #expect(result.passed, "\(result.text)")
    }

    @Test func nothingDrawnIsNotAPass() {
        let result = FeelOutline.check(CGMutablePath(), named: "Nothing")
        #expect(!result.passed)
        #expect(result.findings.allSatisfy { $0.unchecked })
    }
}
