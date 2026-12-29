import Foundation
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
        #expect(try storage.fileData("/a/list.json") == Data("old".utf8))
        #expect(throws: OuroAppFailure.missing) { try storage.key("token") }
        #expect(try storage.read().revision == 1)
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

    @Test(arguments: ["../out", "a/../../out", "a/./b", "", "/", "a/", "a\0b"]) func aPathStaysInside(path: String) throws {
        let storage = OuroAppStorage(try TestPlace().store)
        #expect(throws: OuroAppFailure.refused) { try storage.writeFile(path, Data(), OuroAppSavePermit()) }
        #expect(throws: OuroAppFailure.refused) { try storage.fileData(path) }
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

    @Test func aRequestFailsAsCoreSays() {
        #expect(OuroAppJobRunner.failure(URLError(.notConnectedToInternet)) == .offline)
        #expect(OuroAppJobRunner.failure(URLError(.timedOut)) == .timedOut)
        #expect(OuroAppJobRunner.failure(URLError(.cancelled)) == .cancelled)
        #expect(OuroAppJobRunner.failure(URLError(.badServerResponse)) == .damaged)
        #expect(OuroAppJobRunner.failure(URLError(.serverCertificateUntrusted)) == .refused)
    }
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
        try await until("the save") { try OuroAppStorage(store).fileData("words.txt") == Data("app://from-the-other-process".utf8) }
        #expect(host.errands == [["link": "app://from-the-other-process"]])
        await host.close()
    }
}
#endif
