import Foundation
@testable import OuroIdeas

/// Holds a call until the test lets it through.
actor Gate {
    private var isOpen = false
    private var isReached = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        isReached = true
        if !isOpen { await withCheckedContinuation { waiting.append($0) } }
    }

    func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }

    /// Returns once something waits here, or after half a minute, when the test's own checks fail.
    func reached() async {
        for _ in 0..<600 where !isReached { try? await Task.sleep(for: .milliseconds(50)) }
    }
}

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
    /// The next idea never arrives. It's kept here, for a test to send late.
    private var dropsNext = false
    private(set) var dropped: IdeasDraft?
    /// The parts it makes of the newest idea, once it's asked for the page again.
    private var readsInto: [String]?
    private var gone: Set<String> = []
    private var losesSignal = false
    private var searchFails = false
    private var holdsReport = false
    /// Others the page leaves out, which only a search finds.
    private var rest: [IdeasOther] = []
    private(set) var searches: [String] = []
    /// Runs while a search is on its way back.
    private var duringFind: (@Sendable () async -> Void)?
    private(set) var sent: [IdeasDraft] = []
    private(set) var seen: [IdeasSeen] = []
    private(set) var calls = 0
    /// What comes back with the next yes or want, which the person hasn't read.
    private var reply: String?
    /// How long a "seen" takes to arrive. One that's stopped on its way never does.
    private var seesAfter: Duration = .zero
    /// How long a drawing takes not to come.
    private var picturesAfter: Duration = .zero

    init(_ page: IdeasPage) { self.page = page }

    func onLoad(_ work: @escaping @Sendable () async -> Void) { duringLoad = work }
    func readNext(into parts: [String]) { readsInto = parts }
    /// The next report gets through only once a search has read the ideas, or after a second without one.
    func holdReport() { holdsReport = true }
    func failSearches() { searchFails = true }
    func loseReply() { losesReply = true }
    func dropNext() { dropsNext = true }
    func leaveOut(_ others: [IdeasOther]) { rest = others; page.more = true }
    func onFind(_ work: @escaping @Sendable () async -> Void) { duringFind = work }
    /// Makes one idea two, each with an id of its own, as the service does once it has read a Send.
    func split(_ id: String, into parts: [String]) {
        page.yours.removeAll { $0.id == id }
        page.yours += parts.enumerated().map { IdeasMine(id: "\(id)-\($0)", words: $1) }
    }
    func find(_ words: String) async throws -> IdeasPage {
        searches.append(words)
        if searchFails { throw Down() }
        let others = (page.others + rest).filter { $0.words?.contains("hat") == true || $0.line?.contains("hat") == true }
        if let during = duringFind {
            duringFind = nil
            await during()
        }
        return try answer { IdeasPage(others: others, more: true) }
    }
    func set(down: Bool) { isDown = down }
    func goDownAfterTakingBack() { losesSignal = true }
    func replyNext(_ says: String) { reply = says }
    func see(after: Duration) { seesAfter = after }
    func losePictures(after: Duration) { picturesAfter = after }
    private func picture() async throws -> Data {
        try await Task.sleep(for: picturesAfter)
        throw Down()
    }
    func refuse(_ says: String?) { refusal = says.map(IdeasRefusal.init) }
    func set(_ page: IdeasPage) { self.page = page }

    private func answer<Value>(_ work: () -> Value) throws -> Value {
        calls += 1
        if isDown { throw Down() }
        return work()
    }

    private func mine(_ id: String, _ change: (inout IdeasMine) -> Void) throws -> IdeasMine {
        guard let index = page.yours.firstIndex(where: { $0.id == id || $0.id.hasPrefix(id + "-") }) else { throw IdeasRefusal("That one's gone.") }
        return try answer { change(&page.yours[index]); return page.yours[index] }
    }

    func load() async throws -> IdeasPage {
        if let parts = readsInto, let newest = page.yours.first {
            readsInto = nil
            split(newest.id, into: parts)
        }
        let page = try answer { self.page }
        if let during = duringLoad {
            duringLoad = nil
            await during()
        }
        return page
    }
    func send(_ draft: IdeasDraft) throws -> IdeasMine {
        if dropsNext {
            dropsNext = false
            dropped = draft
            throw Down()
        }
        if gone.contains(draft.id) { throw IdeasRefusal("You took that one back.") }
        if draft.words.count > 2000 { throw IdeasRefusal("That's too long.") }
        if let already = page.yours.first(where: { $0.id == draft.id || $0.id.hasPrefix(draft.id + "-") }) { return try answer { already } }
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
    func yes(_ id: String) throws -> IdeasMine {
        defer { reply = nil }
        return try mine(id) { [reply] in
            $0.state = .yes
            if let reply { $0.answer = reply; $0.unseen = true }
        }
    }
    func change(_ id: String, _ words: String) throws -> IdeasMine {
        if let refusal { throw refusal }
        if words.count > 2000 { throw IdeasRefusal("That's too long.") }
        // New words for one it never got are refused, and so is that one if it comes later.
        if !isDown, !page.yours.contains(where: { $0.id == id || $0.id.hasPrefix(id + "-") }) { gone.insert(id) }
        let mine = try mine(id) { $0.words = words; $0.state = .sent }
        page.yours.removeAll { $0.id.hasPrefix(id + "-") && $0.id != mine.id }
        if losesReply {
            losesReply = false
            throw Down()
        }
        return mine
    }
    func takeDown(_ id: String) throws { try answer { gone.insert(id); page.yours.removeAll { $0.id == id || $0.id.hasPrefix(id + "-") } } }
    func takeAllBack() throws {
        try answer {
            gone.formUnion(page.yours.map(\.id))
            page.yours = []
            page.others = page.others.map { $0.wanting(false) }
        }
        if losesSignal { isDown = true }
    }
    func want(_ id: String, _ wanted: Bool) throws -> IdeasOther {
        if let left = rest.firstIndex(where: { $0.id == id }) { page.others.append(rest.remove(at: left)) }
        guard let index = page.others.firstIndex(where: { $0.id == id }) else { throw Down() }
        return try answer {
            let old = page.others[index]
            page.others[index] = IdeasOther(id: id, words: old.words, place: old.place, answer: reply ?? old.answer, wanted: wanted, count: 2,
                                            canReport: old.canReport, unseen: old.unseen || reply != nil)
            reply = nil
            return page.others[index]
        }
    }
    func report(_ id: String) async throws {
        let before = searches.count
        for _ in 0..<50 where holdsReport && searches.count == before { try? await Task.sleep(for: .milliseconds(20)) }
        try answer { rest.removeAll { $0.id == id }; page.others.removeAll { $0.id == id } }
    }
    func see(_ ideas: [IdeasSeen]) async throws {
        if seesAfter > .zero { try await Task.sleep(for: seesAfter) }
        try answer { seen += ideas }
        for idea in ideas {
            if let index = page.yours.firstIndex(where: { $0.id == idea.id && $0.stateAsSent == idea.state }) { page.yours[index].unseen = false }
            if let index = page.others.firstIndex(where: { $0.id == idea.id && $0.place.rawValue == idea.state }) { page.others[index].unseen = false }
        }
    }

    nonisolated var store: IdeasStore {
        IdeasStore(
            load: { try await self.load() }, send: { try await self.send($0) }, yes: { try await self.yes($0) },
            changeWords: { try await self.change($0, $1) }, takeDown: { try await self.takeDown($0) },
            takeAllBack: { try await self.takeAllBack() }, want: { try await self.want($0, $1) },
            report: { try await self.report($0) }, saw: { try await self.see($0) }, picture: { _ in try await self.picture() },
            find: { try await self.find($0) }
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
