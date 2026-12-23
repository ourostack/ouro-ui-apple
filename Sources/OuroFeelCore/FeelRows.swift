public import CoreGraphics

/// Rows keep one rhythm, under the content is the canvas: from one row's words or picture to the next is the same
/// distance all the way down a list.
///
/// From a recipe of Spoonjoy's, 2026-10-11: rows had a minimum height and no padding, so an ingredient whose words
/// wrapped filled its row and sat close to its neighbours. Ouro check's `uneven-rows` holds web pages to the same.
public enum FeelRows {
    /// How far a gap may be from the list's usual one: this many points, or this share of the usual gap if that is more.
    /// The share leaves room for letters that reach above or below the line, and catches a wrapped row that fills a
    /// 44 pt minimum height: about 20 pt from its neighbour's letters, where the other rows are about 31.
    public static let slack: CGFloat = 6, share: CGFloat = 0.3

    /// - Parameters:
    ///   - rows: what each row draws (its words and pictures, not its box), in the order they come down the screen.
    ///   - others: words that are in no row, such as a section's heading: rows with one between them are meant to part.
    public static func check(rows: [FeelElement], others: [CGRect] = []) -> FeelResult {
        let gaps = zip(rows, rows.dropFirst()).compactMap { above, row -> (row: FeelElement, gap: CGFloat)? in
            let parted = others.contains { $0.midY > above.frame.maxY && $0.midY < row.frame.minY }
            return parted || row.frame.minY < above.frame.maxY ? nil : (row, row.frame.minY - above.frame.maxY)
        }
        let usual = gaps.isEmpty ? 0 : gaps.map(\.gap).sorted()[gaps.count / 2]
        var findings = gaps.count < 3 ? [FeelFinding.couldNotCheck("it takes 4 rows, one under another, to tell a list's rhythm")] : []
        if findings.isEmpty {
            findings = gaps.filter { abs($0.gap - usual) > max(slack, usual * share) }.map {
                FeelFinding(what: "\"\($0.row.key)\" is \(FeelResult.number($0.gap.rounded())) pt from the row above it, where this list's rows are "
                    + "\(FeelResult.number(usual.rounded())) pt apart")
            }
        }
        return FeelResult.judged(check: FeelCheck.rowsKeepRhythm.name,
                                 passing: "\(rows.count) rows are \(FeelResult.number(usual.rounded())) pt apart",
                                 failing: { "\($0 == 1 ? "1 row is" : "\($0) rows are") out of step with the list" },
                                 measures: ["rows": Double(rows.count), "usual gap": Double(usual)], findings: findings)
    }
}
