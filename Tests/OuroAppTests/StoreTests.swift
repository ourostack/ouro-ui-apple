import Foundation
import Synchronization
import Testing
@testable import OuroApp

@Suite struct StoreTests {
    @Test func aSaveThatWasStoppedNeverChangesTheStore() throws {
        let place = try TestPlace()
        let storage = OuroAppStorage(place.store)
        try storage.writeFile("a/list.json", Data("old".utf8), OuroAppSavePermit())
        let permit = OuroAppSavePermit()
        #expect(permit.stop())
        #expect(throws: OuroAppFailure.cancelled) { try storage.writeFile("a/list.json", Data("new".utf8), permit) }
        #expect(throws: OuroAppFailure.cancelled) { try storage.deleteFile("a/list.json", permit) }
        #expect(throws: OuroAppFailure.cancelled) { try storage.writeKey("token", Data([1]), permit) }
        #expect(throws: OuroAppFailure.cancelled) { try storage.deleteKey("token", permit) }
        #expect(throws: OuroAppFailure.cancelled) { try storage.deleteSetting("name", permit) }
        #expect(try storage.fileData("/a/list.json") == Data("old".utf8))
        #expect(throws: OuroAppFailure.missing) { try storage.key("token") }
        #expect(try storage.read().revision == 1)
    }

    @Test func stoppingASaveWaitsForAChangeThatHasBegun() async throws {
        let permit = OuroAppSavePermit()
        let isHalfway = DispatchSemaphore(value: 0), mayGoOn = DispatchSemaphore(value: 0)
        let isDone = Mutex(false)
        await withCheckedContinuation { finished in
            Thread.detachNewThread {
                try? permit.use { () throws(OuroAppFailure) in
                    isHalfway.signal()
                    mayGoOn.wait()
                    isDone.withLock { $0 = true }
                }
            }
            Thread.detachNewThread {
                isHalfway.wait()
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { mayGoOn.signal() }
                #expect(!permit.stop(), "it said the change would never happen")
                #expect(isDone.withLock { $0 }, "it returned in the middle of the change")
                finished.resume()
            }
        }
    }

    @Test func aSaveThatFailsLeavesTheRevision() throws {
        let place = try TestPlace()
        let storage = OuroAppStorage(place.store)
        try storage.writeFile("a/b.txt", Data("whole".utf8), OuroAppSavePermit())
        // `a` is a folder now, so nothing can take its place.
        #expect(throws: OuroAppFailure.refused) { try storage.writeFile("a", Data(), OuroAppSavePermit()) }
        #expect(throws: OuroAppFailure.refused) { try storage.deleteFile("a", OuroAppSavePermit()) }
        #expect(throws: OuroAppFailure.missing) { try storage.deleteFile("gone", OuroAppSavePermit()) }
        #expect(try storage.read().revision == 1)
        #expect(try storage.fileData("a/b.txt") == Data("whole".utf8))
    }

    @Test(arguments: ["../out", "a/../../out", "a/./b", "", "/", "a/", "a\0b", "../\u{301}out", "a/\u{301}/../../../out"]) func aPathStaysInside(path: String) throws {
        let storage = OuroAppStorage(try TestPlace().store)
        #expect(throws: OuroAppFailure.refused) { try storage.writeFile(path, Data(), OuroAppSavePermit()) }
        #expect(throws: OuroAppFailure.refused) { try storage.fileData(path) }
    }

    /// What one job answers, asked for right after the ones in `before`.
    private func answer(_ work: OuroAppJob.Work, after before: [OuroAppJob.Work] = [], in store: OuroAppStore) async -> OuroAppAnswer {
        let runner = OuroAppJobRunner(jobs: OuroAppJobs(), storage: OuroAppStorage(store)) { _ in }
        before.forEach { _ = runner.start($0) { _ in } }
        let answer = await withCheckedContinuation { done in _ = runner.start(work) { done.resume(returning: $0) } }
        #expect(work.problem(with: answer) == nil)
        return answer
    }

    private func names(_ answer: OuroAppAnswer) -> [String]? { answer.value?.array?.compactMap(\.string).sorted() }

    @Test func aListHasWhatWasSavedJustBeforeItAndNotWhatWasDeleted() async throws {
        let place = try TestPlace()
        let list = OuroAppJob.Work.fileList(folder: "logs")
        let saves: [OuroAppJob.Work] = ["logs/may.json", "/logs/june.json", "logs/.hidden", "logs/2026/old.json", "top.json"].map { .fileWrite(path: $0, Data([1])) }
        #expect(names(await answer(list, after: saves + [.fileDelete(path: "logs/june.json")], in: place.store)) == [".hidden", "may.json"])
        #expect(names(await answer(.fileList(folder: "/logs/"), in: place.store)) == [".hidden", "may.json"])
        for top in ["", "/"] { #expect(names(await answer(.fileList(folder: top), in: place.store)) == ["top.json"]) }
        #expect(try OuroAppStorage(place.store).read().revision == 6, "listing changed the store")
    }

    @Test func aFolderThatWasNeverThereHasNoFiles() async throws {
        let place = try TestPlace()
        for folder in ["", "logs", "logs/2026"] { #expect(await answer(.fileList(folder: folder), in: place.store) == .ok([])) }
        #expect(await answer(.fileList(folder: "logs"), after: [.fileWrite(path: "logs/2026/a", Data())], in: place.store) == .ok([]))
    }

    @Test func aFolderThatCannotBeReadIsNeverAnEmptyOne() async throws {
        let place = try TestPlace()
        let folder = place.store.files.appending(path: "logs")
        #expect(names(await answer(.fileList(folder: "logs"), after: [.fileWrite(path: "logs/a", Data())], in: place.store)) == ["a"])
        defer { chmod(folder.path, 0o700) }
        // Without the first it can't be listed. Without the second its names can be, but not what each of them is.
        for mode: mode_t in [0o300, 0o400] {
            chmod(folder.path, mode)
            #expect(await answer(.fileList(folder: "logs"), in: place.store) == .failed(.refused))
        }
    }

    @Test(arguments: ["..", "logs/..", "./logs", "a\0b", "../\u{301}out"]) func aListStaysInside(folder: String) async throws {
        #expect(await answer(.fileList(folder: folder), in: try TestPlace().store) == .failed(.refused))
    }

    @Test func aSaveStillBeingWrittenIsNotListed() async throws {
        let place = try TestPlace()
        let files = place.store.folder
        let store = OuroAppStore(folder: files, files: files, keys: TestKeys())
        let half = try OuroAppFiles.prepare(Data([1]), in: store.hostFolder.appending(path: "partial"))
        #expect(names(await answer(.fileList(folder: ""), after: [.fileWrite(path: "a", Data())], in: store)) == ["a"])
        #expect(FileManager.default.fileExists(atPath: half.path))
    }

    @Test func aDeletedSettingOrKeyIsMissingAlsoWhenTheAppOpensAgain() async throws {
        let place = try TestPlace()
        let kinds: [(save: OuroAppJob.Work, read: OuroAppJob.Work, delete: OuroAppJob.Work)] = [
            (.settingWrite(key: "name", "Sam"), .settingRead(key: "name"), .settingDelete(key: "name")),
            (.keyWrite(key: "token", Data([1])), .keyRead(key: "token"), .keyDelete(key: "token")),
        ]
        for (save, read, delete) in kinds {
            #expect(await answer(delete, after: [save], in: place.store) == .ok(.null))
            let revision = try OuroAppStorage(place.store).read().revision
            // Each answer is from a store that was just opened.
            for work in [read, delete, read] { #expect(await answer(work, in: place.store) == .failed(.missing)) }
            #expect(try OuroAppStorage(place.store).read().revision == revision, "deleting nothing changed the store")
        }
        #expect(try OuroAppStorage(place.store).read().revision == 4)
    }

    @Test func settingsAndKeysComeBackAsTheyWere() throws {
        let storage = OuroAppStorage(try TestPlace().store)
        let value: OuroAppValue = ["id": 9_223_372_036_854_775_807, "on": true, "size": 1.5, "none": nil]
        try storage.writeSetting("a/../b: ø", value, OuroAppSavePermit())
        try storage.writeKey("token", Data([0, 255]), OuroAppSavePermit())
        #expect(try storage.setting("a/../b: ø") == value)
        #expect(try storage.key("token") == Data([0, 255]))
        #expect(throws: OuroAppFailure.missing) { try storage.setting("other") }
        #expect(try storage.read().revision == 2)
    }

    @Test func triesAreForgottenAfterAnUpdateOfTheApp() throws {
        let place = try TestPlace()
        let old = OuroAppInbox(place.store, build: "1"), new = OuroAppInbox(place.store, build: "2")
        try old.put(OuroAppErrand(id: "b", value: "second", tries: 2))
        try old.put(OuroAppErrand(id: "a", value: "first"))
        #expect(try old.all() == [OuroAppErrand(id: "a", value: "first"), OuroAppErrand(id: "b", value: "second", tries: 2)])
        #expect(try new.all().map(\.tries) == [0, 0])
    }

    @Test func whatAProcessLeftHalfWrittenLongAgoGoes() throws {
        let place = try TestPlace()
        let folder = place.store.hostFolder.appending(path: "arriving")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in ["old", "new"] { try Data().write(to: folder.appending(path: name)) }
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -7200)], ofItemAtPath: folder.appending(path: "old").path)
        _ = try OuroAppStorage(place.store).read()
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["new"])
    }

    @Test func aRequestSendsWhatItWasGivenAndGivesWhatCame() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [EchoServer.self]
        let place = try TestPlace()
        let runner = OuroAppJobRunner(jobs: OuroAppJobs(session: URLSession(configuration: configuration)), storage: OuroAppStorage(place.store)) { _ in }
        func answer(to request: OuroAppRequest) async -> OuroAppAnswer {
            await withCheckedContinuation { done in _ = runner.start(.request(request)) { done.resume(returning: $0) } }
        }
        let full = await answer(to: OuroAppRequest("PUT", "https://example.com/list", headers: ["X-List": "7"], retryableAs: "once"))
        #expect(full == .ok(["status": 500, "headers": ["x-saw": "PUT /list 7 once"], "body": .bytes(Data([0, 255]))]))
        #expect(await answer(to: OuroAppRequest("GET", "https://example.com/offline")) == .failed(.offline))
        #expect(await answer(to: OuroAppRequest("GET", "file:///etc/hosts")) == .failed(.refused))
    }

    @Test func randomBytesAreNewEachTimeAndNeverTooMany() async throws {
        let place = try TestPlace()
        let runner = OuroAppJobRunner(jobs: OuroAppJobs(), storage: OuroAppStorage(place.store)) { _ in }
        func bytes(_ count: Int) async -> OuroAppAnswer {
            await withCheckedContinuation { done in _ = runner.start(.random(count: count)) { done.resume(returning: $0) } }
        }
        let first = await bytes(32), second = await bytes(32)
        #expect(first.value?.bytes?.count == 32)
        #expect(first != second)
        #expect(await bytes(OuroAppJobRunner.maxRandom + 1) == .failed(.refused))
    }

    #if os(iOS)
    /// It needs an app's own Keychain, which a test run by `swift test` hasn't got.
    @Test func theKeychainKeepsASecret() throws {
        let keys = OuroAppKeychain(service: "OuroAppTests-\(UUID().uuidString)", group: nil)
        #expect(throws: OuroAppFailure.missing) { try keys.read("token") }
        try keys.write("token", Data([1]))
        try keys.write("token", Data([2, 0, 255]))
        #expect(try keys.read("token") == Data([2, 0, 255]))
        try keys.delete("token")
        #expect(throws: OuroAppFailure.missing) { try keys.read("token") }
        #expect(throws: OuroAppFailure.missing) { try keys.delete("token") }
    }
    #endif

    @Test func aRequestFailsAsCoreSays() {
        #expect(OuroAppJobRunner.failure(URLError(.notConnectedToInternet)) == .offline)
        #expect(OuroAppJobRunner.failure(URLError(.timedOut)) == .timedOut)
        #expect(OuroAppJobRunner.failure(URLError(.cancelled)) == .cancelled)
        #expect(OuroAppJobRunner.failure(URLError(.badServerResponse)) == .damaged)
        #expect(OuroAppJobRunner.failure(URLError(.serverCertificateUntrusted)) == .refused)
    }
}

/// Answers a request with what it saw, without a network.
private final class EchoServer: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url, url.path != "/offline" else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let saw: [String?] = [request.httpMethod, url.path, request.value(forHTTPHeaderField: "X-List"), request.value(forHTTPHeaderField: "Idempotency-Key")]
        let headers = ["X-Saw": saw.compactMap { $0 }.joined(separator: " ")]
        guard let response = HTTPURLResponse(url: url, statusCode: 500, httpVersion: nil, headerFields: headers) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data([0, 255]))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

#if os(macOS)
/// Other processes, which the system ends for real. Each finds its store by this process's id.
@Suite(.serialized) struct ProcessTests {
    private static let size = 4 << 20

    private static func store(_ name: String, of process: Int32) -> OuroAppStore {
        OuroAppStore(folder: FileManager.default.temporaryDirectory.appending(path: "OuroAppTests-\(name)-\(process)"), keys: TestKeys())
    }

    @Test func aProcessEndedInTheMiddleOfASaveLeavesAWholeFile() async throws {
        let store = Self.store("ended", of: getpid())
        defer { try? FileManager.default.removeItem(at: store.folder) }
        var revision = 0
        for _ in 0..<10 {
            await #expect(processExitsWith: .signal(SIGKILL)) {
                let store = ProcessTests.store("ended", of: getppid())
                let storage = OuroAppStorage(store)
                let lock = OuroAppLock(store)
                guard case .got = lock.take() else { exit(1) }
                _ = try storage.read()
                try storage.writeFile("list", Data(repeating: 0, count: ProcessTests.size), OuroAppSavePermit())
                Thread.detachNewThread {
                    usleep(.random(in: 1_000...60_000))
                    kill(getpid(), SIGKILL)
                }
                for turn in 1... {
                    try storage.writeFile("list", Data(repeating: UInt8(turn % 251), count: ProcessTests.size), OuroAppSavePermit())
                }
            }
            let lock = OuroAppLock(store)
            guard case .got = lock.take() else { return #expect(Bool(false), "the ended process still has the lock") }
            let storage = OuroAppStorage(store)
            let file = try storage.fileData("list")
            #expect(file.count == Self.size)
            #expect(file.allSatisfy { $0 == file.first }, "the file is part old and part new")
            let now = try storage.read().revision
            #expect(now > revision)
            revision = now
        }
    }

    /// `kill` can return before the signal has landed, and a process that carried on would end in good order.
    private static func end() async throws {
        kill(getpid(), SIGKILL)
        try await Task.sleep(for: .seconds(60))
    }

    @Test(arguments: [false, true]) func aCrashLosesNeitherAPushNorTheLinkThatOpenedTheApp(link: Bool) async throws {
        let store = Self.store("crash", of: getpid())
        defer { try? FileManager.default.removeItem(at: store.folder) }
        if link {
            await #expect(processExitsWith: .signal(SIGKILL)) {
                let host = TestHost(TestPlace(ProcessTests.store("crash", of: getppid())), hang: DispatchSemaphore(value: 0))
                host.open(link: "app://note")
                try await until("the start") { !host.messages.isEmpty }
                try await ProcessTests.end()
            }
        } else {
            await #expect(processExitsWith: .signal(SIGKILL)) {
                // A push that was answered before the crash is done, so this brain never answers it.
                let host = TestHost(TestPlace(ProcessTests.store("crash", of: getppid())), hangAtPush: DispatchSemaphore(value: 0))
                host.open()
                host.engine.push(["from": "Sam"])
                try await ProcessTests.end()
            }
        }
        let host = TestHost(TestPlace(store))
        host.open()
        try await until("the first screen") { host.words != nil }
        host.engine.goToBack()
        try await until("what the ended process had") { host.errands == [link ? ["link": "app://note"] : ["push": ["from": "Sam"]]] }
        try await until("an empty inbox") { try OuroAppInbox(store).all().isEmpty }
        await host.close()
    }

    @Test func onlyOneProcessWritesAndTheOthersLinkArrives() async throws {
        let store = Self.store("two", of: getpid())
        defer { try? FileManager.default.removeItem(at: store.folder) }
        let host = TestHost(TestPlace(store))
        host.open()
        try await until("the first screen") { host.words == "none" }
        await #expect(processExitsWith: .success) {
            let other = TestHost(TestPlace(ProcessTests.store("two", of: getppid())))
            other.open(link: "app://from-the-other-process")
            try await until("the page for a store in use") { other.fallbacks == [.storeInUse] }
            other.press("written by the other process")
            try await Task.sleep(for: .seconds(1))
            guard other.messages.isEmpty else { exit(1) }
        }
        try await until("the link") { host.words == "app://from-the-other-process" }
        try await until("the save") { (try? OuroAppStorage(store).fileData("words.txt")) == Data("app://from-the-other-process".utf8) }
        #expect(host.errands == [["link": "app://from-the-other-process"]])
        await host.close()
    }
}
#endif
