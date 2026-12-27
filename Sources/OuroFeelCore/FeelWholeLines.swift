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

    public init(scroll: CGRect, words: [FeelElement], everything: [CGRect]) {
        self.scroll = scroll
        self.words = words
        self.everything = everything
    }
}

/// A page opens on whole lines, under the content is the canvas: a page that all but fits never opens with its last
/// line sliced through its letters.
///
/// From Poopalz's send page on a shut iPhone Duo (2026-12-27, ouro-ui-apple#562): of its last line, only the tops of the
/// letters showed above the button. Text cut by an edge is normal while somebody scrolls, and something half seen can say
/// there is more, so this judges only a page nobody has scrolled, whose scroll view ends above something that stays put,
/// with too little left over to be worth a scroll. Everything else passes.
public enum FeelWholeLines {
    /// The most that can be left over, in points: Apple's smallest control. A page with more than a row left below has
    /// something to scroll to, so what is cut there is a hint.
    public static let leftOver: CGFloat = 44
    /// How far above the window's bottom a scroll view ends when something stays put below it.
    static let below: CGFloat = 44

    /// The words an edge may slice, by where things are. Whether it does is for the picture to say.
    public static func cut(_ page: FeelOpenPage, window: CGRect) -> [FeelElement] {
        let edge = page.scroll.maxY
        guard edge <= window.maxY - below, edge > window.minY,
              let top = page.everything.map(\.minY).min(), top >= page.scroll.minY - 2,
              let end = page.everything.map(\.maxY).max(), end <= edge + leftOver else { return [] }
        return page.words.filter { $0.frame.minY < edge - 2 && $0.frame.maxY > edge + 2 }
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
    public static func check(_ pages: [FeelOpenPage], window: CGRect, ink: (CGRect) -> [Bool]) -> FeelResult {
        var findings: [FeelFinding] = [], judged = 0
        for page in pages {
            let edge = page.scroll.maxY
            for words in cut(page, window: window) {
                judged += 1
                switch sliced(ink(strip(words, edge: edge))) {
                case true?:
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
