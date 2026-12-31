import Foundation
import OuroFeelCore
import Testing

@Suite struct FeelNotificationTests {
    private typealias Tap = FeelNotification.Tap
    private func good(_ start: FeelNotification.Start) -> Tap { Tap(start: start, opened: true, stayed: true, landed: true, watched: 5) }
    private func judge(_ taps: [Tap], ios: Int = 27) -> FeelResult { FeelNotification.check(taps, landing: "Chat", ios: ios) }

    @Test func aTapThatClosesTheAppFails() {
        let result = judge([Tap(start: .closed, opened: true, stayed: false, watched: 0.5), good(.background)])
        #expect(!result.passed)
        #expect(result.detections.map(\.what) == ["with the app closed, a tapped notification opened the app and it closed again within 0.500 s"])
    }

    @Test func aTapThatOpensNothingOrTheWrongScreenFails() {
        let result = judge([Tap(start: .closed), Tap(start: .background, opened: true, stayed: true, watched: 5)])
        #expect(result.detections.map(\.what) == ["with the app closed, a tapped notification didn't open the app",
                                                  "with the app in the background, a tapped notification opened the app, but \"Chat\" never showed"])
    }

    /// An app can be gone before the tap has come back, and that is told from one the tap never opened.
    @Test func anAppGoneBeforeItShowedIsToldAsClosed() {
        var gone = Tap(start: .background)
        gone.closedUnseen = true
        #expect(judge([Tap(start: .closed), gone]).detections.map(\.what) == [
            "with the app closed, a tapped notification didn't open the app",
            "with the app in the background, a tapped notification made the app close, and it was never seen in front"])
    }

    private struct Said: Error, CustomStringConvertible { var description: String }

    /// Follows a tap whose reads each take `seconds` and give what `reads` says; the last answer repeats.
    private func follow(_ reads: [Result<String, Said>], taking seconds: Double = 0.1, closesAt end: Double = .infinity) -> (tap: Tap, words: String?) {
        var clock = 0.0, asked = 0
        return FeelNotification.follow(.closed, now: { clock }, isInFront: { clock < end }, pause: { clock += $0 }) {
            clock += seconds
            defer { asked += 1 }
            return try reads[min(asked, reads.count - 1)].get()
        }
    }

    @Test func whatCouldNotBeReadIsNotCalledMissing() {
        let absent = Said(description: "Failed to get matching snapshot: No matches found for \"Chat\"")
        let twice = Said(description: "Failed to get matching snapshot: Multiple matching elements found for \"Chat\"")
        let hung = Said(description: "Failed to get snapshot: timed out")

        #expect(follow([.failure(absent)]).tap == Tap(start: .closed, opened: true, stayed: true, watched: follow([.failure(absent)]).tap.watched))
        #expect(follow([.failure(twice)]).tap.problem?.contains("Multiple matching") == true)
        // One hung read uses up the time. It is made once more, and that answer stands.
        #expect(follow([.failure(hung)], taking: 20).tap.problem?.contains("timed out") == true)
        #expect(follow([.failure(hung), .success("Dinner?")], taking: 20).words == "Dinner?")
        #expect(follow([.failure(hung), .failure(absent)], taking: 20).tap.problem == nil)
        // It shows late, or the app closes as it is read.
        #expect(follow([.failure(absent), .failure(absent), .success("Dinner?")]).tap.landed)
        let closed = follow([.failure(hung)], closesAt: 6).tap
        #expect(!closed.stayed && closed.problem == nil)
    }

    /// A banner that never came says nothing about the app, and half a check is no pass.
    @Test func whatWasNotTappedIsNotJudged() {
        for taps in [[good(.closed), Tap(start: .background, problem: "the notification's banner never showed")], [good(.closed)]] {
            let result = judge(taps)
            #expect(!result.passed)
            #expect(result.detections.isEmpty)
        }
    }

    @Test func aPassOnAnOlderIOSSaysWhatItCannotSee() {
        #expect(judge([good(.closed), good(.background)]).findings.isEmpty)
        let old = judge([good(.closed), good(.background)], ios: 26)
        #expect(old.passed)
        #expect(old.findings.map(\.note) == [true])
    }

    /// On a shut iPhone Duo, iOS 27.1 kept an app open that iOS 27.2 closes (ouro-ui-apple#803).
    @Test func aPassBeforeIOS27Point2SaysWhatItCanMiss() {
        for (major, minor, notes) in [(26, 5, 1), (27, 0, 1), (27, 1, 1), (27, 2, 0), (28, 0, 0)] {
            let result = FeelNotification.check([good(.closed), good(.background)], landing: "Chat", ios: major, minor: minor)
            #expect(result.passed && result.findings.filter(\.note).count == notes, "iOS \(major).\(minor)")
        }
    }

    @Test func thePayloadKeepsTheAppsKeys() throws {
        let data = try FeelNotification.request(["kind": "answer", "aps": ["thread-id": "a", "alert": "old"]], title: "Find me", to: "a.b", on: "phone")
        let request = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(request["app"] as? String == "a.b" && request["phone"] as? String == "phone")
        let all = try #require(request["payload"] as? [String: Any]), aps = try #require(all["aps"] as? [String: Any])
        #expect(all["kind"] as? String == "answer")
        #expect(aps["thread-id"] as? String == "a")
        #expect((aps["alert"] as? [String: String])?["title"] == "Find me")
    }
}
