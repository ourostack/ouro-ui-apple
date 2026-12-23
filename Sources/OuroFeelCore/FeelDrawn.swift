public import CoreGraphics

/// Words that should be on screen: where accessibility puts them, and which points down that frame have anything drawn.
public struct FeelDrawnWords: Codable, Equatable, Sendable {
    public var words: String
    /// The part of them on screen; nil when none is.
    public var frame: CGRect?
    /// For each point down the frame, whether the picture changes along it. A bubble's plain fill doesn't.
    public var ink: [Bool]

    public init(words: String, frame: CGRect?, ink: [Bool] = []) {
        self.words = words
        self.frame = frame
        self.ink = ink
    }
}

/// What you send shows, under the content is the canvas: words you just sent or saved are drawn, top to bottom, not only
/// given room.
///
/// From a long message in Tandem, 2026-11-25: the list made room for it and drew nothing there. Accessibility had the
/// message, so no check of frames or labels could see it; only the picture shows it.
public enum FeelDrawn {
    /// The most points down a message with nothing drawn: more than a blank line between paragraphs at a large text size.
    public static let blank = 80

    public static func check(_ sent: [FeelDrawnWords], within: Double) -> FeelResult {
        var findings = sent.isEmpty ? [FeelFinding.couldNotCheck("no words were named")] : []
        for item in sent {
            let name = "\"\(item.words.prefix(40))\(item.words.count > 40 ? "…" : "")\""
            guard let frame = item.frame else {
                findings.append(FeelFinding(what: "\(name) is not on screen \(FeelResult.number(within)) s later"))
                continue
            }
            if item.ink.isEmpty {
                findings.append(.couldNotCheck("the picture of \(name) could not be read"))
            } else if !item.ink.contains(true) {
                findings.append(FeelFinding(what: "\(name) has room at \(FeelLayout.describe(frame)), and nothing is drawn there"))
            } else if let longest = item.ink.split(separator: true).map(\.count).max(), longest > blank {
                findings.append(FeelFinding(what: "\(name) has \(longest) pt down it with nothing drawn"))
            }
        }
        return FeelResult.judged(check: FeelCheck.sentWordsShow.name,
                                 passing: "what was sent is drawn, top to bottom",
                                 failing: { "\($0) of \(sent.count) sent pieces of text don't show" },
                                 measures: ["sent": Double(sent.count)], findings: findings)
    }
}
