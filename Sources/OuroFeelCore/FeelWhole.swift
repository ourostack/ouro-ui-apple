public import CoreGraphics

/// A line of words read off the picture of the screen, in the app's points.
public struct FeelReadLine: Codable, Equatable, Sendable {
    public var text: String
    public var frame: CGRect

    public init(text: String, frame: CGRect) {
        self.text = text
        self.frame = frame
    }
}

/// Words are whole, under the content is the canvas: no text on screen is cut short with an ellipsis its words don't have.
///
/// Accessibility gives a label in full however little of it is drawn, so this compares it with the picture: a line read
/// inside the label's frame that ends in "…" when the label holds none was cut by the layout. A line half scrolled past
/// the edge of its list is not judged: a sliver of letters can be read as dots.
public enum FeelWhole {
    public static func check(_ words: [FeelElement], labels: [String], lines: [FeelReadLine], window: CGRect, pose: String) -> FeelResult {
        let shown = zip(words, labels).filter { FeelCover.visible($0.0.frame, in: window) }
        var findings: [FeelFinding] = []
        for (word, label) in shown where !dotted(label) {
            let cut = lines.first { line in
                inside(line, word)
                    && line.text.trimmingSuffix(while: \.isWhitespace).hasEllipsis && !halfScrolled(line.frame, of: word)
            }
            if let cut {
                findings.append(FeelFinding(what: "text \"\(word.key)\" is cut short with an ellipsis at "
                    + "\(FeelLayout.describe(word.frame)) in \(pose), read as \"\(cut.text)\"", inferred: true))
            }
        }
        if shown.isEmpty { findings.append(.couldNotCheck("no words were on screen in \(pose)")) }
        if !shown.isEmpty && lines.isEmpty { findings.append(.couldNotCheck("no words could be read off the picture of the screen in \(pose)")) }
        // An app whose screen was never drawn still tells accessibility its words, and the clock can still be read (#530).
        // One or two words can go unread on a good screen; none of three or more means the picture isn't of them.
        if shown.count > 2, !lines.isEmpty, !shown.contains(where: { word, _ in lines.contains { inside($0, word) } }) {
            findings.append(.couldNotCheck("none of the \(shown.count) pieces of text could be read off the picture of the screen in \(pose), only "
                + lines.prefix(3).map { "\"\($0.text)\"" }.joined(separator: ", ") + ", so the app may not have been drawn"))
        }
        return FeelResult.judged(check: FeelCheck.wordsAreWhole.name,
                                 passing: "all \(shown.count) pieces of text are whole in \(pose)",
                                 failing: { "\($0 == 1 ? "1 piece of text is" : "\($0) pieces of text are") cut short in \(pose)" },
                                 measures: ["words": Double(shown.count), "lines read": Double(lines.count)], findings: findings)
    }

    /// Several poses as one result: it passes only if every pose does.
    public static func combine(_ results: [FeelResult]) -> FeelResult {
        guard results.count > 1 else { return results.first ?? check([], labels: [], lines: [], window: .zero, pose: "no pose") }
        let failed = results.filter { !$0.passed }.count
        return FeelResult.judged(check: FeelCheck.wordsAreWhole.name,
                                 passing: "words are whole in \(results.count) poses",
                                 failing: { _ in "words cut short in \(failed) of \(results.count) poses" },
                                 measures: ["poses": Double(results.count)],
                                 findings: results.flatMap(\.findings), environment: results.first?.environment)
    }

    private static func inside(_ line: FeelReadLine, _ word: FeelElement) -> Bool {
        word.frame.insetBy(dx: -2, dy: -2).contains(CGPoint(x: line.frame.midX, y: line.frame.midY))
    }

    /// Whether `line` lies at an edge of the list that `word` runs on past.
    static func halfScrolled(_ line: CGRect, of word: FeelElement, slack: CGFloat = 2) -> Bool {
        guard let list = word.scroll else { return false }
        return (word.frame.maxY > list.maxY + slack && line.maxY > list.maxY - slack)
            || (word.frame.minY < list.minY - slack && line.minY < list.minY + slack)
    }

    /// Whether the label itself has an ellipsis, so one on screen is its own.
    static func dotted(_ label: String) -> Bool { label.contains("…") || label.contains("...") }
}

private extension StringProtocol {
    var hasEllipsis: Bool { hasSuffix("…") || hasSuffix("...") }
    func trimmingSuffix(while drop: (Character) -> Bool) -> SubSequence {
        var end = endIndex
        while end > startIndex, drop(self[index(before: end)]) { end = index(before: end) }
        return self[startIndex..<end]
    }
}
