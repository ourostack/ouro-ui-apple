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

    @Test func aSheetBesideTheClockAndOneWithNothingWideAreNotJudged() {
        #expect(check([CGRect(x: 28, y: 580, width: 334, height: 44)], words: [CGRect(x: 28, y: 60, width: 90, height: 24)]).passed)
        #expect(check([CGRect(x: 28, y: 580, width: 90, height: 44)]).passed)
        #expect(check([CGRect(x: 28, y: 580, width: 534, height: 44)], in: CGRect(x: 0, y: 0, width: 834, height: 1194)).passed)
    }
}
