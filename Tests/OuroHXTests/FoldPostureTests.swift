import CoreGraphics
import SwiftUI
@testable import OuroHX
import Testing

private let tall = CGSize(width: 600, height: 800)
private let wide = CGSize(width: 800, height: 600)

@Suite struct FoldPostureTests {
    @Test func noHingeIsOnePage() {
        #expect(OuroFoldPosture.resolve(size: tall, hinge: .none, regions: []) == .single)
        #expect(OuroFoldPosture.resolve(size: CGSize(width: 1200, height: 800), hinge: .none, regions: []) == .single)
    }

    @Test func closedIsClosed() {
        #expect(OuroFoldPosture.resolve(size: tall, hinge: .closed, regions: [.init(frame: CGRect(x: 0, y: 399, width: 600, height: 2), isActive: true)]) == .closed)
    }

    @Test func anActiveHorizontalFoldStandsAsATabletop() throws {
        let posture = OuroFoldPosture.resolve(size: tall, hinge: .partiallyOpen(angleDegrees: 100), regions: [.init(frame: CGRect(x: 0, y: 390, width: 600, height: 20), isActive: true)])
        let split = try #require(posture.tabletop)
        #expect(split.source == .hardware)
        // A 20 pt fold widens to the 48 pt margin band, centred.
        #expect(split.fold == CGRect(x: 0, y: 376, width: 600, height: 48))
        #expect(split.first == CGRect(x: 0, y: 0, width: 600, height: 376))
        #expect(split.second == CGRect(x: 0, y: 424, width: 600, height: 376))
    }

    @Test func aBentHingeUsesAnInactiveFoldsRealPosition() throws {
        let split = try #require(OuroFoldPosture.resolve(size: tall, hinge: .partiallyOpen(angleDegrees: 100), regions: [.init(frame: CGRect(x: 0, y: 380, width: 600, height: 2), isActive: false)]).tabletop)
        #expect(split.source == .hardware)
        #expect(split.fold.midY == 381)
    }

    @Test func betweenTabletopAndFlatItStaysATabletop() {
        #expect(OuroFoldPosture.resolve(size: tall, hinge: .partiallyOpen(angleDegrees: 145), regions: []).tabletop != nil)
        #expect(OuroFoldPosture.resolve(size: tall, hinge: .partiallyOpen(angleDegrees: 150), regions: []) == .single)
    }

    @Test func anInactiveHorizontalFoldIsNotATabletop() {
        #expect(OuroFoldPosture.resolve(size: tall, hinge: .fullyOpen, regions: [.init(frame: CGRect(x: 0, y: 399, width: 600, height: 2), isActive: false)]) == .single)
    }

    @Test func aFlatFoldSplitsATallContainerWhenTheRulesAskForIt() throws {
        var rules = OuroFoldPosture.Rules()
        #expect(!rules.flatFoldSplits)
        rules.flatFoldSplits = true
        let fold = OuroFoldRegion(frame: CGRect(x: 0, y: 399, width: 600, height: 2), isActive: false)
        // Open flat and held tall, the Duo's fold is inactive: with the rule, the two halves are still two panes.
        let split = try #require(OuroFoldPosture.resolve(size: tall, hinge: .fullyOpen, regions: [fold], rules: rules).tabletop)
        #expect(split.source == .hardware)
        #expect(split.fold == CGRect(x: 0, y: 376, width: 600, height: 48))
        #expect(split.first == CGRect(x: 0, y: 0, width: 600, height: 376))
        #expect(split.second == CGRect(x: 0, y: 424, width: 600, height: 376))
        // Bent too little to stand on, it still folds there.
        #expect(OuroFoldPosture.resolve(size: tall, hinge: .partiallyOpen(angleDegrees: 40), regions: [fold], rules: rules).tabletop?.fold == split.fold)
        // With no fold reported there is nowhere to split, and a closed phone is closed.
        #expect(OuroFoldPosture.resolve(size: tall, hinge: .fullyOpen, regions: [], rules: rules) == .single)
        #expect(OuroFoldPosture.resolve(size: tall, hinge: .closed, regions: [fold], rules: rules) == .closed)
        // Panes below the minimum stay one page, and a wide container's book is as it was.
        #expect(OuroFoldPosture.resolve(size: CGSize(width: 400, height: 500), hinge: .fullyOpen, regions: [.init(frame: CGRect(x: 0, y: 249, width: 400, height: 2), isActive: false)], rules: rules) == .single)
        let upright = OuroFoldRegion(frame: CGRect(x: 399, y: 0, width: 2, height: 600), isActive: false)
        #expect(OuroFoldPosture.resolve(size: wide, hinge: .fullyOpen, regions: [upright], rules: rules) == OuroFoldPosture.resolve(size: wide, hinge: .fullyOpen, regions: [upright]))
    }

    @Test func aBentHingeWithNoRegionSplitsAtTheMiddle() throws {
        let split = try #require(OuroFoldPosture.resolve(size: tall, hinge: .partiallyOpen(angleDegrees: 90), regions: []).tabletop)
        #expect(split.source == .screenMiddle)
        #expect(split.fold == CGRect(x: 0, y: 376, width: 600, height: 48))
        // Too shallow a bend to stand on, or no angle while fully open: one page.
        #expect(OuroFoldPosture.resolve(size: tall, hinge: .partiallyOpen(angleDegrees: 40), regions: []) == .single)
        #expect(OuroFoldPosture.resolve(size: tall, hinge: .partiallyOpen(angleDegrees: 160), regions: []) == .single)
        #expect(OuroFoldPosture.resolve(size: tall, hinge: .fullyOpen, regions: []) == .single)
    }

    @Test func aVerticalFoldOpensABookEvenWhenInactive() throws {
        let posture = OuroFoldPosture.resolve(size: wide, hinge: .fullyOpen, regions: [.init(frame: CGRect(x: 399, y: 0, width: 2, height: 600), isActive: false)])
        let split = try #require(posture.book)
        #expect(split.fold == CGRect(x: 376, y: 0, width: 48, height: 600))
        #expect(split.first == CGRect(x: 0, y: 0, width: 376, height: 600))
        #expect(split.second == CGRect(x: 424, y: 0, width: 376, height: 600))
    }

    @Test func anActiveRegionWinsOverAnInactiveOne() throws {
        let posture = OuroFoldPosture.resolve(size: wide, hinge: .fullyOpen, regions: [
            .init(frame: CGRect(x: 300, y: 0, width: 2, height: 600), isActive: false),
            .init(frame: CGRect(x: 399, y: 0, width: 2, height: 600), isActive: true),
        ])
        #expect(try #require(posture.book).fold.midX == 400)
    }

    @Test func panesShorterThanTheMinimumFallBackToOnePage() {
        let small = CGSize(width: 400, height: 500)
        #expect(OuroFoldPosture.resolve(size: small, hinge: .partiallyOpen(angleDegrees: 90), regions: []) == .single)
    }

    @Test func aRegionOutsideTheContainerIsIgnored() {
        #expect(OuroFoldPosture.resolve(size: wide, hinge: .fullyOpen, regions: [.init(frame: CGRect(x: 1200, y: 0, width: 2, height: 600), isActive: true)]) == .single)
    }

    @Test func theBendDeepensAsTheHingeCloses() {
        #expect(OuroHinge.none.bend == 0)
        #expect(OuroHinge.fullyOpen.bend == 0)
        #expect(OuroHinge.partiallyOpen(angleDegrees: 180).bend == 0)
        #expect(OuroHinge.partiallyOpen(angleDegrees: 135).bend == 0.5)
        #expect(OuroHinge.partiallyOpen(angleDegrees: 60).bend == 1)
    }
}

/// The components that change with the fold. A sheet held as a tabletop rests on the lower half, below the fold.
@Suite struct FoldComponentTests {
    private let tabletop = OuroFoldPosture.resolve(size: tall, hinge: .partiallyOpen(angleDegrees: 90), regions: [])

    @Test func aFittedSheetInATabletopIsNoTallerThanTheLowerHalf() throws {
        // The lower half, less the inset iOS 26 floats a shorter sheet above the bottom: its top stays below the fold.
        let lower = try #require(tabletop.tabletop).second.height - OuroSheetMetrics.floatingInset
        #expect(OuroSheetMetrics.detents(nil, fitted: 600, posture: tabletop) == [.height(lower)])
        // A short sheet keeps its own height: it already fits below the fold.
        #expect(OuroSheetMetrics.detents(nil, fitted: 200, posture: tabletop) == [.height(200)])
    }

    @Test func aSheetWithDetentsInATabletopRestsOnTheLowerHalf() throws {
        let lower = try #require(tabletop.tabletop).second.height - OuroSheetMetrics.floatingInset
        #expect(OuroSheetMetrics.detents([.medium, .large], fitted: 300, posture: tabletop) == [.height(lower)])
        #expect(!OuroSheetMetrics.showsGrabber(detents: OuroSheetMetrics.detents([.medium, .large], fitted: 300, posture: tabletop)))
    }

    private let book = OuroFoldSplit(first: CGRect(x: 0, y: 0, width: 452, height: 669), fold: CGRect(x: 452, y: 0, width: 48, height: 669),
                                     second: CGRect(x: 500, y: 0, width: 451, height: 669), source: .hardware)

    @Test func inABookASheetRestsOnThePageThatOpenedIt() {
        // Opened from a control on the leading page, and from one on the trailing page.
        #expect(OuroSheetMetrics.bookPage(book, presenter: CGRect(x: 20, y: 100, width: 400, height: 300)) == book.first)
        #expect(OuroSheetMetrics.bookPage(book, presenter: CGRect(x: 520, y: 100, width: 400, height: 300)) == book.second)
        // Opened from something that spans both pages, or from nowhere known: the leading page.
        #expect(OuroSheetMetrics.bookPage(book, presenter: CGRect(x: 0, y: 0, width: 951, height: 669)) == book.first)
        #expect(OuroSheetMetrics.bookPage(book, presenter: nil) == book.first)
        #expect(OuroSheetMetrics.bookPage(book, presenter: .zero) == book.first)
    }

    @Test func aSheetOnABooksPageIsNoTallerThanThePage() {
        let room = 669 - 2 * OuroSheetMetrics.floatingInset
        // Fitted: its own height when that fits, the page's room when it doesn't (its content then scrolls).
        #expect(OuroSheetMetrics.bookHeight(nil, fitted: 300, page: 669) == 300)
        #expect(OuroSheetMetrics.bookHeight(nil, fitted: 900, page: 669) == room)
        // With detents it takes the page's room, as a sheet with detents in a tabletop takes the lower half's.
        #expect(OuroSheetMetrics.bookHeight([.medium, .large], fitted: 300, page: 669) == room)
        // A page with no room gives nothing negative.
        #expect(OuroSheetMetrics.bookHeight(nil, fitted: 300, page: 10) == 0)
    }

    /// The insets and the clock's frame are a shut iPhone Duo's (iOS 27.1 simulator).
    @Test func aSheetBelowTheClockHasEvenSides() {
        let shut = EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 76), clock = CGRect(x: 374, y: -8, width: 84, height: 174)
        #expect(OuroSheetMetrics.evensSides(shut, height: 356, occlusions: []))
        #expect(OuroSheetMetrics.evensSides(shut, height: 356, occlusions: [clock.offsetBy(dx: 0, dy: -272)]))
        #expect(!OuroSheetMetrics.evensSides(shut, height: 636, occlusions: [clock]), "it would run under the clock")
        #expect(!OuroSheetMetrics.evensSides(shut, height: 356, occlusions: nil), "nobody can say where the clock is")
        #expect(!OuroSheetMetrics.evensSides(EdgeInsets(top: 0, leading: 59, bottom: 21, trailing: 59), height: 356, occlusions: []),
                "an iPhone held sideways is already even")
    }

    /// Poopalz's send page widened and wrapped its words again as it slid away (#556).
    @Test func aSheetKeepsItsMarginsAsItSlidesAway() {
        let shut = EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 76), clock = CGRect(x: 374, y: -8, width: 84, height: 174)
        var beside: CGFloat?
        func evens(_ height: CGFloat, _ occlusions: [CGRect], bottom: CGFloat = 678, _ insets: EdgeInsets? = nil) -> Bool {
            OuroSheetMetrics.Sides(insets ?? shut, height: height, bottom: bottom, occlusions: occlusions).evens(besideClock: &beside, window: 678)
        }
        #expect(!evens(636, [clock]), "at rest beside the clock")
        #expect(!evens(636, [clock.offsetBy(dx: 0, dy: -100)], bottom: 778), "partway down, still beside it")
        #expect(!evens(636, [], bottom: 878), "past the clock on its way out")
        #expect(evens(356, []), "resting lower down, it fills both sides")
        #expect(!evens(636, [clock]), "back up beside the clock")
        #expect(!evens(636, [], EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 0)), "an open Duo has no strip to fill")
        beside = nil
        #expect(evens(356, []), "a sheet that never met the clock")
        #expect(!evens(356, [clock], bottom: 400), "the keyboard lifts it beside the clock")
        #expect(evens(356, []), "the keyboard has gone, and it rests where it was")
        #expect(evens(356, [], bottom: 700), "and it leaves as it rested")
    }

    /// A sheet pulled up from half to full height wrapped its words again as it met the clock (#648).
    @Test func aSheetPulledUpToTheClockKeepsItsWidth() throws {
        let shut = EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 76), clock = CGRect(x: 374, y: -8, width: 84, height: 174)
        var beside: CGFloat?
        func margins(_ height: CGFloat, _ occlusions: [CGRect], heights: [CGFloat], bottom: CGFloat = 678, _ insets: EdgeInsets? = nil) -> OuroSheetMetrics.SideMargins? {
            let around = OuroSheetMetrics.ClockRoom(window: 678, clock: 208, heights: heights)
            let sides = OuroSheetMetrics.Sides(insets ?? shut, height: height, bottom: bottom, occlusions: occlusions)
            return sides.margins(even: sides.evens(besideClock: &beside, window: 678, around: around), around: around)
        }
        let half = try #require(margins(356, [], heights: [356, 678])), full = try #require(margins(636, [clock], heights: [356, 678]))
        #expect(half.leading == half.trailing, "below the clock, the same on both sides")
        #expect(full == .init(leading: 0, trailing: 76), "beside the clock, clear of it")
        #expect(half.total == full.total, "as wide at both, so nothing wraps again")
        #expect(margins(636, [], heights: [356, 678], bottom: 878) == full, "and it leaves as it rested")
        beside = nil
        #expect(margins(636, [], heights: [356, 678], bottom: 1300) == full, "opening at full height, before it meets the clock")
        beside = nil
        #expect(margins(356, [], heights: [356]) == .init(leading: 0, trailing: 0), "one that never gets there has the whole width")
        #expect(margins(356, [], heights: [300, 356]) == .init(leading: 0, trailing: 0), "nor with two heights, both below the clock")
        #expect(margins(636, [clock], heights: [678]) == nil, "full height alone is iOS's own")
        #expect(margins(356, [], heights: [356, 678], EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 0)) == nil, "an open Duo has no strip")
    }

    @Test func everyOtherPostureKeepsTheSheetsOwnDetents() {
        let book = OuroFoldPosture.resolve(size: wide, hinge: .fullyOpen, regions: [.init(frame: CGRect(x: 399, y: 0, width: 2, height: 600), isActive: false)])
        #expect(book.book != nil)
        for posture in [OuroFoldPosture.single, .closed, book] {
            #expect(OuroSheetMetrics.detents(nil, fitted: 600, posture: posture) == [.height(600)])
            #expect(OuroSheetMetrics.detents([.medium, .large], fitted: 600, posture: posture) == [.medium, .large])
        }
    }
}
