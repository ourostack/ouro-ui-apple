public import CoreGraphics

/// One page that scrolls up and down, as it opens.
public struct FeelOpenPage: Codable, Equatable, Sendable {
    /// The scroll view's frame.
    public var scroll: CGRect
    /// The words that stand on the page by themselves. A row's or a button's words are left out: a row half seen says
    /// there are more.
    public var words: [FeelElement]
    /// Where everything on the page is, rows, controls and pictures too, whether or not it shows.
    public var everything: [CGRect]
    /// How far down it is scrolled, in percent, and how many screens long it is, as its scroll bar tells VoiceOver. Nil
    /// when it shows no scroll bar, and then nobody can tell whether it was scrolled.
    public var percent: Int?, screens: Int?
    /// What pulling it up to see what is left showed; nil when nobody pulled it.
    public var pull: FeelPull?

    public init(scroll: CGRect, words: [FeelElement], everything: [CGRect], percent: Int?, screens: Int?, pull: FeelPull? = nil) {
        self.scroll = scroll
        self.words = words
        self.everything = everything
        self.percent = percent
        self.screens = screens
        self.pull = pull
    }
}

/// What pulling a page up showed.
public struct FeelPull: Codable, Equatable, Sendable {
    /// How far the page went, in points.
    public var went: CGFloat
    /// What the picture draws at each point down the line that was cut, from its top, now that all of it shows.
    public var ink: [Bool]

    public init(went: CGFloat, ink: [Bool]) {
        self.went = went
        self.ink = ink
    }
}

/// A page opens on whole lines, under the content is the canvas: a page that all but fits never opens with its last
/// line sliced through its letters.
///
/// From Poopalz's send page on a shut iPhone Duo (2026-12-27, ouro-ui-apple#562): of its last line, only the tops of the
/// letters showed above the button. Text cut by an edge is normal while somebody scrolls, and something half seen can say
/// there is more, so this judges only a page nobody has scrolled, that ends above something that stays put, with too
/// little left over to be worth a scroll. Everything else passes.
public enum FeelWholeLines {
    /// The most that can be left over, in points: iOS's default size for a control. A page with more than a row left below
    /// has something to scroll to, so what is cut there is a hint.
    public static let leftOver: CGFloat = 44
    /// How much of a line's frame must be past the edge. Below the letters a frame keeps room for the tails of g and y, so
    /// an edge that leaves less than this past it cuts the tails at most, at the sizes people read.
    static let past: CGFloat = 6

    /// The words an edge may slice, by where things are. Whether it does is for the picture to say. `below` is what stays
    /// put on the screen, on no page that scrolls.
    public static func cut(_ page: FeelOpenPage, below: [CGRect]) -> [FeelElement] {
        let edge = page.scroll.maxY
        // The scroll bar counts what `everything` can't: rows not made yet, and pictures hidden from VoiceOver. So does the
        // pull, which goes past the last thing on a page by the room under it, so it may go a row further.
        guard page.percent == 0, let screens = page.screens, screens <= 2, page.pull?.went ?? 0 <= 2 * leftOver,
              let end = page.everything.map(\.maxY).max(), end <= edge + leftOver,
              below.contains(where: { $0.minY >= edge - 2 && $0.minX < page.scroll.maxX && $0.maxX > page.scroll.minX }) else { return [] }
        return page.words.filter { words in
            // A pull that didn't bring the whole line into view says nothing about what is left: a half-height sheet moves
            // instead of its page, and springs back.
            words.frame.minY < edge - 2 && words.frame.maxY > edge + past && page.pull?.went ?? .infinity >= words.frame.maxY - edge - 1
                && !page.words.contains { sharesLine($0.frame, words.frame) }
        }
    }

    /// Whether two texts stand side by side, as a row's name and its amount do.
    private static func sharesLine(_ a: CGRect, _ b: CGRect) -> Bool {
        (a.maxX <= b.minX || b.maxX <= a.minX) && min(a.maxY, b.maxY) - max(a.minY, b.minY) > min(a.height, b.height) / 2
    }

    /// `words` of `before`, found again in `after`. An identifier can stand on several texts, so its size and its place among
    /// those like it count too; nil when that leaves a doubt.
    public static func again(_ words: FeelElement, from before: [FeelElement], in after: [FeelElement]) -> FeelElement? {
        func like(_ other: FeelElement) -> Bool {
            other.key == words.key && abs(other.frame.minX - words.frame.minX) < 1
                && abs(other.frame.width - words.frame.width) < 1 && abs(other.frame.height - words.frame.height) < 1
        }
        let then = before.filter(like), now = after.filter(like)
        guard then.count == now.count, let index = then.firstIndex(of: words) else { return nil }
        return now[index]
    }

    /// Whether letters run on past the point `edge` down a line that shows whole. Its last points can be the tails of g and
    /// y alone, a quarter of its height at most, and then the letters ended at the edge.
    public static func runsOn(_ ink: [Bool], past edge: Int) -> Bool {
        guard edge > 0, edge < ink.count else { return false }
        let above = ink[..<edge].reversed().prefix { $0 }.count, under = ink[edge...].prefix { $0 }.count
        return above > 0 && Double(under) > 0.3 * Double(above + under)
    }

    /// What a scroll bar tells VoiceOver: "Vertical scroll bar, 2 pages", at "0%". By its numbers, since iOS says the words
    /// in the phone's language.
    public static func scrollBar(value: String, label: String) -> (percent: Int, screens: Int)? {
        func number(_ text: String) -> Int? { Int(text.compactMap(\.wholeNumberValue).map(String.init).joined()) }
        guard value.contains(where: { "%٪".contains($0) }), let percent = number(value), let screens = number(label) else { return nil }
        return (percent, screens)
    }

    /// The three points above `edge` and the three below it, where a sliced letter stops dead.
    public static func strip(_ words: FeelElement, edge: CGFloat) -> CGRect {
        CGRect(x: words.frame.minX, y: edge.rounded(.down) - 3, width: words.frame.width, height: 6)
    }

    /// Whether letters reach the edge and stop there, from what the picture draws at each point down ``strip(_:edge:)``;
    /// nil when it couldn't be read. An edge between two lines slices nothing, and letters that carry on past it are whole.
    public static func sliced(_ ink: [Bool]) -> Bool? {
        ink.count == 6 ? ink[2] && !ink[4] && !ink[5] : nil
    }

    /// `ink` reads the picture down a strip of the screen, one answer a point: whether anything is drawn there.
    public static func check(_ pages: [FeelOpenPage], below: [CGRect], ink: (CGRect) -> [Bool]) -> FeelResult {
        var findings: [FeelFinding] = [], judged = 0
        for page in pages {
            let edge = page.scroll.maxY
            for words in cut(page, below: below) {
                judged += 1
                switch sliced(ink(strip(words, edge: edge))) {
                case true?:
                    if let pull = page.pull, !runsOn(pull.ink, past: Int(edge - words.frame.minY)) { continue }
                    let end = page.everything.map(\.maxY).max() ?? edge
                    findings.append(FeelFinding(what: "the page opens with a line of \"\(words.key)\" sliced through its letters at "
                        + "\(FeelResult.number(edge)) pt down, and only \(FeelResult.number(end - edge)) pt of the page is left below: "
                        + "make room for it, or move it out of what scrolls"))
                case false?: break
                case nil: findings.append(.couldNotCheck("the picture of \"\(words.key)\" could not be read"))
                }
            }
        }
        return FeelResult.judged(check: FeelCheck.opensOnWholeLines.name,
                                 passing: "no line is sliced as the page opens",
                                 failing: { "\($0 == 1 ? "1 line is" : "\($0) lines are") sliced as the page opens" },
                                 measures: ["pages": Double(pages.count), "at the edge": Double(judged)], findings: findings)
    }
}
