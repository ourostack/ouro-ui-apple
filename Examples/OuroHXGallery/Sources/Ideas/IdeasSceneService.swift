import Foundation
import OuroIdeas

/// A board's service for one scene, kept in memory.
actor IdeasSceneService {
    struct NoSignal: Error {}
    private let scene: IdeasScene
    private var page: IdeasPage
    private var hasLoaded = false

    init(_ scene: IdeasScene) {
        self.scene = scene
        page = scene.page
    }

    private func reach() throws {
        if scene.signal == .none || (scene.signal == .lost && hasLoaded) { throw NoSignal() }
    }

    private func mine(_ id: String, _ change: (inout IdeasMine) -> Void) throws -> IdeasMine {
        try reach()
        guard let index = page.yours.firstIndex(where: { $0.id == id }) else { throw IdeasRefusal("That one's gone.") }
        change(&page.yours[index])
        return page.yours[index]
    }

    private func load() async throws -> IdeasPage {
        if !hasLoaded { try await Task.sleep(for: scene.wait) }
        // The board can always be read again once it has loaded, so a lost signal shows on what the person does next.
        guard hasLoaded else {
            try reach()
            hasLoaded = true
            return scene.firstPage
        }
        return page
    }

    private func send(_ draft: IdeasDraft) throws -> IdeasMine {
        try reach()
        let mine = IdeasMine(id: draft.id, words: draft.words)
        page.yours.insert(mine, at: 0)
        return mine
    }

    private func want(_ id: String, _ wanted: Bool) throws -> IdeasOther {
        try reach()
        guard let index = page.others.firstIndex(where: { $0.id == id }) else { throw IdeasRefusal("That one's gone.") }
        page.others[index] = page.others[index].wanting(wanted, count: scene.count(of: id))
        return page.others[index]
    }

    private func remove(_ id: String) throws {
        try reach()
        page.yours.removeAll { $0.id == id }
        page.others.removeAll { $0.id == id }
    }

    private func takeAllBack() throws {
        try reach()
        page.yours = []
        page.others = page.others.map { $0.wanting(false, count: 0) }
    }

    private func see(_ seen: [IdeasSeen]) async throws {
        // As slow as a real one, so a save that's stopped halfway shows: the row has news again.
        try await Task.sleep(for: .milliseconds(300))
        let ids = Set(seen.map(\.id))
        for index in page.yours.indices where ids.contains(page.yours[index].id) { page.yours[index].unseen = false }
        for index in page.others.indices where ids.contains(page.others[index].id) { page.others[index].unseen = false }
    }

    nonisolated var store: IdeasStore {
        IdeasStore(
            load: { try await self.load() },
            send: { try await self.send($0) },
            yes: { try await self.mine($0) { $0.state = .yes } },
            changeWords: { id, words in try await self.mine(id) { $0 = IdeasMine(id: id, words: words) } },
            takeDown: { try await self.remove($0) },
            takeAllBack: { try await self.takeAllBack() },
            want: { try await self.want($0, $1) },
            report: { try await self.remove($0) },
            saw: { try await self.see($0) },
            picture: { [slow = scene.side == .underDrawings] in
                // Long after the board has opened.
                if slow { try await Task.sleep(for: .seconds(6)) }
                return try await IdeasSceneDrawing.png($0)
            }
        )
    }
}
