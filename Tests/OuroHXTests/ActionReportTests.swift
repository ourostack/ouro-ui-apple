#if canImport(AuthenticationServices) && canImport(LocalAuthentication)
import AuthenticationServices
import LocalAuthentication
#endif
import Foundation
import OuroHX
import Synchronization
import Testing

private final class Heard: Sendable {
    private let list = Mutex<[OuroActionReport]>([])
    var reports: [OuroActionReport] { list.withLock { $0 } }
    func add(_ report: OuroActionReport) { list.withLock { $0.append(report) } }
}

private struct Broke: Error, Equatable {}

/// One at a time, because they share the app's one place for reports.
@Suite(.serialized) struct ActionReportTests {
    private func hearing(_ body: (Heard) async throws -> Void) async rethrows {
        let heard = Heard()
        let unplug = OuroReports.onActionReport { heard.add($0) }
        defer { unplug() }
        try await body(heard)
    }

    private func keys(_ report: OuroActionReport) throws -> [String] {
        let sent = try JSONSerialization.jsonObject(with: JSONEncoder().encode(report))
        return try #require(sent as? NSDictionary).allKeys.compactMap { $0 as? String }.sorted()
    }

    @Test func nothingLeavesAnAppThatPluggedNothingIn() async {
        let heard = Heard()
        let unplug = OuroReports.onActionReport { heard.add($0) }
        unplug()
        #expect(await OuroReports.reportAction("recipe-save") { 1 } == 1)
        OuroReports.startActionReport("recipe-save")(.worked)
        #expect(heard.reports.isEmpty)
    }

    @Test func aReportIsTheSharedShapeAndNothingElse() async throws {
        try await hearing { heard in
            await OuroReports.reportAction("recipe-save", saw: OuroActionTry(experiment: "save-words", version: "short")) {
                try? await Task.sleep(for: .milliseconds(30))
            }
            await OuroReports.reportAction("recipe-save") {}
            try #require(heard.reports.count == 2)
            let (tried, plain) = (heard.reports[0], heard.reports[1])
            #expect(tried.action == "recipe-save" && tried.outcome == .worked && tried.ms >= 30)
            #expect(tried.experiment == "save-words" && tried.version == "short")
            #expect(try keys(tried) == ["action", "experiment", "ms", "outcome", "version"])
            #expect(try keys(plain) == ["action", "ms", "outcome"])
        }
    }

    @Test func itHandsBackTheResultOrTheErrorAndSaysHowItEnded() async {
        await hearing { heard in
            #expect(await OuroReports.reportAction("plain") { 7 } == 7)
            #expect(throws: Broke()) { try OuroReports.reportAction("plain") { throw Broke() } }
            #expect(await OuroReports.reportAction("waits") { await Task.yield(); return false } == false)
            await #expect(throws: Broke()) { try await OuroReports.reportAction("waits") { await Task.yield(); throw Broke() } }
            let status = await OuroReports.reportAction("waits", worked: { $0 == 200 }) { await Task.yield(); return 404 }
            #expect(status == 404)
            #expect(heard.reports.map(\.outcome) == [.worked, .failed, .failed, .failed, .failed])
        }
    }

    @Test(arguments: [CancellationError(), URLError(.cancelled), CocoaError(.userCancelled)] as [any Error])
    func stoppingItIsCancelled(error: any Error) async {
        await hearing { heard in
            _ = try? await OuroReports.reportAction("recipe-save") { await Task.yield(); throw error }
            #expect(heard.reports.map(\.outcome) == [.cancelled])
        }
    }

    #if canImport(AuthenticationServices) && canImport(LocalAuthentication) && !os(tvOS) && !os(watchOS)
    @Test(arguments: [
        ASAuthorizationError(.canceled), ASWebAuthenticationSessionError(.canceledLogin), LAError(.userCancel),
        URLError(.userCancelledAuthentication),
    ] as [any Error])
    func backingOutOfASignInIsCancelled(error: any Error) async {
        await hearing { heard in
            _ = try? await OuroReports.reportAction("sign-in") { await Task.yield(); throw error }
            #expect(heard.reports.map(\.outcome) == [.cancelled])
        }
    }
    #endif

    @Test func aReturnedRefusalIsNotWorked() async throws {
        func answer(_ status: Int) throws -> URLResponse {
            let url = try #require(URL(string: "https://example.com"))
            return try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
        }
        let (fine, refused) = (try answer(201), try answer(403))
        await hearing { heard in
            OuroReports.reportAction("save") { (Data(), fine) }
            OuroReports.reportAction("save") { (Data(), refused) }
            OuroReports.reportAction("save") { refused }
            OuroReports.reportAction("save") { Result<Int, any Error>.success(1) }
            OuroReports.reportAction("save") { Result<Int, any Error>.failure(Broke()) }
            OuroReports.reportAction("save") { Result<Int, any Error>.failure(CancellationError()) }
            OuroReports.reportAction("save", worked: { _ in true }) { refused }
            #expect(heard.reports.map(\.outcome) == [.worked, .failed, .failed, .worked, .failed, .cancelled, .worked])
        }
    }

    @Test func aCancelledTaskIsCancelledWhateverItThrowsAndRunningOutOfTimeIsFailed() async {
        await hearing { heard in
            let task = Task {
                try await OuroReports.reportAction("recipe-save") {
                    do { try await Task.sleep(for: .seconds(60)) } catch { throw Broke() }
                }
            }
            task.cancel()
            _ = await task.result
            _ = try? await OuroReports.reportAction("recipe-save") { await Task.yield(); throw URLError(.timedOut) }
            #expect(heard.reports.map(\.outcome) == [.cancelled, .failed])
        }
    }

    @Test func onlyTheFirstFinishCounts() async {
        await hearing { heard in
            let finish = OuroReports.startActionReport("recipe-save")
            finish(.failed)
            finish(.worked)
            #expect(heard.reports.map(\.outcome) == [.failed])
        }
    }

    @Test func aFunctionThatFailsBreaksNothingAndTheOthersStillHear() async {
        let unplug = OuroReports.onActionReport { _ in throw Broke() }
        defer { unplug() }
        await hearing { heard in
            #expect(await OuroReports.reportAction("recipe-save") { 7 } == 7)
            #expect(heard.reports.count == 1)
        }
    }

    @Test(arguments: [
        ("recipe-save", true), ("a", true), ("step_2-of-10", true), (String(repeating: "a", count: 40), true),
        (String(repeating: "a", count: 41), false), ("", false), ("Recipe", false), ("2-eggs", false), ("-save", false),
        ("save-", false), ("save--now", false), ("my recipe", false), ("code-123", false), ("caf\u{e9}", false),
    ])
    func aNameThatIsNotFromCodeIsReportedAsOther(name: String, passes: Bool) async {
        await hearing { heard in
            OuroReports.startActionReport("save", saw: OuroActionTry(experiment: "words", version: name))(.worked)
            #expect(heard.reports.map(\.version) == [passes ? name : "other"])
        }
    }

    @MainActor @Test func itRunsWhereItWasCalledFrom() async {
        let pressed = NSMutableArray()
        await OuroReports.reportAction("recipe-save") {
            pressed.add(1)
            await Task.yield()
            MainActor.assertIsolated()
        }
        #expect(pressed.count == 1)
    }
}
