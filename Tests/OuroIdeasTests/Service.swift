import Foundation
@testable import OuroIdeas

/// A board's service, in memory.
actor Service {
    struct Down: Error {}
    var page: IdeasPage
    var isDown = false
    private(set) var sent: [IdeasDraft] = []
    private(set) var seen: [String] = []
    private(set) var calls = 0

    init(_ page: IdeasPage) { self.page = page }

    func set(down: Bool) { isDown = down }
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

    func load() throws -> IdeasPage { try answer { page } }
    func send(_ draft: IdeasDraft) throws -> IdeasMine {
        sent.append(draft)
        return try answer {
            let mine = IdeasMine(id: draft.id, words: draft.words)
            page.yours.insert(mine, at: 0)
            return mine
        }
    }
    func yes(_ id: String) throws -> IdeasMine { try mine(id) { $0.state = .yes } }
    func change(_ id: String, _ words: String) throws -> IdeasMine { try mine(id) { $0.words = words; $0.state = .sent } }
    func takeDown(_ id: String) throws { try answer { page.yours.removeAll { $0.id == id } } }
    func takeAllBack() throws { try answer { page.yours = [] } }
    func want(_ id: String, _ wanted: Bool) throws -> IdeasOther {
        guard let index = page.others.firstIndex(where: { $0.id == id }) else { throw Down() }
        return try answer {
            let old = page.others[index]
            page.others[index] = IdeasOther(id: id, words: old.words, place: old.place, wanted: wanted, count: 2, canReport: old.canReport)
            return page.others[index]
        }
    }
    func report(_ id: String) throws { try answer { page.others.removeAll { $0.id == id } } }
    func see(_ ids: [String]) throws { try answer { seen += ids } }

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
    let ideas = Ideas(words: IdeasWords(app: "Poopalz", questions: ["is there a poo missing from the wheel?"], readBy: "Anthropic"),
                      store: service.store, parts: parts, show: show)
    await ideas.refresh()
    return ideas
}
