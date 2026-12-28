import CoreGraphics
import Testing
@testable import OuroFeelCore

/// One lost read of the screen isn't an empty screen (#549).
@Suite struct ScreenReadTests {
    struct Lost: Error, CustomStringConvertible { let description = "Timed out while evaluating UI query." }
    struct Busy: Error, CustomStringConvertible { let description = "Failed to get matching snapshots: process main thread busy for 30.0s" }
    let window = CGRect(x: 0, y: 0, width: 375, height: 812)
    let button = FeelElement(key: "me", type: "button", frame: CGRect(x: 0, y: 700, width: 60, height: 60))

    /// Reads a screen that answers with each of `answers` in turn, and judges what came back as `feel.targetsBigEnough` does.
    func judged(_ answers: [Result<[FeelElement], any Error>]) -> (result: FeelResult, reads: Int, pauses: Int) {
        var screen = FeelScreenRead(), reads = 0, pauses = 0
        let targets = screen(isEmpty: \.isEmpty, again: { pauses += 1 }) { () throws -> [FeelElement] in
            defer { reads += 1 }
            return try answers[reads].get()
        }
        return (screen.explain(FeelTargets.check(targets ?? [], window: targets == nil ? .zero : window, pose: "portrait")), reads, pauses)
    }

    @Test func aReadThatFailsOnceIsReadAgain() {
        let (result, reads, pauses) = judged([.failure(Lost()), .success([button])])
        #expect(result.passed)
        #expect(reads == 2 && pauses == 1)
    }

    @Test func aScreenThatCameBackEmptyIsReadAgain() {
        #expect(judged([.success([]), .success([button])]).result.passed)
    }

    @Test func aScreenThatCantBeReadSaysWhy() {
        let (result, reads, _) = judged([.failure(Lost()), .failure(Lost())])
        #expect(!result.passed && reads == 2)
        // The first line is the one ci-ui-infra.sh reads.
        #expect(result.summary == "could not check: reading the screen failed: Timed out while evaluating UI query.")
    }

    @Test func aFaultTheCheckFoundStaysFirst() {
        var screen = FeelScreenRead()
        let _: Int? = screen(isEmpty: { _ in false }, again: {}) { throw Lost() }
        let small = FeelElement(key: "tiny", type: "button", frame: CGRect(x: 0, y: 0, width: 10, height: 10))
        let found = judged([.success([small])]).result, explained = screen.explain(found)
        #expect(!found.passed && explained.summary == found.summary)
        #expect(explained.text.contains("reading the screen failed"))
    }

    @Test func aScreenThatReadsWellIsReadOnce() {
        let (result, reads, pauses) = judged([.success([button])])
        #expect(result.passed && reads == 1 && pauses == 0)
    }

    @Test func aPassOnAScreenThatCouldntBeReadFails() {
        var screen = FeelScreenRead()
        let nothing: Int? = screen(isEmpty: { _ in false }, again: {}) { throw Lost() }
        let pass = judged([.success([button])]).result
        #expect(nothing == nil)
        let first = screen.explain(pass), second = screen.explain(pass)
        #expect(!first.passed)
        #expect(second.passed, "a reason is said once")
    }

    @Test func aResultAnswersOnlyForItsOwnReads() {
        var screen = FeelScreenRead()
        func read(_ answer: Result<Int, any Error>) -> Int? { screen(isEmpty: { _ in false }, again: {}) { try answer.get() } }
        let pass = judged([.success([button])]).result, unsure = judged([.success([])] + [.success([])]).result
        _ = read(.failure(Lost()))
        _ = read(.success(1))
        let recovered = screen.explain(pass), next = screen.explain(unsure)
        #expect(recovered.passed, "a later read worked, and the check judged it")
        #expect(!next.text.contains("reading the screen failed"), "an earlier check's lost read isn't this one's reason")
    }

    @Test func anAppThatHangsIsNeverTheMachinesFailure() {
        for second in [Result<[FeelElement], any Error>.failure(Lost()), .success([button])] {
            let result = judged([.failure(Busy()), second]).result
            #expect(!result.passed)
            #expect(result.summary.contains("main thread busy") && !result.summary.contains("Timed out"), "\(result.summary)")
        }
    }

    @Test func aReadLostBeforeACheckStartedIsntItsReason() {
        let missing = FeelResult(check: "one action finishes the intent", passed: false, summary: "could not check: the control to tap was not on screen",
                                 findings: [.couldNotCheck("the control to tap was not on screen")])
        for (error, blamed) in [(Lost() as any Error, false), (Busy(), true)] {
            var screen = FeelScreenRead()
            let _: Int? = screen(isEmpty: { _ in false }, again: {}) { throw error }
            screen.startCheck()
            #expect(screen.explain(missing).text.contains("reading the screen failed") == blamed)
        }
    }

    /// The retry in ci-ui-infra.sh reads the first line, so a lost read that a later one made up for stays out of it.
    @Test func aLostReadBeforeAGoodOneDoesntExcuseTheResult() {
        var screen = FeelScreenRead()
        let _: Int? = screen(isEmpty: { _ in false }, again: {}) { throw Lost() }
        let _: Int? = screen(isEmpty: { _ in false }, again: {}) { 1 }
        let unsure = judged([.success([]), .success([])]).result, explained = screen.explain(unsure)
        #expect(!unsure.passed && explained.summary == unsure.summary)
        #expect(explained.text.contains("reading the screen failed"), "the reason is still in the report")
    }

    /// #676: a hung read left no frame to take a picture with, and later reads worked.
    @Test func aPictureThatCouldntBeTakenNeverPasses() {
        let pass = judged([.success([button])]).result
        let empty = Result<Int, any Error>.success(0)
        for (answer, seconds, reason) in [(.failure(Lost()), 30.2, "Timed out while evaluating UI query."),
                                          (empty, 30.2, "a read of the app hung for 30 s and came back empty"),
                                          (empty, 0.1, "the app came back with an empty frame, twice")] {
            var screen = FeelScreenRead()
            let _: Int? = screen(isEmpty: { $0 == 0 }, again: {}) { try answer.get() }
            screen.loseFrame(after: seconds, unread: false)
            let _: Int? = screen(isEmpty: { $0 == 0 }, again: {}) { 1 }
            let first = screen.explain(pass), second = screen.explain(pass)
            #expect(!first.passed && first.summary == "could not check: reading the screen failed: \(reason)")
            #expect(second.passed, "a reason is said once")
        }
    }

    /// A control missing from a read that worked may be the app's fault, so the picture lost beside it isn't said first.
    @Test func aPictureLostBesideAMissingControlDoesntExcuseIt() {
        let gap = FeelBarGap(left: "a", right: "b", frame: CGRect(x: 0, y: 0, width: 8, height: 20), edges: nil)
        // Whether the check's own read worked, and how many of its two pieces it found.
        for (worked, found, excused) in [(true, 1, false), (true, 2, true), (false, 0, true)] {
            var screen = FeelScreenRead()
            func read(_ works: Bool) { let _: Int? = screen(isEmpty: { _ in false }, again: {}) { guard works else { throw Lost() }; return 1 } }
            read(worked)
            let before = screen.unread
            read(false) // for the picture
            screen.loseFrame(after: 30.2, unread: before)
            let result = FeelBar.check([gap], found: found, named: 2), explained = screen.explain(result)
            #expect(!explained.passed && explained.text.contains("Timed out while evaluating UI query."))
            #expect((explained.summary != result.summary) == excused, "\(explained.summary)")
        }
    }

    /// The check's own read was lost, and a good read for the picture doesn't make the missing words the app's fault.
    @Test func aGoodReadForThePictureDoesntHideTheChecksLostRead() {
        for (worked, blamesTheMac) in [(false, true), (true, false)] {
            var screen = FeelScreenRead()
            let _: Int? = screen(isEmpty: { _ in false }, again: {}) { guard worked else { throw Lost() }; return 1 }
            let before = screen.unread
            let _: Int? = screen(isEmpty: { _ in false }, again: {}) { 1 } // for the picture
            screen.foundFrame(unread: before)
            var result = judged([.success([button])]).result
            result.passed = false
            result.summary = "could not check: no words were on screen"
            result.findings = [.couldNotCheck("no words were on screen")]
            let summary = screen.explain(result).summary
            #expect((summary == "could not check: reading the screen failed: Timed out while evaluating UI query.") == blamesTheMac, "\(summary)")
        }
    }

    /// The app's own hang outranks a lost read, or `ci-ui-infra.sh` would run the phone again for it.
    @Test func aPictureLostToAnAppThatHungBlamesTheApp() {
        var screen = FeelScreenRead()
        screen.losePicture("Timed out while evaluating UI query.")
        screen.losePicture("process main thread busy for 30.0s")
        screen.startCheck()
        let result = screen.explain(judged([.success([button])]).result)
        #expect(!result.passed && result.summary == "could not check: reading the screen failed: process main thread busy for 30.0s")
    }
}
