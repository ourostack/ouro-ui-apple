import Foundation
@testable import OuroIdeas

/// A board's service, in memory.
actor Service {
    struct Down: Error {}
    var page: IdeasPage
    var isDown = false
    var refusal: IdeasRefusal?
    /// Runs once the next load has read the page and before its reply is back.
    var duringLoad: (@Sendable () async -> Void)?
    /// The next idea arrives, and the phone never hears so.
    var losesReply = false
    private(set) var sent: [IdeasDraft] = []
    private(set) var seen: [IdeasSeen] = []
    private(set) var calls = 0

    init(_ page: IdeasPage) { self.page = page }

    func onLoad(_ work: @escaping @Sendable () async -> Void) { duringLoad = work }
    func loseReply() { losesReply = true }
    func set(down: Bool) { isDown = down }
    func refuse(_ says: String?) { refusal = says.map(IdeasRefusal.init) }
    func set(_ page: IdeasPage) { self.page = page }

    private func answer<Value>(_ work: () -> Value) throws -> Value {
        calls += 1
        if isDown { throw Down() }
        return work()
    }

    private func mine(_ id: String, _ change: (inout IdeasMine) -> Void) throws -> IdeasMine {
        guard let index = page.yours.firstIndex(where: { $0.id == id }) else { throw Down() }
        return try answer { change(&page.yours[index]); return page.yours[index] }
    }

    func load() async throws -> IdeasPage {
        let page = try answer { self.page }
        if let during = duringLoad {
            duringLoad = nil
            await during()
        }
        return page
    }
    func send(_ draft: IdeasDraft) throws -> IdeasMine {
        sent.append(draft)
        if losesReply {
            losesReply = false
            page.yours.insert(IdeasMine(id: draft.id, words: draft.words), at: 0)
            throw Down()
        }
        return try answer {
            let mine = IdeasMine(id: draft.id, words: draft.words)
            page.yours.insert(mine, at: 0)
            return mine
        }
    }
    func yes(_ id: String) throws -> IdeasMine { try mine(id) { $0.state = .yes } }
    func change(_ id: String, _ words: String) throws -> IdeasMine {
        if let refusal { throw refusal }
        return try mine(id) { $0.words = words; $0.state = .sent }
    }
    func takeDown(_ id: String) throws { try answer { page.yours.removeAll { $0.id == id } } }
    func takeAllBack() throws {
        try answer {
            page.yours = []
            page.others = page.others.map { $0.wanting(false) }
        }
    }
    func want(_ id: String, _ wanted: Bool) throws -> IdeasOther {
        guard let index = page.others.firstIndex(where: { $0.id == id }) else { throw Down() }
        return try answer {
            let old = page.others[index]
            page.others[index] = IdeasOther(id: id, words: old.words, place: old.place, wanted: wanted, count: 2, canReport: old.canReport)
            return page.others[index]
        }
    }
    func report(_ id: String) throws { try answer { page.others.removeAll { $0.id == id } } }
    func see(_ ideas: [IdeasSeen]) throws { try answer { seen += ideas } }

    nonisolated var store: IdeasStore {
        IdeasStore(
            load: { try await self.load() }, send: { try await self.send($0) }, yes: { try await self.yes($0) },
            changeWords: { try await self.change($0, $1) }, takeDown: { try await self.takeDown($0) },
            takeAllBack: { try await self.takeAllBack() }, want: { try await self.want($0, $1) },
            report: { try await self.report($0) }, seen: { try await self.see($0) }, picture: { _ in throw Down() }
        )
    }
}

@MainActor
func board(_ service: Service, parts: IdeasParts = .all, show: (@MainActor (String) -> Void)? = nil) async -> Ideas {
    let ideas = Ideas(words: IdeasWords(app: "Poopalz", questions: ["is there a poo missing from the wheel?"], readBy: ["Anthropic"]),
                      store: service.store, parts: parts, show: show)
    await ideas.refresh()
    return ideas
}
