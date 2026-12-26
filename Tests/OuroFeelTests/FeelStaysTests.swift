import Testing
@testable import OuroFeelCore

@Suite struct FeelStaysTests {
    private func check(_ there: [Bool], before: Bool = true) -> FeelResult {
        FeelStays.check(there.enumerated().map { .init(t: Double($0.offset + 1) * 0.5, there: $0.element) },
                        choice: "Smooth", rest: "Done", before: before)
    }

    @Test func aPageThatStaysPasses() {
        let result = check([true, true, true, true])
        #expect(result.passed, "\(result.text)")
    }

    /// Poopalz closed its page 0.7 s after the tap.
    @Test func aPageThatClosesItselfFails() {
        let result = check([true, false, false, false])
        #expect(result.detections.map(\.what) == ["picking \"Smooth\" closed the page: \"Done\" was gone 1 s after the tap"], "\(result.text)")
    }

    @Test func aPageThatGoesAtOnceFails() { #expect(!check([false, false]).detections.isEmpty) }

    @Test func aPageThatRedrawsPasses() { #expect(check([true, false, true, true]).passed) }

    /// Nothing seen is never a pass, and never the app's fault.
    @Test func aPageThatWasNeverReadIsNotChecked() {
        for result in [check([]), check([true]), check([], before: false)] {
            #expect(!result.passed && result.detections.isEmpty, "\(result.text)")
        }
    }
}
