import OuroHXTesting
import XCTest

/// Both halves of the fixture's walk. Each phone allows notifications and says hello to the other. Where pushes work, it
/// also gets its own token from APNs, has the backend push the other phone, and waits for the push the other one sent.
final class TwoPhonesTests: XCTestCase {
    @MainActor func testPhoneA() async throws { try await walk() }
    @MainActor func testPhoneB() async throws { try await walk() }

    @MainActor private func walk() async throws {
        continueAfterFailure = false
        let phone = try OuroPhone(self)
        let port = try XCTUnwrap(phone.backendPort)
        let app = XCUIApplication()
        app.launch()
        try phone.tap(app.buttons["notify"], "notify")
        try phone.allowNotifications()
        try phone.post("hello", phone.role.rawValue)
        XCTAssertEqual(try phone.wait(for: "hello"), phone.role.other.rawValue)
        let answer = try await Self.backend(port)
        XCTAssertEqual(answer, 200, "a simulator reaches the backend")
        phone.shot("allowed")
        guard phone.getsPushes else { return }

        let label = app.staticTexts["token"]
        let answered = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in label.label != "none" }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [answered], timeout: 180), .completed, "APNs never answered")
        XCTAssertNotNil(label.label.wholeMatch(of: /[0-9a-f]{32,}/), "APNs gave no token: \(label.label)")
        try phone.post("token", label.label)
        let other = try phone.wait(for: "token")
        XCTAssertNotEqual(other, label.label, "the two phones are one phone")
        phone.goHome()
        try phone.post("home")
        try phone.wait(for: "home")
        let sent = try await Self.backend(port, push: ["token": other, "words": "phone \(phone.role.rawValue) says hi"])
        XCTAssertEqual(sent, 200, "APNs took the push")
        try phone.waitForPush(containing: "phone \(phone.role.other.rawValue) says hi").tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "tapping the push opens the app")
    }

    /// The backend's status code: whether it is up, or what APNs said to a push.
    private nonisolated static func backend(_ port: Int, push: [String: String]? = nil) async throws -> Int? {
        var request = URLRequest(url: try XCTUnwrap(URL(string: "http://127.0.0.1:\(port)/")))
        if let push {
            request.httpMethod = "POST"
            request.httpBody = try JSONEncoder().encode(push)
        }
        return (try await URLSession.shared.data(for: request).1 as? HTTPURLResponse)?.statusCode
    }
}
