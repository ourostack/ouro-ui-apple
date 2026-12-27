import CoreGraphics
import Testing
@testable import OuroFeelCore

/// The frames are a shut iPhone Duo's (iOS 27.1 simulator): its window is 466 points wide, and its clock ends at 166.
@Suite struct FeelSheetSidesTests {
    private let window = CGRect(x: 0, y: 0, width: 466, height: 678)
    private func check(_ controls: [CGRect], words: [CGRect] = [], in window: CGRect? = nil) -> FeelResult {
        FeelSheetSides.check(controls: controls, words: words, window: window ?? self.window, clockBottom: 166)
    }

    @Test func aSheetBesideTheClocksStripFails() {
        let result = check([CGRect(x: 28, y: 580, width: 334, height: 44)])
        #expect(result.detections.map(\.what) == ["what is in the sheet has 28 pt on its left and 104 on its right"], "\(result.text)")
    }

    @Test func theSameRoomOnBothSidesPasses() {
        let result = check([CGRect(x: 28, y: 580, width: 410, height: 44)])
        #expect(result.passed && result.measures["right"] == 28, "\(result.text)")
    }

    /// iOS's cover behind a sheet is a button as wide as the window; it must not stand in for the sheet.
    @Test func theCoverBehindTheSheetIsNotIts() {
        #expect(!check([window, CGRect(x: 28, y: 580, width: 334, height: 44)]).passed)
    }

    @Test func aFieldWithAButtonBesideItIsJudgedWhole() {
        #expect(check([CGRect(x: 28, y: 580, width: 340, height: 44), CGRect(x: 394, y: 580, width: 44, height: 44)]).passed)
    }

    /// Poopalz's column of links on an iPhone Air, 20 points from both sides, whose longest line ends 17 short.
    @Test func linksFittedToTheirWordsDontShowTheRightSide() {
        let air = CGRect(x: 0, y: 0, width: 420, height: 912)
        let links = [CGRect(x: 20, y: 600, width: 363.3, height: 28), CGRect(x: 20, y: 642, width: 290, height: 28), CGRect(x: 20, y: 684, width: 240, height: 28)]
        #expect(check(links, in: air).passed)
        #expect(!check(links + [CGRect(x: 20, y: 726, width: 363.3, height: 44)], in: air).passed, "two that end together show it")
        #expect(!check(links.map { $0.offsetBy(dx: 36, dy: 0) }, in: air).passed, "56 on the left, and at most 1 on the right")
    }

    /// Anyhoo's Contents has two 1-point texts for its tests in the sheet's corner, outside the 16 points it keeps on both sides.
    @Test func aMarkerTooSmallToReadIsNotWords() {
        let phone = CGRect(x: 0, y: 0, width: 402, height: 874), rows = [CGRect(x: 16, y: 300, width: 370, height: 44)]
        #expect(check(rows, words: [CGRect(x: 0, y: 240, width: 1, height: 1)], in: phone).passed)
        #expect(!check(rows, words: [CGRect(x: 0, y: 240, width: 90, height: 20)], in: phone).passed, "words you can read still count")
    }

    /// A row and the button inside it start at different places, so the sheet is still judged.
    @Test func aRowWithAButtonInsideItIsJudged() {
        #expect(!check([CGRect(x: 28, y: 580, width: 334, height: 60), CGRect(x: 44, y: 588, width: 302, height: 44)]).passed)
    }

    @Test func aSheetBesideTheClockAndOneWithNothingWideAreNotJudged() {
        #expect(check([CGRect(x: 28, y: 580, width: 334, height: 44)], words: [CGRect(x: 28, y: 60, width: 90, height: 24)]).passed)
        #expect(check([CGRect(x: 28, y: 580, width: 90, height: 44)]).passed)
        #expect(check([CGRect(x: 28, y: 580, width: 534, height: 44)], in: CGRect(x: 0, y: 0, width: 834, height: 1194)).passed)
    }
}
