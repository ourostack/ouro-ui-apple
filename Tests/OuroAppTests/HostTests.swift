import Foundation
import OuroA2UI
import Synchronization
import Testing
@testable import OuroApp

/// The host with real files, a real lock and a real clock.
@Suite(.serialized) struct HostTests {
    @Test func savesAndOpensAgainAsItWas() async throws {
        let place = try TestPlace()
        let first = TestHost(place)
        first.open()
        try await until("the first screen") { first.words == "none" }
        first.press("hello")
        try await until("the saved words") { first.words == "hello" }
        await first.close()

        let second = TestHost(place)
        second.open()
        try await until("the words from before") { second.words == "hello" }
        await second.close()
    }

    @Test func aSecondHostWaitsAndWhatItWasOpenedForArrives() async throws {
        let place = try TestPlace()
        let first = TestHost(place), second = TestHost(place)
        first.open()
        try await until("the first screen") { first.words == "none" }
        second.open(link: "app://note")
        try await until("the page for a store in use") { second.fallbacks == [.storeInUse] }
        try await until("the link, in the first host") { first.errands.contains(["link": "app://note"]) }
        #expect(second.messages.isEmpty)

        second.engine.carryOn()
        try await until("the page, in the first host") { first.fallbacks == [.storeInUse] }
        try await until("the screen, in the second host") { second.words == "app://note" }
        #expect(second.errands.isEmpty, "the first host had finished with the link")
        let closing = ContinuousClock.now
        await first.close()
        #expect(ContinuousClock.now - closing < .seconds(15), "it waited for a store the second host has")
        await second.close()
    }

    @Test func anErrandLeftByAnotherProcessArrivesAtOnce() async throws {
        let place = try TestPlace()
        let host = TestHost(place)
        host.open()
        try await until("the first screen") { host.words == "none" }
        try place.store.leaveErrand(["push": 9_007_199_254_740_993])
        try await until("the errand") { host.errands == [["push": 9_007_199_254_740_993]] }
        try await until("an empty inbox") { try OuroAppInbox(place.store).all().isEmpty }
        await host.close()
    }

    @Test func aBrainThatHangsShowsTheFallbackAndLetsGo() async throws {
        let place = try TestPlace()
        let stuck = DispatchSemaphore(value: 0)
        let host = TestHost(place, hang: stuck)
        host.open()
        try await until("the fallback") { host.fallbacks == [.brainStopped] }
        let next = TestHost(place)
        next.open()
        try await until("the next host's screen") { next.words == "none" }
        stuck.signal()
        await next.close()
    }

    @Test func timeUpLetsGoBeforeItReturns() async throws {
        let place = try TestPlace()
        let host = TestHost(place)
        host.open(inBack: true)
        host.engine.tell(.push(["slow": true]))
        try await until("the slow job") { host.slowJobs == 1 }
        host.engine.timeUp()
        let lock = OuroAppLock(place.store)
        guard case .got = lock.take() else { return #expect(Bool(false), "the host still has the lock") }
        // A sleeping app can be ended, so the push is kept in case.
        #expect(try OuroAppInbox(place.store).all().count <= 1)
        lock.release()
        await host.close()
    }

    @Test func aJobPastItsLimitIsStopped() async throws {
        let place = try TestPlace()
        let host = TestHost(place)
        host.open()
        try await until("the first screen") { host.words == "none" }
        host.engine.send(OuroAppEvent(id: "button", "press", value: ["late": true]), drawn: try #require(host.tree))
        try await until("the answer") { host.answers["late"] == .failed(.timedOut) }
        try await until("the job's end") { host.lateJobStopped }
        await host.close()
    }

    @Test func nothingStaysAfterFiftyHosts() async throws {
        let place = try TestPlace()
        var engines: [Weak] = []
        for round in 0..<50 {
            let host = TestHost(place)
            engines.append(Weak(host.engine))
            host.open(link: "app://\(round)")
            host.engine.tell(.push(["slow": true]))
            // Some close before they have opened, and some in the middle of their work.
            if round % 5 != 0 { try await until("round \(round)") { host.slowJobs == 1 } }
            host.press("round \(round)")
            await host.close()
        }
        try await until("every host to go") { engines.allSatisfy { $0.engine == nil } }
    }
}

struct Weak { weak var engine: OuroAppEngine?; init(_ engine: OuroAppEngine) { self.engine = engine } }

/// A store in a folder of its own, gone when the test is over.
final class TestPlace: Sendable {
    let store: OuroAppStore
    private let isTemporary: Bool

    /// A store that somebody else tidies up.
    init(_ store: OuroAppStore) {
        self.store = store
        isTemporary = false
    }

    init() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "OuroAppTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store = OuroAppStore(folder: folder, keys: TestKeys())
        isTemporary = true
    }

    deinit { if isTemporary { try? FileManager.default.removeItem(at: store.folder) } }
}

final class TestKeys: OuroAppKeys {
    private let kept = Mutex<[String: Data]>([:])
    func read(_ name: String) throws(OuroAppFailure) -> Data {
        guard let data = kept.withLock({ $0[name] }) else { throw .missing }
        return data
    }
    func write(_ name: String, _ data: Data) throws(OuroAppFailure) { kept.withLock { $0[name] = data } }
}

struct AnyScreen: OuroAppScreenRules {
    func problems(in tree: ComposedNode) -> [String] { [] }
    func problems(with event: OuroAppEvent, on tree: ComposedNode, drawn: ComposedNode) -> [String] { [] }
}

/// A host whose brain shows some words, saves the words of each press, and does two odd jobs.
final class TestHost: Sendable {
    private struct Seen {
        var shown: [OuroAppEngine.Shown] = []
        var messages: [OuroAppMessage] = []
        var slowJobs = 0
        var lateJobStopped = false
        var reports: [String] = []
    }

    private final class Box: Sendable { let seen = Mutex(Seen()) }

    let engine: OuroAppEngine
    private let box = Box()

    init(_ place: TestPlace, hang: DispatchSemaphore? = nil) {
        let box = box
        var jobs = OuroAppJobs()
        jobs.kind("App.Slow") { _ in
            box.seen.withLock { $0.slowJobs += 1 }
            try await Task.sleep(for: .seconds(60))
            return .null
        }
        jobs.kind("App.Late", limit: .milliseconds(50)) { _ in
            do { try await Task.sleep(for: .seconds(60)) } catch { box.seen.withLock { $0.lateJobStopped = true } }
            return .null
        }
        let brain = TestBrain()
        engine = OuroAppEngine(store: place.store, jobs: jobs, rules: AnyScreen(),
                               device: OuroAppMessage.Device(timeZone: "Europe/Oslo", language: "nb-NO", isOnline: true, textSize: 1, reducedMotion: false),
                               show: { shown in box.seen.withLock { $0.shown.append(shown) } },
                               report: { words in box.seen.withLock { $0.reports.append(words) } }) { message in
            box.seen.withLock { $0.messages.append(message) }
            if let hang { await Self.block(hang) }
            return brain.reply(to: message)
        }
    }

    private static func block(_ stuck: DispatchSemaphore) async { waitHere(stuck) }
    private static func waitHere(_ stuck: DispatchSemaphore) { stuck.wait() }

    func open(link: String? = nil, inBack: Bool = false) { engine.open(link: link, inBack: inBack) }
    func press(_ words: String) {
        engine.send(OuroAppEvent(id: "button", "press", value: ["words": .string(words)]), drawn: tree ?? TestBrain.screen(""))
    }
    func close() async { await withCheckedContinuation { done in engine.close { done.resume() } } }

    var messages: [OuroAppMessage] { box.seen.withLock(\.messages) }
    var slowJobs: Int { box.seen.withLock(\.slowJobs) }
    var lateJobStopped: Bool { box.seen.withLock(\.lateJobStopped) }
    var reports: [String] { box.seen.withLock(\.reports) }
    var tree: ComposedNode? { box.seen.withLock { $0.shown.compactMap { if case .draw(let tree) = $0 { tree } else { nil } }.last } }
    var words: String? { tree?.props["words"]?.string }
    var fallbacks: [OuroAppFallback] { box.seen.withLock { $0.shown.compactMap { if case .fallback(let reason) = $0 { reason } else { nil } } } }
    var errands: [OuroAppValue] { messages.compactMap { if case .errand(_, let value) = $0.content { value } else { nil } } }
    var answers: [String: OuroAppAnswer] {
        Dictionary(messages.compactMap { if case .answer(let id, let answer) = $0.content { (id, answer) } else { nil } }) { $1 }
    }
}

/// It gets one message at a time, so its state needs no more than a lock.
final class TestBrain: Sendable {
    private struct State {
        var words = "none"
        var next = 0
    }
    private let state = Mutex(State())

    static func screen(_ words: String) -> ComposedNode {
        ComposedNode(id: "button", component: "Button", props: ["words": .string(words)], children: [])
    }

    func reply(to message: OuroAppMessage) -> OuroAppReply {
        state.withLock { state in
            func id() -> String {
                state.next += 1
                return "job-\(state.next)"
            }
            func save(_ words: String) -> OuroAppReply {
                state.words = words
                return OuroAppReply(tree: Self.screen(words), jobs: [OuroAppJob(id: id(), .fileWrite(path: "words.txt", Data(words.utf8)))])
            }
            switch message.content {
            case .start(let start):
                state = State()
                if let link = start.link { return save(link) }
                return OuroAppReply(jobs: [OuroAppJob(id: "read", .fileRead(path: "words.txt"))])
            case .answer("read", let answer):
                state.words = answer.value?.bytes.map { String(decoding: $0, as: UTF8.self) } ?? "none"
                return OuroAppReply(tree: Self.screen(state.words))
            case .event(let event):
                if event.value?["late"] != nil { return OuroAppReply(jobs: [OuroAppJob(id: "late", .app(kind: "App.Late", .null))]) }
                return save(event.value?["words"]?.string ?? "")
            case .errand(let errand, let value):
                var reply = value["link"]?.string.map(save) ?? OuroAppReply()
                reply.errandsDone = [errand]
                return reply
            case .device(.push(let value)) where value["slow"] != nil:
                return OuroAppReply(jobs: [OuroAppJob(id: id(), .app(kind: "App.Slow", .null))])
            default: return OuroAppReply()
            }
        }
    }
}

/// Waits for something that takes a while on a busy machine. It fails by name after a minute.
func until(_ what: String, isolation: isolated (any Actor)? = #isolation, _ holds: () throws -> Bool) async throws {
    let end = ContinuousClock.now + .seconds(60)
    while try !holds() {
        guard ContinuousClock.now < end else { throw TimedOut(what: what) }
        try await Task.sleep(for: .milliseconds(10))
    }
}

struct TimedOut: Error { var what: String }
