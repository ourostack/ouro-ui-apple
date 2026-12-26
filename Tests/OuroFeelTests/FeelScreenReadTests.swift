import CoreGraphics
import Testing
@testable import OuroFeelCore

/// One lost read of the screen isn't an empty screen (#549).
@Suite struct ScreenReadTests {
    struct Lost: Error, CustomStringConvertible { let description = "Timed out while evaluating UI query." }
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
}
