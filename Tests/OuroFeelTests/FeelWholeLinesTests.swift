import CoreGraphics
import Testing
@testable import OuroFeelCore

/// The page is Poopalz's send page on a shut iPhone Duo in shape: a scroll view above a button that stays put
/// (ouro-ui-apple#562). Its numbers are round ones near that page's.
@Suite struct FeelWholeLinesTests {
    private let scroll = CGRect(x: 0, y: 80, width: 466, height: 500)
    /// Letters down to the edge, and nothing past it.
    private let stops = [true, true, true, false, false, false]

    private func line(_ y: CGFloat, height: CGFloat = 20) -> FeelElement {
        FeelElement(key: "This sends the poo", type: "text", frame: CGRect(x: 28, y: y, width: 300, height: height), scroll: scroll)
    }

    private func check(_ words: [FeelElement], rows: [CGRect] = [], percent: Int? = 0, screens: Int? = 2, pulled: CGFloat? = nil,
                       below: [CGRect] = [CGRect(x: 20, y: 600, width: 426, height: 50)], ink: [Bool]? = nil) -> FeelResult {
        let title = CGRect(x: 28, y: 100, width: 200, height: 30)
        let page = FeelOpenPage(scroll: scroll, words: words, everything: [title] + rows + words.map(\.frame), percent: percent, screens: screens, pulled: pulled)
        return FeelWholeLines.check([page], below: below) { _ in ink ?? self.stops }
    }

    @Test func aLastLineSlicedAboveTheButtonFails() {
        let result = check([line(570)])
        #expect(result.detections.count == 1 && result.measures["at the edge"] == 1, "\(result.text)")
        #expect(result.text.contains("sliced through its letters at 580 pt down, and only 10 pt"), "\(result.text)")
    }

    @Test func aLineThatShowsWholePasses() {
        let result = check([line(556)])
        #expect(result.passed && result.measures["at the edge"] == 0, "\(result.text)")
    }

    /// Half a row says there are more.
    @Test func aRowHalfSeenPasses() {
        #expect(check([line(500)], rows: [CGRect(x: 0, y: 560, width: 466, height: 56)]).passed)
    }

    @Test func aPageWithMoreThanARowBelowPasses() {
        #expect(!check([line(570)], rows: [CGRect(x: 0, y: 595, width: 466, height: 29)]).passed, "44 left, one row's worth")
        #expect(check([line(570)], rows: [CGRect(x: 0, y: 595, width: 466, height: 30)]).passed, "45 left")
    }

    @Test func aPageSomebodyHasScrolledPasses() {
        #expect(check([line(570)], percent: 3).passed)
        #expect(check([line(570)], percent: nil, screens: nil).passed, "with no scroll bar, nobody can tell")
    }

    /// Rows not made yet are nowhere on the screen, but the scroll bar counts them.
    @Test func aPageStillToBeMadePasses() {
        #expect(check([line(570)], screens: 3).passed)
        #expect(check([line(570)], pulled: 150).passed, "a pull shows there is more, on a page too short for the bar to say")
        #expect(!check([line(570)], pulled: 30).passed, "a pull shows only the room under the last line")
    }

    /// A page that runs to the bottom of the screen, or of an iPad's sheet, has nothing below it.
    @Test func aPageWithNothingBelowItPasses() {
        #expect(check([line(570)], below: []).passed)
        #expect(check([line(570)], below: [CGRect(x: 0, y: 540, width: 466, height: 100)]).passed, "tabs float over it")
        #expect(check([line(570)], below: [CGRect(x: 500, y: 600, width: 100, height: 50)]).passed, "beside it, not below")
    }

    /// Only the room for the tails of g and y is past the edge.
    @Test func lettersThatEndAtTheEdgePass() {
        #expect(check([line(565)]).passed)
    }

    /// The edge of a paragraph's frame crosses, but the picture shows it falls between two of its lines.
    @Test func anEdgeBetweenTwoLinesPasses() {
        #expect(check([line(560, height: 40)], ink: [true, false, false, false, false, false]).passed)
    }

    /// The scroll view doesn't cut what it holds, so the letters carry on past its edge.
    @Test func lettersThatCarryOnPastTheEdgePass() {
        #expect(check([line(570)], ink: Array(repeating: true, count: 6)).passed)
    }

    @Test func aPictureThatCantBeReadIsNotAPass() {
        let result = check([line(570)], ink: [])
        #expect(!result.passed && result.detections.isEmpty, "\(result.text)")
    }

    @Test func thePictureIsReadAcrossTheEdge() {
        #expect(FeelWholeLines.strip(line(570), edge: 580.33) == CGRect(x: 28, y: 577, width: 300, height: 6))
    }
}
