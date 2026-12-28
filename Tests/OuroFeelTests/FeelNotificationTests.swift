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
