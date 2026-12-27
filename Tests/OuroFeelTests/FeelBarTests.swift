import CoreGraphics
import Testing
@testable import OuroFeelCore

/// The frames are an open iPhone Duo's in Anyhoo's reader (ourostack/anyhoo#1475): a scrubber, a capsule of buttons, Search.
@Suite struct FeelBarTests {
    private func piece(_ key: String, x: CGFloat, width: CGFloat, y: CGFloat = 612) -> FeelElement {
        FeelElement(key: key, type: "piece", frame: CGRect(x: x, y: y, width: width, height: 44))
    }

    @Test func theGapsAreBetweenNeighboursOnly() {
        let gaps = FeelBar.gaps([piece("search", x: 746, width: 44), piece("scrubber", x: 178, width: 392), piece("contents", x: 598, width: 132)])
        #expect(gaps.map(\.left) == ["scrubber", "contents"] && gaps.map(\.right) == ["contents", "search"])
        #expect(gaps.first?.frame == CGRect(x: 570, y: 612, width: 28, height: 44))
        // A scrubber shorter than the bar it is in: the gap is the bar's height.
        let slim = FeelElement(key: "scrubber", type: "piece", frame: CGRect(x: 178, y: 622, width: 392, height: 24))
        #expect(FeelBar.gaps([slim, piece("contents", x: 598, width: 132)]).first?.frame == CGRect(x: 570, y: 612, width: 28, height: 44))
    }

    /// Anyhoo's magnifier began at 419.67: rounded outward, the gap held its edge and a clean bar failed.
    @Test func aGapHoldsNoPartOfThePieceBesideIt() {
        let gap = FeelBar.gaps([piece("appearance", x: 348, width: 44), piece("search", x: 419.667, width: 22)]).first
        #expect(gap?.frame.minX == 392 && gap?.frame.maxX == 419)
    }

    @Test func piecesTouchingOrOnAnotherRowHaveNoGap() {
        #expect(FeelBar.gaps([piece("a", x: 0, width: 44), piece("b", x: 44, width: 44)]).isEmpty)
        #expect(FeelBar.gaps([piece("a", x: 0, width: 44), piece("b", x: 54, width: 44, y: 10)]).isEmpty)
    }

    /// Two pieces too far apart for one bar: the room between them isn't judged, and a clean gap beside it is no pass.
    @Test func roomTooWideForABarIsNeverAPass() {
        var gaps = FeelBar.gaps([piece("a", x: 0, width: 44), piece("b", x: 72, width: 44), piece("c", x: 166, width: 44)])
        #expect(gaps.map(\.frame.width) == [28, 50])
        for at in gaps.indices { gaps[at].edges = 0 }
        let result = FeelBar.check(gaps, found: 3, named: 3)
        #expect(!result.passed && result.text.contains("between \"b\" and \"c\""), "\(result.text)")
    }

    /// A letter's sides are sharp; glass's own shading is not, on a light page or a dark one.
    @Test func aLetterIsSharpAndGlassIsNot() {
        #expect(FeelBar.edges([250, 40, 250, 250, 40, 250], width: 3) == 4)
        #expect(FeelBar.edges([20, 200, 20, 20, 200, 20], width: 3) == 4)
        #expect(FeelBar.edges([255, 244, 232, 220, 232, 244], width: 3) == 0)
        // The end of one row beside the start of the next is no edge.
        #expect(FeelBar.edges([255, 255, 0, 0], width: 2) == 0)
    }

    /// An open iPhone Duo's dark front screen is no picture of the bar (Anyhoo run 52075673953).
    @Test func aPictureOfOneShadeIsNoPictureOfTheBar() {
        #expect(FeelBar.blank([0, 0, 3, 0]) && FeelBar.blank([255, 250, 255]) && FeelBar.blank([]))
        #expect(!FeelBar.blank([255, 250, 40]))
    }

    @Test func lettersInAGapFailAndACleanOnePasses() {
        let gap = FeelBar.gaps([piece("scrubber", x: 178, width: 392), piece("contents", x: 598, width: 132)])[0]
        func check(_ edges: Int?) -> FeelResult {
            var gap = gap
            gap.edges = edges
            return FeelBar.check([gap], found: 2, named: 2)
        }
        #expect(check(0).passed && check(FeelBar.letter - 1).passed)
        let loose = check(20)
        #expect(!loose.passed && loose.detections.map(\.what).contains { $0.contains("between \"scrubber\" and \"contents\"") }, "\(loose.text)")
        #expect(!check(nil).passed, "a picture that can't be read is never a pass")
    }

    @Test func aBarThatIsNotUpIsNeverAPass() {
        #expect(!FeelBar.check([], found: 1, named: 3).passed)
        #expect(!FeelBar.check([], found: 3, named: 3).passed, "a bar with no gap to look in was not checked")
        let gap = FeelBarGap(left: "scrubber", right: "contents", frame: CGRect(x: 570, y: 612, width: 28, height: 44), edges: 0)
        #expect(!FeelBar.check([gap], found: 2, named: 3).passed, "a piece that is missing leaves its gap unseen")
    }
}
