import Foundation
import Synchronization
import Testing
import OuroIdeas
@testable import OuroIdeasService

/// What the store over Ouro's service sends, and what it makes of each answer.
@Suite struct IdeasServiceTests {
    private static let mine = #"{"id": "A", "words": "a timer", "state": "sent", "canChange": true}"#
    private static let other = #"{"id": "B", "words": "a list", "place": "idea", "wanted": true, "count": 2}"#

    /// A phone and a service that answers everything with one reply.
    private final class Line: Sendable {
        let sent = Mutex<[URLRequest]>([])
        let id = Mutex<String?>(nil)
        /// What the phone remembers of the address it gave.
        let given = Mutex<String?>(nil)
        let made = Mutex(0)
        let status: Int
        let reply: String

        init(_ reply: String, status: Int = 200) {
            self.reply = reply
            self.status = status
        }

        var store: IdeasStore {
            let phone = IdeasPhoneID(read: { self.id.withLock { $0 } }, keep: { id in
                self.made.withLock { $0 += 1 }
                self.id.withLock { $0 = id }
            })
            let given = IdeasPhoneID(read: { self.given.withLock { $0 } }, keep: { hash in self.given.withLock { $0 = hash } })
            return .service(IdeasService(board: "poopalz", version: "2.1", phoneID: phone, given: given, address: URL(string: "https://ideas.ouro.bot")!) { request in
                self.sent.withLock { $0.append(request) }
                return (Data(self.reply.utf8), HTTPURLResponse(url: request.url!, statusCode: self.status, httpVersion: nil, headerFields: nil)!)
            })
        }

        var last: URLRequest? { sent.withLock { $0.last } }
        var body: [String: Any]? { (last?.httpBody).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } }
        /// "PUT /v1/boards/poopalz/ideas/A/words?version=2.1"
        var call: String? { last.map { "\($0.httpMethod!) \($0.url!.absoluteString.dropFirst("https://ideas.ouro.bot".count))" } }
    }

    @Test func lookingMakesNoIDAndTheFirstIdeaDoes() async throws {
        let page = Line(#"{"open": true, "yours": [], "others": []}"#)
        _ = try await page.store.load()
        #expect(page.call == "GET /v1/boards/poopalz?version=2.1")
        _ = try await page.store.find?("timer")
        #expect(page.call == "POST /v1/boards/poopalz/find?version=2.1")
        #expect(page.body as? [String: String] == ["find": "timer"])
        #expect(page.id.withLock { $0 } == nil)
        #expect(page.last?.value(forHTTPHeaderField: "Authorization") == nil)

        let line = Line(Self.mine)
        _ = try await line.store.send(IdeasDraft(id: "A", words: "a timer"))
        let id = try #require(line.id.withLock { $0 })
        #expect(id.wholeMatch(of: /[0-9a-f]{64}/) != nil)
        #expect(line.last?.value(forHTTPHeaderField: "Authorization") == "Bearer \(id)")
        _ = try await line.store.changeWords("A", "a bigger timer")
        #expect(line.last?.value(forHTTPHeaderField: "Authorization") == "Bearer \(id)")
    }

    @Test func callsAtOnceShareOneNewID() async throws {
        let line = Line(Self.other)
        let store = line.store
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<20 { group.addTask { _ = try await store.want("B", true) } }
            try await group.waitForAll()
        }
        #expect(line.made.withLock { $0 } == 1)
        #expect(Set(line.sent.withLock { $0.map { $0.value(forHTTPHeaderField: "Authorization") } }).count == 1)
    }

    /// An id that can't be read just now, such as before the phone is first unlocked, is still somebody's.
    @Test func anIDThatCannotBeReadIsNeverReplaced() async {
        let kept = Mutex(false)
        let phone = IdeasPhoneID(read: { throw CocoaError(.fileReadNoPermission) }, keep: { _ in kept.withLock { $0 = true } })
        let store = IdeasStore.service(IdeasService(board: "a", version: nil, phoneID: phone, given: phone, address: URL(string: "https://ideas.ouro.bot")!) { _ in
            Issue.record("sent without the phone's id")
            throw URLError(.unknown)
        })
        await #expect(throws: CocoaError.self) { try await store.send(IdeasDraft(id: "A", words: "a timer")) }
        #expect(kept.withLock { !$0 })
    }

    @Test func eachCallIsTheServicesOwn() async throws {
        let mine = Line(Self.mine)
        _ = try await mine.store.send(IdeasDraft(id: "A", words: "a timer", photo: Data([1, 2, 3])))
        #expect(mine.call == "POST /v1/boards/poopalz/ideas?version=2.1")
        #expect(mine.body?["photo"] as? String == "AQID")
        _ = try await mine.store.send(IdeasDraft(id: "A", words: "a timer"))
        #expect(mine.body?.keys.sorted() == ["id", "words"])
        _ = try await mine.store.yes("A")
        #expect(mine.call == "POST /v1/boards/poopalz/ideas/A/yes?version=2.1")
        _ = try await mine.store.changeWords("A", "a bigger timer")
        #expect(mine.call == "PUT /v1/boards/poopalz/ideas/A/words?version=2.1")
        #expect(mine.body?["words"] as? String == "a bigger timer")

        let other = Line(Self.other)
        #expect(try await other.store.want("B", true).count == 2)
        #expect(other.call == "PUT /v1/boards/poopalz/ideas/B/want?version=2.1")
        #expect(other.body?["wanted"] as? Bool == true)

        let done = Line(#"{"ok": true}"#)
        try await done.store.report("B")
        #expect(done.call == "POST /v1/boards/poopalz/ideas/B/report?version=2.1")
        try await done.store.saw([IdeasSeen(id: "B", state: "in")])
        #expect(done.call == "POST /v1/boards/poopalz/seen?version=2.1")
        #expect(done.body?["ideas"] as? [[String: String]] == [["id": "B", "state": "in"]])
        try await done.store.takeDown("A")
        #expect(done.call == "DELETE /v1/boards/poopalz/ideas/A?version=2.1")
        try await done.store.takeAllBack()
        #expect(done.call == "DELETE /v1/boards/poopalz/ideas?version=2.1")
    }

    @Test func aPhoneThatNeverSentHasNothingToDelete() async throws {
        let line = Line(#"{"ok": true}"#)
        try await line.store.takeAllBack()
        #expect(line.last == nil)
    }

    /// Nowhere is a null the service can see. Left out, it would be refused.
    @Test func whereNotificationsGoIsSaidOnlyOnceThereIsAnID() async throws {
        let line = Line(#"{"ok": true}"#)
        let news = try #require(line.store.news)
        let address = String(repeating: "a", count: 32)
        try await news(address)
        #expect(line.last == nil)
        #expect(line.made.withLock { $0 } == 0)
        line.id.withLock { $0 = "secret" }
        try await news(address)
        #expect(line.call == "PUT /v1/boards/poopalz/news?version=2.1")
        #expect(line.last?.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
        #expect(line.body as? [String: String] == ["to": address])
        try await news(nil)
        #expect(line.body?["to"] is NSNull)
    }

    /// It's still known after the app is closed, and only for the id it was given for. What's kept isn't the id.
    @Test func thePhoneRemembersThatItGaveAnAddress() async throws {
        let line = Line(#"{"ok": true}"#)
        let address = String(repeating: "a", count: 32)
        let gave = try #require(line.store.gaveAddress)
        line.id.withLock { $0 = "secret" }
        #expect(!gave())
        try await line.store.news?(address)
        #expect(gave())
        #expect(line.given.withLock { $0 }?.contains("secret") == false)
        line.id.withLock { $0 = "another account" }
        #expect(!gave())
        // Each account is remembered by itself.
        try await line.store.news?(address)
        try await line.store.takeAllBack()
        #expect(!gave())
        line.id.withLock { $0 = "secret" }
        try await line.store.takeDown("A")
        #expect(gave())
        try await line.store.news?(nil)
        #expect(!gave())
        try await line.store.news?(address)
        try await line.store.takeAllBack()
        #expect(!gave())
    }

    /// Lost on the way back, it may have arrived. Turned down, it didn't.
    @Test(arguments: [(500, "<html>"), (409, #"{"ok": false, "code": "no_news"}"#)])
    func anAddressThatMayHaveArrivedIsRemembered(status: Int, reply: String) async throws {
        let line = Line(reply, status: status)
        line.id.withLock { $0 = "secret" }
        await #expect(throws: (any Error).self) { try await line.store.news?(String(repeating: "a", count: 32)) }
        let gave = try #require(line.store.gaveAddress)
        #expect(gave() == (status == 500))
    }

    /// A new phone set up from this one's backup didn't give the address, so it can't take it away.
    @Test func aCopyOnAnotherPhoneRemembersNothing() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "poopalz.news")
        let given = IdeasPhoneID.file(at: file, isBackedUp: false)
        func store(on disk: String) -> IdeasStore {
            .service(IdeasService(board: "poopalz", version: nil, phoneID: IdeasPhoneID(read: { "secret" }, keep: { _ in }), given: given, disk: disk,
                                  address: URL(string: "https://ideas.ouro.bot")!) { request in
                (Data(#"{"ok": true}"#.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            })
        }
        try await store(on: "old").news?(String(repeating: "a", count: 32))
        #expect(store(on: "old").gaveAddress?() == true)
        #expect(store(on: "new").gaveAddress?() == false)
        #expect(try URL(filePath: file.path()).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func aNoFromTheServiceSaysWhy() async {
        let line = Line(#"{"ok": false, "code": "stopped", "error": "you can't send ideas here any more"}"#, status: 403)
        await #expect(throws: IdeasRefusal("You can't send ideas any more, because of something you sent.")) {
            try await line.store.send(IdeasDraft(id: "A", words: "a timer"))
        }
    }

    /// The person is told to check their connection, and their words stay on the paper.
    @Test(arguments: [(200, "<html>Welcome to the hotel</html>"), (403, "<html>Sign in</html>"), (500, #"{"ok": false, "code": "broken"}"#)])
    func anythingElseIsNoAnswer(status: Int, reply: String) async {
        let line = Line(reply, status: status)
        await #expect { try await line.store.send(IdeasDraft(id: "A", words: "a timer")) } throws: { !($0 is IdeasRefusal) }
    }

    @Test func aPictureIsFetchedOnlyFromTheServiceAndWithoutTheID() async throws {
        let line = Line("png")
        line.id.withLock { $0 = "secret" }
        #expect(try await line.store.picture("https://ideas.ouro.bot/v1/boards/poopalz/pictures/x/screen.png") == Data("png".utf8))
        #expect(line.last?.value(forHTTPHeaderField: "Authorization") == nil)
        for name in ["https://example.com/x.png", "http://ideas.ouro.bot/x.png", "file:///etc/hosts"] {
            await #expect(throws: URLError.self) { try await line.store.picture(name) }
        }
        #expect(line.sent.withLock { $0.count } == 1)
    }

    @Test func theFileKeepsTheIDAndSaysWhenThereIsNone() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let phone = IdeasPhoneID.file(at: folder.appending(path: "ideas/poopalz.id"))
        #expect(try phone.read() == nil)
        try phone.keep("abc")
        #expect(try phone.read() == "abc")
        // Something's there that can't be read as an id, so it isn't "none yet".
        #expect(throws: (any Error).self) { try IdeasPhoneID.file(at: folder).read() }
    }
}
