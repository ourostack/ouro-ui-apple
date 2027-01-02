import Foundation
@testable import OuroA2UI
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
        #expect(first.reports + second.reports == [])
        await second.close()
    }

    /// A page's refresh spinner stops then, so it has to come after what the event changed.
    @Test func anEventIsAnsweredOnceWhatItChangedIsDrawn() async throws {
        let host = TestHost(try TestPlace())
        host.open()
        try await until("the first screen") { host.words == "none" }
        host.press("hello")
        host.press("again")
        try await until("both answers") { host.drawnAndAnswered.filter { $0 == "answered button" }.count == 2 }
        #expect(host.drawnAndAnswered == ["none", "hello", "answered button", "again", "answered button"])
        await host.close()
    }

    /// Nobody answers once the host has gone, and a page's spinner would turn for good.
    @Test @MainActor func aHostThatGoesEndsEveryWait() async throws {
        let place = try TestPlace()
        var host: OuroAppHost? = OuroAppHost(store: place.store, rules: AnyScreen()) { _ in OuroAppReply() }
        let answers = try #require(host?.answers)
        var (isSent, isOver) = (false, false)
        Task {
            await answers.answer(to: "page") { isSent = true }
            isOver = true
        }
        try await until("the wait") { isSent }
        #expect(!isOver)
        host = nil
        try await until("the end of it") { isOver }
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

    /// The first one's shared code saves after every answer, so only the two seconds make it let go. The one that was waiting already
    /// tries for the lock far more often than the one where somebody tapped.
    @Test func ofThreeHostsTheOneWhereSomebodyTappedGetsTheStore() async throws {
        let place = try TestPlace()
        let first = TestHost(place), third = TestHost(place)
        let second = TestHost(place, pace: OuroAppEngine.Pace(lockTry: .milliseconds(5), lockLeft: .seconds(30)))
        first.open()
        try await until("the first screen") { first.words == "none" }
        second.open()
        try await until("the page, in the second host") { second.fallbacks == [.storeInUse] }
        third.open()
        try await until("the page, in the third host") { third.fallbacks == [.storeInUse] }
        first.engine.send(OuroAppEvent(id: "button", "press", value: ["endless": true]), drawn: try #require(first.tree))
        try await until("the first of many saves") { first.words == "again" && first.answers["job-1"] == .ok(.null) }

        third.engine.carryOn()
        try await until("the screen, in the third host") { third.words == "again" }
        #expect(first.fallbacks == [.storeInUse])
        #expect(second.messages.isEmpty, "the host that was only waiting took the store first")
        await first.close()
        await second.close()
        await third.close()
    }

    /// The lock is free, but somebody has just chosen to carry on in another host that hasn't tried for it yet.
    @Test func aHostThatIsOpeningLeavesTheStoreToTheOneWhereSomebodyTapped() async throws {
        let place = try TestPlace()
        let asks = place.store.hostFolder.appending(path: "asks", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: asks, withIntermediateDirectories: true)
        try Data().write(to: asks.appending(path: "another"))
        let host = TestHost(place)
        host.open()
        try await until("the screen, once the other had its turn") { host.words == "none" }
        #expect(host.fallbacks == [.storeInUse])
        await host.close()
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
        host.engine.push(["slow": true])
        try await until("the slow job") { host.slowJobs == 1 }
        host.engine.timeUp()
        let lock = OuroAppLock(place.store)
        guard case .got = lock.take() else { return #expect(Bool(false), "the host still has the lock") }
        // The shared code had answered it, so it was the shared code's to keep.
        #expect(try OuroAppInbox(place.store).all().isEmpty)
        lock.release()
        await host.close()
    }

    @Test func timeUpKeepsAPushThatWasNotAnswered() async throws {
        let place = try TestPlace()
        let stuck = DispatchSemaphore(value: 0)
        let host = TestHost(place, hangAtPush: stuck)
        host.open(inBack: true)
        host.engine.push(["from": "Sam"])
        try await until("the push") { host.messages.contains { $0.content == .device(.push(["from": "Sam"])) } }
        host.engine.timeUp()
        #expect(try OuroAppInbox(place.store).all().map(\.value) == [["push": ["from": "Sam"]]])
        stuck.signal()
        await host.close()
    }

    @Test func aPushIsWrittenDownBeforePushReturnsAndGoesOnceAnswered() async throws {
        let place = try TestPlace()
        let stuck = DispatchSemaphore(value: 0)
        let host = TestHost(place, hangAtPush: stuck)
        let inbox = OuroAppInbox(place.store)
        host.open()
        host.engine.push(["from": "Sam"])
        #expect(try inbox.all().map(\.value) == [["push": ["from": "Sam"]]], "the host may still be opening")
        try await until("the push") { host.messages.contains { $0.content == .device(.push(["from": "Sam"])) } }
        host.engine.push(["from": "Kim"])
        #expect(try inbox.all().map(\.value) == [["push": ["from": "Sam"]], ["push": ["from": "Kim"]]])
        stuck.signal()
        stuck.signal()
        try await until("both to be answered") { try inbox.all().isEmpty }
        #expect(host.errands.isEmpty, "each came once, as the push it was")
        #expect(host.messages.filter { if case .device(.push) = $0.content { true } else { false } }.count == 2)
        await host.close()
    }

    /// `tries` is what another process has counted for it. Nil: that process has finished with it.
    @Test(arguments: [nil, 1, 2], [false, true]) func aPushAnotherProcessTookWhileThisOneOpenedIsLeftAsItIs(tries: Int?, isBusy: Bool) async throws {
        let place = try TestPlace()
        let lock = OuroAppLock(place.store), inbox = OuroAppInbox(place.store)
        guard case .got = lock.take() else { return #expect(Bool(false), "a new store has a lock already") }
        let host = TestHost(place, pace: OuroAppEngine.Pace(lockBusy: isBusy ? .milliseconds(500) : .seconds(30)))
        host.open()
        host.engine.push(["from": "Sam"])
        var entry = try #require(try inbox.all().first)
        if let tries {
            entry.tries = tries
            try inbox.put(entry)
        } else {
            try inbox.delete(entry)
        }
        if isBusy { try await until("the page for a store in use") { host.fallbacks == [.storeInUse] } }
        #expect(try inbox.all().map(\.tries) == (tries.map { [$0] } ?? []))
        lock.release()
        try await until("the first screen") { host.words != nil }
        if tries == 1 { try await until("an empty inbox") { try inbox.all().isEmpty } }
        await host.close()
        let given = host.messages.filter { if case .device(.push) = $0.content { true } else { false } }.count + host.errands.count
        #expect(given == (tries == 1 ? 1 : 0))
        #expect(try inbox.all().map(\.tries) == (tries == 2 ? [2] : []))
    }

    @Test func aPushThatCouldNotBeWrittenIsWrittenBeforeTheAppSleeps() async throws {
        let place = try TestPlace()
        let stuck = DispatchSemaphore(value: 0)
        let host = TestHost(place, hangAtPush: stuck)
        let inbox = OuroAppInbox(place.store)
        host.open(inBack: true)
        host.engine.push(["from": "Sam"])
        try await until("the push") { host.messages.contains { $0.content == .device(.push(["from": "Sam"])) } }
        try FileManager.default.removeItem(at: inbox.folder)
        try Data().write(to: inbox.folder)
        host.engine.push(["from": "Kim"])
        try FileManager.default.removeItem(at: inbox.folder)
        host.engine.timeUp()
        #expect(try inbox.all().map(\.value) == [["push": ["from": "Kim"]]])
        stuck.signal()
        await host.close()
    }

    @Test func aPushWrittenAsTheAppSleepsDoesNotWakeIt() async throws {
        let place = try TestPlace()
        let stuck = DispatchSemaphore(value: 0)
        let host = TestHost(place, hangAtPush: stuck)
        let inbox = OuroAppInbox(place.store), lock = OuroAppLock(place.store)
        host.open(inBack: true)
        try await pushOneThatCannotBeWritten(host, inbox)
        // The folder's own news comes while the push is still unwritten.
        let other = inbox.folder.appending(path: "other")
        try Data().write(to: other)
        try FileManager.default.removeItem(at: other)
        try await Task.sleep(for: .milliseconds(300))
        host.engine.timeUp()
        try await Task.sleep(for: .milliseconds(600))
        guard case .got = lock.take() else { return #expect(Bool(false), "its own push made it take the lock again") }
        lock.release()
        #expect(try inbox.all().map(\.value).contains(["push": ["from": "Kim"]]))
        stuck.signal()
        try place.store.leaveErrand(["from": "another process"])
        try await until("the errand") { host.errands.contains(["from": "another process"]) }
        await host.close()
    }

    @Test func aPushThatCouldNotBeWrittenIsWrittenWhenClosingTakesTooLong() async throws {
        let place = try TestPlace()
        let stuck = DispatchSemaphore(value: 0)
        let host = TestHost(place, hangAtPush: stuck, pace: OuroAppEngine.Pace(giveUp: .milliseconds(100)))
        let inbox = OuroAppInbox(place.store)
        host.open()
        try await pushOneThatCannotBeWritten(host, inbox)
        await host.close()
        #expect(try inbox.all().map(\.value).contains(["push": ["from": "Kim"]]))
        stuck.signal()
    }

    /// The brain hangs on Sam's push, and the disk refuses Kim's. It takes writes again after this.
    private func pushOneThatCannotBeWritten(_ host: TestHost, _ inbox: OuroAppInbox) async throws {
        host.engine.push(["from": "Sam"])
        try await until("the push") { host.messages.contains { $0.content == .device(.push(["from": "Sam"])) } }
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: inbox.folder.path)
        host.engine.push(["from": "Kim"])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: inbox.folder.path)
        #expect(try inbox.all().map(\.value) == [["push": ["from": "Sam"]]])
    }

    @Test func aPushThatCannotBeWrittenStillArrives() async throws {
        let place = try TestPlace()
        let inbox = OuroAppInbox(place.store)
        try Data().write(to: inbox.folder)
        let host = TestHost(place)
        host.engine.open(link: nil, inBack: false)
        host.engine.push(["from": "Sam"])
        try FileManager.default.removeItem(at: inbox.folder)
        try await until("the push") { host.messages.contains { $0.content == .device(.push(["from": "Sam"])) } }
        await host.close()
        #expect(try inbox.all().isEmpty)
    }

    @Test func itLetsGoInTheBackAndCarriesOnInFront() async throws {
        let place = try TestPlace()
        let host = TestHost(place)
        host.open()
        try await until("the first screen") { host.words == "none" }
        host.engine.update { $0.textSize = 2 }
        host.engine.goToBack()
        let lock = OuroAppLock(place.store)
        try await until("the lock") { if case .got = lock.take() { true } else { false } }
        lock.release()
        host.engine.comeToFront()
        try await until("the front") { host.messages.contains { $0.content == .life(.foreground) } }
        host.press("after")
        try await until("the save") { (try? OuroAppStorage(place.store).fileData("words.txt")) == Data("after".utf8) }
        #expect(host.messages.filter { if case .start = $0.content { true } else { false } }.count == 1, "nothing changed the store, so it carries on")
        #expect(host.messages.contains { $0.content == .device(.textSize(2)) })
        #expect(host.reports.isEmpty)
        await host.close()
    }

    @Test func itSaysWhetherTheDeviceIsShutAtTheStartAndWhenThatChanges() async throws {
        let host = TestHost(try TestPlace())
        host.engine.update { $0.foldedShut = true }
        host.open()
        try await until("the first screen") { host.words == "none" }
        guard case .start(let start) = host.messages.first?.content else { return #expect(Bool(false), "it didn't start first") }
        #expect(start.device.foldedShut)
        for shut in [true, false, false, true] { host.engine.update { $0.foldedShut = shut } }
        try await until("the changes") { host.messages.last?.content == .device(.foldedShut(true)) }
        let changes = host.messages.map(\.content).filter { if case .device = $0 { true } else { false } }
        #expect(changes == [.device(.foldedShut(false)), .device(.foldedShut(true))])
        await host.close()
    }

    /// A view hears its hinge only some time after it appears.
    @Test(arguments: [true, false]) func aFoldablesStartWaitsForItsHinge(saysHinge: Bool) async throws {
        let host = TestHost(try TestPlace(), pace: OuroAppEngine.Pace(hinge: saysHinge ? .seconds(60) : .milliseconds(300)), awaitsHinge: true)
        host.open()
        if saysHinge {
            try await Task.sleep(for: .milliseconds(200))
            #expect(host.messages.isEmpty)
            host.engine.hingeIs(shut: true)
            // Its view is on its way to the other screen.
            host.engine.hingeIs(shut: nil)
        }
        try await until("the first screen") { host.words == "none" }
        guard case .start(let start) = host.messages.first?.content else { return #expect(Bool(false), "it didn't start first") }
        #expect(start.device.foldedShut == saysHinge)
        await host.close()
        #expect(!host.messages.contains { if case .device = $0.content { true } else { false } }, "the start had said it")
    }

    /// The person can leave, or the app can end, before the hinge is heard.
    @Test(arguments: [true, false]) func whatComesWhileAFoldableWaitsForItsHingeIsKept(goesToBack: Bool) async throws {
        let place = try TestPlace()
        let host = TestHost(place, pace: OuroAppEngine.Pace(hinge: .seconds(60)), awaitsHinge: true)
        host.open(link: "app://note")
        host.engine.push(["tapped": true])
        #expect(try OuroAppInbox(place.store).all().map(\.value) == [["link": "app://note"], ["push": ["tapped": true]]])
        #expect(host.messages.isEmpty)
        if goesToBack {
            host.engine.goToBack()
            try await until("the push") { host.messages.contains { $0.content == .device(.push(["tapped": true])) } }
            #expect(host.messages.dropFirst().first?.content == .device(.link("app://note")))
        }
        await host.close()
        guard case .start = host.messages.first?.content else { return #expect(Bool(false), "it didn't start first") }
    }

    @Test func closingWaitsForAJobThatIsStillRunning() async throws {
        let place = try TestPlace()
        let host = TestHost(place, pace: OuroAppEngine.Pace(giveUp: .milliseconds(100)))
        host.open()
        try await until("the first screen") { host.words == "none" }
        host.engine.send(OuroAppEvent(id: "button", "press", value: ["finish": true]), drawn: try #require(host.tree))
        try await until("the job") { host.finishing == 1 }
        await host.close()
        #expect(host.finishing == 2, "it closed before the job had ended")
        let lock = OuroAppLock(place.store)
        guard case .got = lock.take() else { return #expect(Bool(false), "a closed host still has the lock") }
        lock.release()
    }

    @Test func closingWaitsForAJobWhenAnotherHostHasTheStore() async throws {
        let place = try TestPlace()
        let first = TestHost(place, pace: OuroAppEngine.Pace(lockTry: .milliseconds(20), lockBusy: .milliseconds(50), giveUp: .milliseconds(100)))
        first.open()
        try await until("the first screen") { first.words == "none" }
        first.engine.send(OuroAppEvent(id: "button", "press", value: ["finish": true]), drawn: try #require(first.tree))
        try await until("the job") { first.finishing == 1 }
        first.engine.goToBack()
        let lock = OuroAppLock(place.store)
        try await until("the lock") { if case .got = lock.take() { true } else { false } }
        #expect(first.finishing == 1, "the job ended before the test could begin")
        await first.close()
        #expect(first.finishing == 2, "it closed before the job had ended")
        lock.release()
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
            host.engine.push(["slow": true])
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
    func delete(_ name: String) throws(OuroAppFailure) { guard kept.withLock({ $0.removeValue(forKey: name) }) != nil else { throw .missing } }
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
        /// 1 once it has begun, and 2 once it has ended.
        var finishing = 0
        var reports: [String] = []
    }

    private final class Box: Sendable { let seen = Mutex(Seen()) }

    let engine: OuroAppEngine
    private let box = Box()

    init(_ place: TestPlace, hang: DispatchSemaphore? = nil, hangAtPush: DispatchSemaphore? = nil,
         calendar: (@Sendable (Int64) -> (zone: OuroAppTimeZone, firstDayOfWeek: Int))? = nil, pace: OuroAppEngine.Pace = OuroAppEngine.Pace(),
         awaitsHinge: Bool = false) {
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
        jobs.kind("App.Finish") { _ in
            box.seen.withLock { $0.finishing = 1 }
            try await Task.sleep(for: .seconds(3))
            box.seen.withLock { $0.finishing = 2 }
            return .null
        }
        let brain = TestBrain()
        engine = OuroAppEngine(store: place.store, jobs: jobs, rules: AnyScreen(),
                               device: OuroAppMessage.Device(timeZone: OuroAppTimeZone(name: "Europe/Oslo", from: 0, until: 1, offsetSeconds: 3600, transitions: []), firstDayOfWeek: 1,
                                                             language: "nb-NO", isOnline: true, textSize: 1, reducedMotion: false),
                               calendar: calendar, pace: pace, awaitsHinge: awaitsHinge,
                               show: { shown in box.seen.withLock { $0.shown.append(shown) } },
                               report: { words in box.seen.withLock { $0.reports.append(words) } }) { message in
            box.seen.withLock { $0.messages.append(message) }
            if let hang { await Self.block(hang) }
            if let hangAtPush, case .device(.push) = message.content { await Self.block(hangAtPush) }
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
    var finishing: Int { box.seen.withLock(\.finishing) }
    var reports: [String] { box.seen.withLock(\.reports) }
    var tree: ComposedNode? { box.seen.withLock { $0.shown.compactMap { if case .draw(let tree) = $0 { tree } else { nil } }.last } }
    var drawnAndAnswered: [String] {
        box.seen.withLock { $0.shown.compactMap {
            switch $0 {
            case .draw(let tree): tree.props["words"]?.string
            case .answered(let id): "answered \(id)"
            default: nil
            }
        } }
    }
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
        /// It saves again after every save.
        var isEndless = false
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
                if event.value?["endless"] != nil {
                    state.isEndless = true
                    return save("again")
                }
                if event.value?["finish"] != nil { return OuroAppReply(jobs: [OuroAppJob(id: id(), .app(kind: "App.Finish", .null), finish: true)]) }
                return save(event.value?["words"]?.string ?? "")
            case .answer where state.isEndless: return save("again")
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
