public import CoreGraphics

/// A sheet sits even, under the content is the canvas: what is in a sheet leaves the same room on both sides.
///
/// From Poopalz's news sheet on a shut iPhone Duo (2026-12-25, ouro-ui-apple#498): iOS keeps a strip down one side of the
/// screen for the clock, so what was in the sheet had 28 points on its left and 104 on its right, with the clock far above it.
public enum FeelSheetSides {
    /// How far apart the two sides may be, in points: our judgement of what still looks centred.
    public static let tolerance: CGFloat = 8
    /// A wider window's sheet is a column in its middle, which the window's sides say nothing about.
    static let widestPhone: CGFloat = 500

    /// `controls` and `words` are the frames of what is in the sheet, in the window's points. `clockBottom` is the lowest
    /// point of the clock and battery: a sheet that reaches up beside them keeps clear of them on purpose.
    public static func check(controls: [CGRect], words: [CGRect] = [], window: CGRect, clockBottom: CGFloat) -> FeelResult {
        // What fills the window is iOS's own cover behind the sheet.
        func inside(_ frames: [CGRect]) -> [CGRect] {
            frames.filter { !$0.isEmpty && $0.width < window.width - 1 && $0.minX >= window.minX && $0.maxX <= window.maxX }
        }
        let controls = inside(controls), all = controls + inside(words.filter { $0.height > FeelClear.unreadable })
        let wide = controls.filter { $0.width >= window.width / 2 }
        let top = all.map(\.minY).min() ?? 0
        let left = (all.map(\.minX).min() ?? 0) - window.minX, right = window.maxX - (all.map(\.maxX).max() ?? 0)
        var findings: [FeelFinding] = [], measures: [String: Double] = [:]
        if window.width > widestPhone {
            findings.append(.note("the window is wider than a phone's, so the sheet's sides were not judged"))
        } else if wide.isEmpty {
            // Short words and small buttons can sit at one side on purpose.
            findings.append(.note("nothing in the sheet runs from side to side, so its sides were not judged"))
        } else if fittedToTheirWords(wide), left - right <= tolerance {
            findings.append(.note("what is in the sheet ends where its words do, so its right side was not judged"))
        } else if top < clockBottom {
            findings.append(.note("the sheet reaches up beside the clock, so it keeps clear of it"))
        } else {
            measures = ["left": Double(left), "right": Double(right)]
            if abs(left - right) > tolerance {
                findings.append(FeelFinding(what: "what is in the sheet has \(FeelResult.number(FeelTargets.round1(left))) pt on its left and "
                    + "\(FeelResult.number(FeelTargets.round1(right))) on its right"))
            }
        }
        return FeelResult.judged(check: FeelCheck.sheetSitsEven.name, passing: "the sheet sits even",
                                 failing: { _ in "the sheet sits to one side" }, measures: measures, findings: findings)
    }

    /// Rows that all start at one place and each end somewhere else, such as a column of links: none shows where the
    /// sheet's right side is. It is no further in than the longest, so a left side with more room than that is still a fault.
    private static func fittedToTheirWords(_ rows: [CGRect]) -> Bool {
        let ends = rows.map(\.maxX).sorted()
        return rows.count > 1 && rows.allSatisfy { abs($0.minX - rows[0].minX) <= 1 } && zip(ends, ends.dropFirst()).allSatisfy { $1 - $0 > 1 }
    }
}
