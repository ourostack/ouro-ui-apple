public import Foundation
public import Observation
import OuroHX
#if os(iOS)
import UIKit
#endif

/// An app's idea board: what's on it, what the person is writing, and everything they can do. ``IdeasRow``,
/// ``IdeasBoard`` and ``IdeasSpot`` draw it, and an agent drives it through ``reinsNode``.
///
/// Nothing opens by itself: ``screen`` and ``landing`` change only when a person, or an agent they asked, presses
/// something.
@MainActor @Observable
public final class Ideas {
    /// What ``IdeasBoard`` shows.
    public enum Screen: Sendable, Equatable {
        case board
        /// "Is this what you meant?", for one of the person's ideas.
        case question(String)
        /// The person's paper, handed back to change its words.
        case rewording(String)
    }

    /// What didn't go through, shown where it happened until the next try.
    public enum Failure: Sendable, Equatable {
        case send
        case idea(String)
        case takeAllBack
    }

    /// A finished thing the person was taken to.
    public struct Landing: Sendable, Equatable {
        public var id: String
        public var spot: String
        /// Their own words, or somebody else's idea they wanted. Nil when its writer took them back.
        public var words: String?
        public var isYours: Bool
        public var drawing: IdeasDrawing?
    }

    public let words: IdeasWords
    public let parts: IdeasParts
    /// The page as last loaded. Nil until then.
    public private(set) var page: IdeasPage? { didSet { revision += 1 } }
    /// Goes up whenever the page changes, so a board can say which one it has drawn.
    private(set) var revision = 0
    public private(set) var screen: Screen = .board
    public private(set) var landing: Landing?
    /// The idea with the news that opened the board, so the board starts where it's on screen.
    private(set) var opensAt: String?
    /// How often the board was opened, so opening it again at the same news goes back there.
    private var openings = 0
    struct Start: Equatable {
        var id: String?
        var opening: Int
    }
    var start: Start { Start(id: opensAt, opening: openings) }
    /// The ideas whose news was read on this visit, so none leaves the board while somebody looks at it.
    private var read: Set<String> = []
    private var pressed: Set<String> = []
    /// Goes up each time the person is taken somewhere, so leaving one frame never takes down the next.
    private(set) var visit = 0
    /// The visit whose drawing has coloured in. Folding puts up a new copy of the thing, which must not start again.
    @ObservationIgnored private var colouredVisit: Int?
    var hasColouredIn: Bool { colouredVisit == visit }
    func colouredIn(on visit: Int) { colouredVisit = visit }
    public var failure: Failure? { missed ?? (paper.problem == nil ? nil : .send) }
    /// What didn't go through for an idea or for "Take them back". What didn't send belongs to its paper.
    private var missed: Failure? { didSet { if missed == nil { refusal = nil } } }
    /// Why the service said no to that, when it did.
    private var refusal: String?
    public private(set) var isLoading = false
    /// Whether the last load didn't come back.
    public private(set) var didNotLoad = false
    /// The ideas with something on its way to the service. A second press on one does nothing.
    public private(set) var busy: Set<String> = []
    public private(set) var isSending = false
    /// The paper in use, and the ones that wait for it, the last one first.
    private(set) var paper = IdeasSheet()
    private var waiting: [IdeasSheet] = []
    /// Whether the person is on the paper, so another one mustn't take its place under what they write next.
    private(set) var isOnPaper = false
    /// What's on the paper.
    public var draft: String {
        get { paper.draft }
        set { paper.draft = newValue }
    }
    public var photo: Data? {
        get { paper.photo }
        set { paper.photo = newValue }
    }
    /// The idea just sent, so its paper can stick to the board once.
    private(set) var justSent: String? { didSet { if let justSent { sentHere.insert(justSent) } } }
    /// Sent since the app opened, so "in a few minutes" is still true of it.
    private(set) var sentHere: Set<String> = []
    /// The page is only what was sent from here, because the real one hasn't loaded.
    private var isPartial = false
    private(set) var isTakingBack = false
    /// Goes up with every change made here, so a page loaded before one isn't shown.
    @ObservationIgnored private var changes = 0
    /// The words last searched for, and the ideas the service found for them.
    private var found: (words: String, ids: Set<String>)?
    /// What an agent sent with no answer back, by its words, and what the page last said for it.
    @ObservationIgnored private var triedApart: [String: (id: String, shown: String?)] = [:]
    /// What an agent is sending now, by its words. The same words sent meanwhile are the same send.
    @ObservationIgnored private var sendingApart: [String: (key: UUID, id: String?, work: Task<Void, any Error>)] = [:]
    /// The new thing the person is looking at, which stays until they leave whatever the next page says.
    private var meeting: IdeasNew?
    /// About how long the service takes to read an idea.
    @ObservationIgnored var readTime: Duration = .seconds(12)
    @ObservationIgnored private var reload: Task<Void, Never>?
    /// Goes up as each drawing comes, or doesn't.
    var picturesDone = 0
    /// The copies of each caption on a page that's on screen now, those of them that aren't scrolled out of view, and
    /// the captions that stayed long enough to be read.
    @ObservationIgnored private var onScreen: [Caption: Set<UUID>] = [:]
    @ObservationIgnored private var inView: [Caption: Set<UUID>] = [:]
    @ObservationIgnored private(set) var readCaptions: Set<Caption> = []
    /// How long a caption is up before it counts as read, and how long it's gone before the person has left it.
    @ObservationIgnored var captionTimes: (read: Duration, left: Duration) = (.milliseconds(500), .seconds(1))
    /// Whether "Tell me on my phone" can be offered.
    private(set) var canAskPhone = false
    @ObservationIgnored private var loading: Task<Void, Never>?
    /// How many loads have begun.
    @ObservationIgnored private var loads = 0

    /// The boards on screen, and the page each has drawn. There's one for each window that shows it.
    @ObservationIgnored private(set) var boards: [UUID: Int] = [:]
    /// When somebody tapped a notification, until the board they asked for is on screen.
    @ObservationIgnored private var tapped: ContinuousClock.Instant?
    /// The places on screen where an idea's news is read.
    @ObservationIgnored private(set) var places: [UUID: String] = [:]
    /// How many "seen"s are on their way, and the ones that never arrived.
    @ObservationIgnored private var seeing = 0
    @ObservationIgnored private var unheard: [IdeasSeen] = []
    /// How often in a row what's on screen couldn't be marked as seen.
    @ObservationIgnored private var misses = 0
    /// Telling the service where this person's notifications go, whether to look again after, and the next try when it failed.
    @ObservationIgnored private(set) var telling: Task<Void, Never>?
    @ObservationIgnored private var tellsAgain = false
    @ObservationIgnored private var isGivingAddress = false
    @ObservationIgnored private(set) var retell: Task<Void, Never>?
    @ObservationIgnored private var retells = 0
    /// How long to wait before each new try. The last one repeats.
    @ObservationIgnored var retellsAfter: [Duration] = [.seconds(5), .seconds(15), .seconds(60), .seconds(300)]
    /// The longest to wait for the board to be drawn and what's on it to be marked.
    @ObservationIgnored var patience: Duration = .seconds(10)
    /// The longest somebody who tapped a notification waits for the board.
    @ObservationIgnored var longestTap: Duration = .seconds(5)
    /// What the service last said it heard since the app opened: an address, or nil inside for nowhere. Nil when we
    /// can't be sure, such as after a call with no answer.
    @ObservationIgnored private var told: String??
    /// An address was sent since the app opened, and the service may still have it.
    @ObservationIgnored private var mayHaveAddress = false
    /// "Take back my ideas" failed, and may have arrived all the same.
    @ObservationIgnored private var mayBeTakenBack = false

    private let store: IdeasStore
    private let phone: IdeasPhone?
    private let show: (@MainActor (_ spot: String) -> Void)?
    @ObservationIgnored private var pictures: [String: Data] = [:]

    /// - Parameters:
    ///   - show: Takes the person to a place in the app, by the name it gives ``IdeasSpot``. Without it, a finished
    ///     idea has no "Show me".
    ///   - phone: The app's notifications, for "Tell me on my phone". Without it, that isn't offered.
    public init(words: IdeasWords, store: IdeasStore, parts: IdeasParts = .all, phone: IdeasPhone? = nil,
                show: (@MainActor (_ spot: String) -> Void)? = nil) {
        self.words = words
        self.store = store
        self.parts = parts
        self.phone = phone
        self.show = show
    }

    // MARK: What's on it

    public var yours: [IdeasMine] { page?.yours ?? [] }
    /// Everybody else's, or none when the app leaves the board out.
    public var others: [IdeasOther] { parts.contains(.board) ? page?.others ?? [] : [] }
    /// Whether the box takes ideas.
    public var isOpen: Bool { page?.open ?? true }

    /// Whether Send works: there are words, and nothing is on its way.
    public var canSend: Bool { !trimmedDraft.isEmpty && !isSending && !isTakingBack && !paper.isAddingPicture && (isRewording || isOpen) }

    /// Whether the board is still waiting for its page.
    var needsLoad: Bool { page == nil || isPartial }

    /// The one line about an idea. With drawings left out, the drawing's own words stand in for it.
    func line(_ line: String?, _ drawing: IdeasDrawing?) -> String? {
        line ?? (parts.contains(.drawings) ? nil : drawing?.says)
    }

    /// What went wrong, in words for the person.
    var problem: String? { failure.flatMap(problem(of:)) }

    func problem(of failure: Failure) -> String? {
        if failure == .send { return paper.problem?.says }
        return missed == failure ? refusal ?? IdeasText.problem(failure) : nil
    }

    /// Whether the board shows a paper. Shut, it still shows words that aren't sent, and never goes while somebody is on it.
    var hasPaper: Bool { isOpen || isOnPaper || !paper.isBlank || waiting.contains { !$0.isBlank } }

    /// The line under the paper before Send.
    var beforeSend: String { words.beforeSend(board: parts.contains(.board), readBy: page?.readBy ?? words.readBy) }

    var isRewording: Bool { if case .rewording = screen { true } else { false } }
    private var trimmedDraft: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func mine(_ id: String) -> IdeasMine? { yours.first { $0.id == id } }
    /// The question the row opens. One they've already read waits until they've met everything that's new.
    var asked: IdeasMine? { yours.first { $0.state == .asked && $0.unseen } ?? (hasUnseen ? nil : yours.first { $0.state == .asked }) }
    var arrived: (id: String, words: String?)? {
        if let mine = yours.first(where: { $0.state == .in && $0.unseen }) { return (mine.id, mine.words) }
        if let other = others.first(where: { $0.place == .in && $0.wanted && $0.unseen }) { return (other.id, other.words) }
        return nil
    }

    /// The line under "Got an idea?", when there's news. It never quotes more than the idea's own words.
    public var news: String? {
        if let asked { return drawing(asked.drawing) == nil ? "There's an answer" : "There's a drawing of your idea" }
        if let arrived { return arrived.words.map { "It's in: \(IdeasText.oneLine($0))" } ?? "Something you wanted is in" }
        if yours.contains(where: \.unseen) { return "There's an answer" }
        if others.contains(where: { $0.wanted && $0.unseen }) { return "There's news on one you wanted" }
        return nil
    }

    /// The page in the order it reads, with what the paper's words find.
    var sections: IdeasSections {
        IdeasSections(yours: yours, others: others).showing(draft, found: found?.words == trimmedDraft ? found?.ids ?? [] : [],
                                                          keeping: read.union(pressed).union(others.filter { $0.wanted && $0.unseen }.map(\.id)))
    }

    /// Whether the row shows its "New" dot.
    public var hasUnseen: Bool { yours.contains(where: \.unseen) || others.contains { $0.wanted && $0.unseen } }

    /// A drawing, unless the app leaves them out.
    func drawing(_ drawing: IdeasDrawing?) -> IdeasDrawing? { parts.contains(.drawings) ? drawing : nil }

    /// Whether a finished idea has somewhere to be shown.
    public func canShow(_ id: String) -> Bool { spot(of: id) != nil }

    private func spot(of id: String) -> String? {
        guard show != nil else { return nil }
        if let mine = mine(id), mine.state == .in, !mine.update { return mine.spot }
        if let other = others.first(where: { $0.id == id }), other.place == .in, !other.update { return other.spot }
        return nil
    }

    /// Whether there's an idea of theirs for "Take back my ideas" to take back. Tapping a want again undoes it.
    var hasSomethingToTakeBack: Bool { !yours.isEmpty }

    // MARK: Opening

    /// Loads the page. Call it when the app opens and when it comes back, so the row can say there's news. It returns
    /// once a page asked for after the call is here, or didn't come.
    ///
    /// The page that asked can close while it loads, as Settings does when somebody opens the board from it. The load
    /// carries on for whoever else asked.
    public func refresh() async {
        // One that's already on its way may be older than what this call is about. Everybody who's waiting shares the next.
        let next = loads + 1
        while let loading { await loading.value }
        guard loads < next else { return }
        loads = next
        isLoading = true
        let load = Task {
            await self.load()
            isLoading = false
            loading = nil
        }
        loading = load
        await load.value
    }

    private func load() async {
        do {
            // A page asked for before a change landed would undo it on screen, so it's asked for again.
            for _ in 0..<3 {
                await quiet()
                let before = changes
                let loaded = try await store.load()
                let looked = await search(loaded)
                guard before == changes, isQuiet else { continue }
                show(looked, on: loaded)
                isPartial = false
                mayBeTakenBack = false
                foundTried()
                break
            }
            didNotLoad = needsLoad
        } catch {
            didNotLoad = true
        }
        // Without a page too, so turning them off doesn't wait for one, nor for whether the button can be offered.
        tellPhone()
        canAskPhone = await canAsk()
    }

    /// A Send with no answer is on the page, so it did arrive. The paper lets go of it, or the next words would replace
    /// an idea the person can see. Only what was sent comes off; anything else on the paper is an idea of its own.
    private func foundTried() {
        waiting = waiting.compactMap { sheet in
            guard let tried = sheet.tried, let idea = mine(tried.idea.id) else { return sheet }
            sentHere.insert(idea.id)
            return sheet.isBlank || sheet.holdsOnly(tried, shownAs: idea) ? nil : sheet.lettingGo
        }
        for (words, sent) in triedApart {
            guard let idea = mine(sent.id) else { continue }
            // Once its words are others, the same words again are a new idea.
            triedApart[words] = (sent.shown ?? idea.words) == idea.words ? (sent.id, idea.words) : nil
        }
        guard let tried = paper.tried, let idea = mine(tried.idea.id) else { return }
        sentHere.insert(idea.id)
        guard paper.holdsOnly(tried, shownAs: idea) else {
            paper = paper.lettingGo
            return
        }
        justSent = idea.id
        if isOnPaper { paper = IdeasSheet() } else { nextPaper() }
    }

    /// Looks through the whole board for what's on the paper, when the page doesn't hold all of it.
    func find() async {
        for _ in 0..<3 {
            await quiet()
            guard let page, found?.words != trimmedDraft, !Task.isCancelled else { return }
            let before = changes
            guard let looked = await search(page), !Task.isCancelled else { return }
            // An idea reported while it looked would come back, so it's looked for again.
            guard before == changes, isQuiet else { continue }
            // Another page may have loaded while it looked.
            if let page = self.page { show(looked, on: page) }
            return
        }
    }

    /// What the service finds for the words on the paper, or nil when there's nothing to look for or it didn't answer.
    private func search(_ page: IdeasPage) async -> (words: String, others: [IdeasOther])? {
        let words = trimmedDraft
        guard page.more, let find = store.find, parts.contains(.board), !isRewording, !IdeasText.keys(words).isEmpty,
              let others = try? await find(words).others, words == trimmedDraft else { return nil }
        return (words, others)
    }

    /// Puts `page` on screen with what a search found. With nothing new, what the last one found for the same words stays.
    private func show(_ looked: (words: String, others: [IdeasOther])?, on page: IdeasPage) {
        var page = page
        var others: [IdeasOther] = []
        if let looked {
            others = looked.others
            found = (looked.words, Set(others.map(\.id)))
        } else if page.more, let found, found.words == trimmedDraft {
            others = self.others.filter { found.ids.contains($0.id) }
        } else {
            found = nil
        }
        let held = Set(page.others.map(\.id))
        page.others += others.filter { !held.contains($0.id) }
        // The service stops sending what's new once it has been read, and somebody may still be looking at it.
        if page.new == nil, let new = self.page?.new, isUp(.new(id: new.id)) || readCaptions.contains(.new(id: new.id)) { page.new = new }
        self.page = page
    }

    private var isQuiet: Bool { busy.isEmpty && !isSending && !isTakingBack }

    /// Waits until nothing is on its way to the service.
    private func quiet() async {
        while !isQuiet, (try? await Task.sleep(for: .milliseconds(50))) != nil {}
    }

    /// The row was pressed. A finished idea opens where it is, and this returns false. Otherwise the app opens its
    /// ``IdeasBoard``, which starts on the question when one is waiting.
    public func open() async -> Bool {
        leftBoard()
        // Half-changed words are still where they were left.
        if isRewording { return true }
        if let asked {
            screen = .question(asked.id)
            return true
        }
        screen = .board
        if let arrived, canShow(arrived.id) {
            await show(arrived.id)
            return false
        }
        opensAt = nextNews()
        openings += 1
        return true
    }

    /// Call this when somebody taps a notification about ideas, whether the app was closed or open. It looks for what's
    /// new, then does what pressing ``IdeasRow`` does: show the ``IdeasBoard`` if it returns true. When the page takes
    /// long to come, the board opens without it.
    public func openFromNotification() async -> Bool {
        let next = loads + 1
        let start = ContinuousClock.now
        tapped = start
        Task { await refresh() }
        while loads < next || isLoading, ContinuousClock.now - start < longestTap {
            guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { break }
        }
        let opens = await open()
        tapped = opens ? .now : nil
        return opens
    }

    /// The news the board starts at, which is never what the person has just come from.
    private func nextNews(after id: String? = nil) -> String? {
        let others = others.filter { $0.wanted && $0.unseen }
        let yours = yours.filter { $0.unseen && $0.id != id }
        return yours.first { $0.state == .in }?.id ?? others.first { $0.place == .in }?.id ?? yours.first?.id ?? others.first?.id
    }

    /// The board closed, so it starts at the top until there's news again.
    func leftBoard() {
        opensAt = nil
        read = []
        pressed = []
    }

    /// A board is on screen, with the page as it is now.
    func drew(_ board: UUID) {
        boards[board] = revision
        tapped = nil
    }

    func closed(_ board: UUID) {
        boards[board] = nil
        if boards.isEmpty { leftBoard() }
    }

    /// The place where `idea`'s news is read came on screen, or left it when `idea` is nil.
    func place(_ place: UUID, shows idea: String?) { places[place] = idea }

    /// Takes the person to a finished idea.
    public func show(_ id: String) async {
        guard let spot = spot(of: id), let show else { return }
        visit += 1
        if let mine = mine(id) {
            landing = Landing(id: id, spot: spot, words: mine.words, isYours: true, drawing: drawing(mine.drawing))
        } else if let other = others.first(where: { $0.id == id }) {
            // Somebody who never asked for it is only taken there. It isn't theirs to frame.
            landing = other.wanted ? Landing(id: id, spot: spot, words: other.words, isYours: false, drawing: drawing(other.drawing)) : nil
        }
        show(spot)
        await saw([id])
    }

    /// The person left a finished thing, so its frame comes down.
    public func left(_ spot: String) {
        if landing?.spot == spot { landing = nil }
    }

    /// What ``IdeasSpotCaption`` says: that this was your idea, on one visit to it, or that a thing is new.
    enum Caption: Hashable { case landing(visit: Int), new(id: String) }

    /// One copy of a caption came on screen or went, or was scrolled in or out of view. It's taken down once it has been
    /// read and the person has left its page.
    ///
    /// A tab that isn't in front can put a caption up and take it away before anybody is there. Folding puts up a copy in
    /// the new layout and takes the old one away. Neither is leaving, and nor is scrolling past it.
    func caption(_ caption: Caption, _ copy: UUID, isOnScreen: Bool, isInView: Bool = true) {
        if isOnScreen, isInView { inView[caption, default: []].insert(copy) } else { inView[caption]?.remove(copy) }
        if isOnScreen {
            onScreen[caption, default: []].insert(copy)
            guard isInView else { return }
            Task {
                try? await Task.sleep(for: captionTimes.read)
                guard inView[caption]?.isEmpty == false, readCaptions.insert(caption).inserted else { return }
                if case .new(let id) = caption, let new = page?.new, new.id == id { await met(new) }
            }
        } else {
            onScreen[caption]?.remove(copy)
            Task {
                try? await Task.sleep(for: captionTimes.left)
                guard !isUp(caption), readCaptions.remove(caption) != nil else { return }
                switch caption {
                case .landing(let visit): if visit == self.visit { landing = nil }
                case .new(let id):
                    if let new = [meeting, page?.new].compactMap(\.self).first(where: { $0.id == id }) { left(new) }
                }
            }
        }
    }

    private func isUp(_ caption: Caption) -> Bool { onScreen[caption]?.isEmpty == false }

    /// The new thing to name at a place in the app.
    func new(at spot: String) -> IdeasNew? {
        guard parts.contains(.board) else { return nil }
        return [meeting, page?.new].compactMap(\.self).first { $0.spot == spot }
    }

    /// The person has met the newest thing in the app. Its line stays until they leave it, and never comes back.
    func met(_ new: IdeasNew) async {
        meeting = new
        await saySeen([IdeasSeen(id: new.id, state: IdeasOther.Place.in.rawValue)])
    }

    func left(_ new: IdeasNew) {
        if meeting == new { meeting = nil }
        guard page?.new == new else { return }
        page?.new = nil
        changes += 1
    }

    /// The person has seen these, so the row stops lighting up for them.
    public func saw(_ ids: [String]) async {
        let fresh = unseen.filter { ids.contains($0.id) }
        guard !fresh.isEmpty else { return }
        for index in page!.yours.indices where ids.contains(page!.yours[index].id) { page!.yours[index].unseen = false }
        for index in page!.others.indices where ids.contains(page!.others[index].id) { page!.others[index].unseen = false }
        changes += 1
        pressed.formUnion(fresh.map(\.id))
        read.formUnion(fresh.map(\.id).filter { id in mine(id) != nil || others.contains { $0.id == id && $0.wanted } })
        await saySeen(fresh)
    }

    var unseen: [IdeasSeen] {
        yours.filter(\.unseen).map { IdeasSeen(id: $0.id, state: $0.stateAsSent) }
            + others.filter(\.unseen).map { IdeasSeen(id: $0.id, state: $0.place.rawValue) }
    }

    /// Whether an idea they wanted has news on this visit, read by now or not. Its answer is on the row, because news
    /// behind a tap would be missed. It stays there when they stop wanting the idea, until they leave.
    func isNews(_ other: IdeasOther) -> Bool { read.contains(other.id) || (other.wanted && other.unseen) }

    /// Tells the service what the person has seen. Lost, it lights the row once more. It's said again when the service
    /// notifies people, or their phone would buzz about something they've read.
    private func saySeen(_ ideas: [IdeasSeen]) async {
        if await !hear(ideas) { tellPhone() }
    }

    /// False when it never arrived.
    private func hear(_ ideas: [IdeasSeen]) async -> Bool {
        seeing += 1
        defer { seeing -= 1 }
        do {
            try await store.saw(ideas)
        } catch is IdeasRefusal {
        } catch {
            unheard += ideas.filter { !unheard.contains($0) }
            return false
        }
        return true
    }

    /// Says once more what never arrived. False when it still didn't.
    private func hearAgain() async -> Bool {
        guard !unheard.isEmpty else { return true }
        let again = unheard
        unheard = []
        return await hear(again)
    }

    // MARK: Writing

    /// The person came to the paper.
    func takePaper() { isOnPaper = true }

    /// The person went on to something else. When they had cleared the paper, one that waits takes its place.
    func leavePaper() {
        isOnPaper = false
        guard !isRewording, paper.isBlank, waiting.contains(where: { !$0.isBlank }) else { return }
        let cleared = paper
        nextPaper()
        // What it sent may have arrived, so it waits behind the others.
        if cleared.tried != nil { waiting.insert(cleared, at: 0) }
    }

    private func nextPaper() {
        if let written = waiting.lastIndex(where: { !$0.isBlank }) {
            paper = waiting.remove(at: written)
        } else {
            paper = waiting.popLast() ?? IdeasSheet()
        }
    }

    /// Adds a picture to the paper it was picked for, which may be another one by the time it opens.
    func addPicture(to picked: UUID, _ open: @escaping () async -> Data?) {
        let picture = UUID()
        // The page can show that what was on that paper arrived while they were still choosing. Then it goes on the one
        // they came back to.
        let isThere = paper.key == picked || waiting.contains { $0.key == picked }
        let key = isThere || isRewording ? picked : paper.key
        change(key) { $0.adding = picture; $0.pictureFailed = false }
        Task {
            let photo = await open()
            change(key) {
                // Another one was picked since.
                guard $0.adding == picture else { return }
                $0.adding = nil
                $0.photo = photo
                $0.pictureFailed = photo == nil
            }
        }
    }

    private func change(_ key: UUID, _ work: (inout IdeasSheet) -> Void) {
        if paper.key == key { work(&paper) } else if let index = waiting.firstIndex(where: { $0.key == key }) { work(&waiting[index]) }
    }

    /// Sends what's on the paper: a new idea, or the new words for one that's been handed back.
    public func send() async {
        guard canSend else { return }
        let text = trimmedDraft
        let changing: String? = if case .rewording(let id) = screen { id } else { nil }
        // Sent again, the page may still show the first try, in one piece or several.
        let isAgain = paper.tried != nil
        isSending = true
        missed = nil
        paper.problem = nil
        do {
            if let changing {
                let changed = try await store.changeWords(changing, text)
                forgetApart(changing)
                keep(changed)
                toBoard(from: changing)
                justSent = changing
            } else {
                let sent = try await deliver(text, paper.photo)
                keepNew(sent)
                justSent = sent.id
                mayBeTakenBack = false
                tellPhone()
            }
            isOnPaper = false
            nextPaper()
            isSending = false
            reloadOnceRead()
        } catch {
            isSending = false
            let refusal = error as? IdeasRefusal
            paper.problem = (refusal?.says ?? IdeasText.problem(.send) ?? "", refusal != nil)
            guard refusal != nil else { return }
            // New words that came too late are still the person's. They stay on the paper, ready to send as a new idea,
            // and what was being written before comes back after that.
            if changing != nil { screen = .board }
            await refresh()
            return
        }
        if isPartial || isAgain { await refresh() }
    }

    /// Sends a new idea. When an earlier try may have arrived, that one is changed or replaced, so nobody's idea is on
    /// the board twice, and nothing the person has since taken off the paper is sent again.
    private func deliver(_ words: String, _ photo: Data?) async throws -> IdeasMine {
        let earlier = paper.tried
        if let earlier {
            do {
                if earlier.idea.photo != photo {
                    try await store.takeDown(earlier.idea.id)
                } else if earlier.idea.words == words, !earlier.isChanged {
                    return try await store.send(earlier.idea)
                } else {
                    paper.tried?.isChanged = true
                    return try await store.changeWords(earlier.idea.id, words)
                }
            } catch is IdeasRefusal {
                // It never arrived, was taken back or has its answer, so this is an idea of its own.
            }
        }
        let idea = IdeasDraft(id: UUID().uuidString, words: words, photo: photo)
        paper.tried = (idea, false)
        do {
            return try await store.send(idea)
        } catch let refusal as IdeasRefusal {
            // This one isn't there, and an earlier one still may be.
            paper.tried = earlier
            throw refusal
        }
    }

    /// Loads the page once the service has read what was sent, because it makes one Send with two ideas in it into two.
    private func reloadOnceRead() {
        reload?.cancel()
        reload = Task { [weak self, readTime] in
            guard (try? await Task.sleep(for: readTime)) != nil, !Task.isCancelled else { return }
            // From here another Send mustn't stop it, or it would say the page didn't load.
            self?.reload = nil
            await self?.refresh()
        }
    }

    /// Sends `text` as a new idea of its own, and leaves what's on the paper alone. Asked for again while it's going
    /// through, it's the same send.
    func sendApart(_ text: String) async throws {
        guard !isTakingBack else { throw IdeasReinsError.isTakingBack }
        if let going = sendingApart[text] { return try await going.work.value }
        let key = UUID()
        let work = Task {
            defer { if sendingApart[text]?.key == key { sendingApart[text] = nil } }
            try await sendOnce(text, key)
        }
        sendingApart[text] = (key, nil, work)
        try await work.value
    }

    /// One with no answer may have arrived, so the same words go again as the same idea, unless the page shows it.
    private func sendOnce(_ text: String, _ key: UUID) async throws {
        let tried = triedApart[text]
        if let tried, mine(tried.id) != nil {
            sentHere.insert(tried.id)
            return
        }
        let id = tried?.id ?? UUID().uuidString
        func post(_ id: String) async throws {
            triedApart[text] = (id, id == tried?.id ? tried?.shown : nil)
            if sendingApart[text]?.key == key { sendingApart[text]?.id = id }
            do {
                keepNew(try await store.send(IdeasDraft(id: id, words: text)))
            } catch let refusal as IdeasRefusal {
                triedApart[text] = nil
                throw refusal
            }
            triedApart[text] = nil
        }
        try await apart(id) {
            do {
                try await post(id)
            } catch let refusal as IdeasRefusal {
                // The page showed it once and the service won't have it back, so it was taken down somewhere else.
                guard tried?.shown != nil else { throw refusal }
                try await post(UUID().uuidString)
            }
        }
        mayBeTakenBack = false
        tellPhone()
        if isPartial { await refresh() }
    }

    /// The person moved on from an idea an agent sent, so the same words from now on are a new one.
    private func forgetApart(_ id: String) {
        triedApart = triedApart.filter { $0.value.id != id }
        sendingApart = sendingApart.filter { $0.value.id != id }
    }

    /// Changes the words of one of the person's ideas, and leaves what's on the paper alone.
    func changeApart(_ id: String, _ text: String) async throws {
        try await apart(id) {
            let changed = try await self.store.changeWords(id, text)
            self.forgetApart(id)
            self.keep(changed)
        }
    }

    private func apart(_ id: String, _ work: () async throws -> Void) async throws {
        guard !isTakingBack else { throw IdeasReinsError.isTakingBack }
        busy.insert(id)
        defer { busy.remove(id) }
        do {
            try await work()
            reloadOnceRead()
        } catch {
            throw IdeasReinsError(description: (error as? IdeasRefusal)?.says ?? IdeasText.problem(.send) ?? "")
        }
    }

    /// "Yes, that!"
    public func yes(_ id: String) async {
        let answer = mine(id)?.answer
        var isOwn = false
        await change(id) {
            var mine = try await self.store.yes(id)
            // Their own yes is no news to them. Anything that came back with it is.
            isOwn = mine.unseen && mine.state == .yes && (mine.answer == nil || mine.answer == answer)
            if isOwn { mine.unseen = false }
            self.keep(mine)
            if self.screen == .question(id) { self.toBoard(from: id) }
        }
        if isOwn, let mine = mine(id) { await saySeen([IdeasSeen(id: id, state: mine.stateAsSent)]) }
    }

    /// Hands the person's paper back to them, with their words on it.
    public func changeWords(_ id: String) {
        guard let mine = mine(id), mine.canChange, !isRewording, !isSending, !busy.contains(id) else { return }
        leavePaper()
        waiting.append(paper)
        paper = IdeasSheet()
        paper.draft = mine.words
        missed = nil
        opensAt = nil
        screen = .rewording(id)
    }

    /// Back to the board from the question, or from changing their words, with nothing sent.
    public func backToBoard() {
        guard !isRewording || !isSending else { return }
        if isRewording {
            isOnPaper = false
            nextPaper()
        }
        missed = nil
        switch screen {
        case .question(let id), .rewording(let id): toBoard(from: id)
        case .board: break
        }
    }

    /// The board, where it says the news that was waiting behind another page.
    private func toBoard(from id: String) {
        screen = .board
        opensAt = nextNews(after: id)
    }

    /// Opens the question about one of the person's ideas.
    public func ask(_ id: String) {
        guard mine(id)?.state == .asked, !isRewording else { return }
        missed = nil
        opensAt = nil
        screen = .question(id)
    }

    public func takeDown(_ id: String) async {
        await change(id) {
            try await self.store.takeDown(id)
            self.forgetApart(id)
            self.changes += 1
            self.page?.yours.removeAll { $0.id == id }
        }
    }

    /// Deletes everything the person sent and wanted. Asked for again while it's going through, it waits for the first.
    public func takeAllBack() async {
        guard !isTakingBack else {
            while isTakingBack, (try? await Task.sleep(for: .milliseconds(50))) != nil {}
            return
        }
        // From here nothing new goes out, or it would be deleted with the rest.
        isTakingBack = true
        if missed == .takeAllBack { missed = nil }
        // Something still going through would arrive after everything was deleted.
        while !busy.isEmpty || isSending || isGivingAddress, (try? await Task.sleep(for: .milliseconds(50))) != nil {}
        do {
            try await store.takeAllBack()
            missed = nil
            triedApart = [:]
            sendingApart = [:]
            // The service forgot the phone too.
            told = nil
            mayHaveAddress = false
            mayBeTakenBack = false
            changes += 1
            if var left = page {
                left.yours = []
                left.others = left.others.map { $0.wanting(false) }
                page = left
            }
        } catch {
            failed(.takeAllBack, error)
            // Whether it arrived shows on the next page.
            if refusal == nil {
                told = nil
                mayBeTakenBack = true
            }
        }
        isTakingBack = false
        await refresh()
    }

    // MARK: Other people's

    /// "I want this", or not any more.
    public func want(_ id: String, _ wanted: Bool) async {
        guard let other = others.first(where: { $0.id == id }), other.wanted != wanted, other.canWant else { return }
        var isOwn = false
        if isNews(other) { read.insert(id) }
        let wasUnsure = mayBeTakenBack
        await change(id) {
            self.pressed.insert(id)
            // What they were looking at when they pressed isn't news to them. An answer that comes after it is.
            var pressed = other.wanting(wanted)
            pressed.unseen = false
            self.replace(pressed)
            do {
                var now = try await self.store.want(id, wanted)
                isOwn = wanted && now.unseen && now.place == other.place && now.answer == other.answer
                if isOwn { now.unseen = false }
                self.replace(now)
                if wanted { self.mayBeTakenBack = false }
            } catch {
                self.replace(other)
                throw error
            }
        }
        if isOwn { await saySeen([IdeasSeen(id: id, state: other.place.rawValue)]) }
        // What was deleted without an answer is still on the page until it loads again.
        if wasUnsure, !mayBeTakenBack { await refresh() } else { tellPhone() }
    }

    /// Reports an idea, and hides it from this person at once.
    public func report(_ id: String) async {
        guard let index = others.firstIndex(where: { $0.id == id && $0.canReport }) else { return }
        await change(id) {
            let reported = self.page!.others.remove(at: index)
            self.changes += 1
            do {
                try await self.store.report(id)
            } catch {
                if var back = self.page {
                    back.others.insert(reported, at: min(index, back.others.count))
                    self.page = back
                }
                throw error
            }
        }
    }

    // MARK: The phone, and pictures

    /// "Tell me on my phone".
    public func askPhone() async {
        guard let phone else { return }
        _ = await phone.ask()
        canAskPhone = await canAsk()
        tellPhone()
    }

    private func canAsk() async -> Bool {
        // A service that needs an address could never tell a phone that gives none.
        guard let phone, store.news == nil || phone.address != nil else { return false }
        return await phone.canAsk()
    }

    /// Whether there's something on the board for this person to be told about, as far as we know.
    private var hasSomethingToHear: Bool {
        !mayBeTakenBack && (!yours.isEmpty || others.contains(where: \.wanted))
    }

    /// Whether this copy of the app gave the service an address that it may still have.
    private var gaveAddress: Bool {
        store.gaveAddress?() ?? mayHaveAddress
    }

    /// Tells the service where this person's notifications go, when that isn't what it last heard. Nobody waits for it,
    /// and it's tried again by itself.
    private func tellPhone() {
        guard let news = store.news, let address = phone?.address else { return }
        guard telling == nil else {
            tellsAgain = true
            return
        }
        retell?.cancel()
        retell = nil
        telling = Task {
            var isDone: Bool
            repeat {
                tellsAgain = false
                isDone = await tell(news, address)
            } while tellsAgain
            telling = nil
            if isDone { retells = 0 } else { tellLater() }
        }
    }

    private func tellLater() {
        guard let last = retellsAfter.last else { return }
        let wait = retells < retellsAfter.count ? retellsAfter[retells] : last
        retells += 1
        retell = Task { [weak self] in
            guard (try? await Task.sleep(for: wait)) != nil, !Task.isCancelled, let self else { return }
            // From here a new one mustn't stop it.
            retell = nil
            if needsLoad || mayBeTakenBack { await refresh() } else { tellPhone() }
        }
    }

    /// False when it has to be tried again.
    private func tell(_ news: @Sendable (String?) async throws -> Void, _ find: @Sendable () async throws -> String?) async -> Bool {
        // Without the page we can't know whether there's anything to be told about.
        let isKnown = page != nil && !mayBeTakenBack
        guard hasSomethingToHear || gaveAddress else { return isKnown }
        let address: String?
        do { address = try await find() } catch { return false }
        guard told != .some(address) else { return await hearAgain() }
        if address == nil {
            // Another phone with the same id may have given its own, so only what this copy gave is taken away.
            guard gaveAddress else { return true }
        } else {
            guard hasSomethingToHear else { return page != nil && !mayBeTakenBack }
            // The service sends what they haven't seen, so what's in front of them now is marked first.
            guard await hasSeenWhatIsOnScreen() else { return false }
        }
        // Something changed while this waited, so it looks again. Taking everything back ends with a look of its own.
        guard !tellsAgain, !isTakingBack, address == nil || hasSomethingToHear else { return true }
        isGivingAddress = true
        defer { isGivingAddress = false }
        let had = mayHaveAddress
        if address != nil { mayHaveAddress = true }
        // It can arrive with no answer back, so what the service knows isn't sure until it answers.
        told = nil
        do {
            try await news(address)
            told = .some(address)
            mayHaveAddress = address != nil
        } catch is IdeasRefusal {
            // The app's server doesn't take news yet, so there's nothing to try again until the app next opens.
            told = .some(address)
            mayHaveAddress = had
        } catch {
            return false
        }
        return true
    }

    /// Waits until each open board has drawn the page and the service knows what the person has read there. False when
    /// it couldn't, except the third time in a row, because then they'd never be told anything.
    private func hasSeenWhatIsOnScreen() async -> Bool {
        let start = ContinuousClock.now
        // A place says it's on screen just after its board is drawn, so nothing may be waiting three times in a row.
        var calm = 0
        while calm < 3, ContinuousClock.now - start < patience {
            guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return false }
            calm = isReading || seeing > 0 ? 0 : calm + 1
        }
        var isSeen = calm == 3
        if isSeen { isSeen = await hearAgain() }
        misses = isSeen ? 0 : misses + 1
        guard isSeen || misses >= 3 else { return false }
        misses = 0
        return true
    }

    /// Whether something on screen is about to be marked as seen.
    private var isReading: Bool {
        if boards.isEmpty, let tapped, ContinuousClock.now - tapped < patience { return true }
        let news = Set(unseen.map(\.id))
        return boards.values.contains { $0 < revision } || places.values.contains(where: news.contains)
    }

    /// A drawing's picture, fetched once.
    func picture(_ name: String) async -> Data? {
        if let kept = pictures[name] { return kept }
        let fetched = try? await store.picture(name)
        if let fetched { pictures[name] = fetched }
        return fetched
    }

    func stuck(_ id: String) {
        if justSent == id { justSent = nil }
    }

    private func change(_ id: String, _ work: () async throws -> Void) async {
        guard !isTakingBack, busy.insert(id).inserted else { return }
        if missed == .idea(id) { missed = nil }
        do {
            try await work()
            busy.remove(id)
        } catch {
            busy.remove(id)
            failed(.idea(id), error)
            // The page has moved on when the service says no.
            if refusal != nil { await refresh() }
        }
    }

    private func failed(_ kind: Failure, _ error: any Error) {
        missed = kind
        refusal = (error as? IdeasRefusal)?.says
    }

    /// One of the person's ideas as the service now has it, where it was, or first when it's new.
    private func keep(_ mine: IdeasMine) {
        changes += 1
        if let index = page?.yours.firstIndex(where: { $0.id == mine.id }) { page?.yours[index] = mine } else { page?.yours.insert(mine, at: 0) }
    }

    private func keepNew(_ mine: IdeasMine) {
        if page == nil {
            page = IdeasPage()
            isPartial = true
        }
        keep(mine)
    }

    private func replace(_ other: IdeasOther) {
        changes += 1
        if let index = page?.others.firstIndex(where: { $0.id == other.id }) { page?.others[index] = other }
    }
}

/// One paper, with what's on it, why that didn't send, and the send that may have arrived all the same.
struct IdeasSheet {
    /// Which paper it is, for a picture that is still opening.
    let key = UUID()
    var draft = "" { didSet { forgetProblem() } }
    var photo: Data? { didSet { forgetProblem() } }
    /// The picture still being added, and Send waits for it.
    var adding: UUID? { didSet { forgetProblem() } }
    var pictureFailed = false
    var problem: (says: String, isRefusal: Bool)?
    /// What was last sent with no answer back, and whether its words may have changed there since.
    var tried: Tried?

    typealias Tried = (idea: IdeasDraft, isChanged: Bool)

    var isAddingPicture: Bool { adding != nil }
    var isBlank: Bool { draft.isEmpty && photo == nil && !isAddingPicture }

    /// The reason words didn't send goes with the words.
    private mutating func forgetProblem() { if isBlank { problem = nil } }

    /// Whether there's nothing on it but what was sent, which the page now shows as `idea`.
    func holdsOnly(_ tried: Tried, shownAs idea: IdeasMine) -> Bool {
        draft.trimmingCharacters(in: .whitespacesAndNewlines) == (tried.isChanged ? idea.words : tried.idea.words)
            && photo == tried.idea.photo && !isAddingPicture
    }

    /// The same paper once its send has arrived. A refusal is about the words on it now, so that stays.
    var lettingGo: IdeasSheet {
        var sheet = self
        sheet.tried = nil
        if problem?.isRefusal == false { sheet.problem = nil }
        return sheet
    }
}

/// An idea is in one place only: a person's own that's in moves from "Yours" to the new things.
struct IdeasSections: Equatable {
    var waiting: [IdeasMine]
    var arrived: [IdeasMine]
    var new: [IdeasOther]
    var building: [IdeasOther]
    /// With the noes this person wanted first, each only its reason. A no leaves everybody else's board.
    var ideas: [IdeasOther]
    /// Whether some are held back until the person's writing finds them.
    var isCut = false

    /// How many of a section show before it's cut.
    static let limit = 12

    init(yours: [IdeasMine], others: [IdeasOther]) {
        waiting = yours.filter { $0.state != .in }
        arrived = yours.filter { $0.state == .in }
        new = others.filter { $0.place == .in }
        building = others.filter { $0.place == .building }
        ideas = others.filter { $0.place == .no && $0.wanted } + others.filter { $0.place == .idea }
    }

    /// What shows while `draft` is being written. A short board never changes under somebody writing; a cut one shows
    /// what their words find, once they find something.
    /// `ids` are the ones the service found for the same words, by its own search.
    /// `news` are the ones with something to tell the person, which stay whatever is on the paper.
    func showing(_ draft: String, found ids: Set<String> = [], keeping news: Set<String> = []) -> IdeasSections {
        guard [new, building, ideas].contains(where: { $0.count > Self.limit }) else { return self }
        var shown = self
        let all = new + building + ideas
        let here = Set(IdeasText.matching(draft, in: all).map(\.id))
        let found = here.union(ids.intersection(all.map(\.id)))
        shown.isCut = found.isEmpty
        func cut(_ section: [IdeasOther]) -> [IdeasOther] {
            guard found.isEmpty else { return section.filter { found.contains($0.id) || news.contains($0.id) } }
            // One they wanted is never held back.
            var room = Self.limit
            return section.filter { idea in
                if idea.wanted || idea.unseen || news.contains(idea.id) { return true }
                room -= 1
                return room >= 0
            }
        }
        shown.new = cut(new)
        shown.building = cut(building)
        shown.ideas = cut(ideas)
        return shown
    }
}

/// People's words, fitted into ours.
enum IdeasText {
    static func oneLine(_ words: String) -> String {
        words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static let didNotLoad = "This didn't load. Check your connection."
    static let no = "We're not doing this one."
    static let newer = "It's in the newest version. Update the app to get it."

    static func problem(_ failure: Ideas.Failure?) -> String? {
        switch failure {
        case .send: "That didn't send. Check your connection and send it again."
        case .idea, .takeAllBack: "That didn't go through. Check your connection and try again."
        case nil: nil
        }
    }

    /// What comes back under one of the person's own. A no is only its reason, and one that's asked or in says so with
    /// its button.
    static func back(_ mine: IdeasMine, sent: String?) -> String? {
        switch mine.state {
        case .sent: mine.answer ?? sent ?? "No answer yet."
        case .yes: mine.answer ?? "Yes! We'll tell you when it's in the app."
        case .no: mine.answer ?? no
        case .in: mine.update ? newer : mine.answer
        case .asked: mine.answer
        }
    }

    /// The one line under somebody else's idea.
    static func status(_ other: IdeasOther) -> String? {
        switch other.place {
        case .idea, .building: wanted(other)
        case .in: other.update ? newer : other.wanted ? "You wanted this too" : nil
        case .no: other.answer ?? no
        }
    }

    /// What the row of somebody else's idea says to VoiceOver.
    static func reads(_ other: IdeasOther) -> String {
        let words = [other.words, other.line].compactMap(\.self)
        return words.isEmpty ? other.drawing?.says ?? "An idea" : words.joined(separator: ", ")
    }

    @MainActor static var tellMe: String {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone ? "Tell me on my phone" : "Tell me on this iPad"
        #else
        "Tell me on this Mac"
        #endif
    }

    /// A button's name with the idea it's for, so a list of buttons read alone still makes sense. A person's words can
    /// be anything, and ones that would make a bad name are left off.
    static func name(_ title: String, _ other: IdeasOther) -> String {
        guard let words = other.words ?? other.line ?? other.drawing?.says, !oneLine(words).isEmpty else { return title }
        let name = "\(title): \(oneLine(words))"
        return OuroAccessibleName.problems(name, visible: title).isEmpty ? name : title
    }

    static func count(_ others: Int) -> String {
        others == 1 ? "You and 1 other want this." : "You and \(others.formatted()) others want this."
    }

    /// What it says once the person wants it. It never says nobody else does.
    static func wanted(_ other: IdeasOther) -> String? {
        guard other.wanted, other.canWant else { return nil }
        let told = "We'll tell you when it's in the app."
        guard let count = other.count else { return told }
        return "\(self.count(count)) \(told)"
    }

    /// The ideas a person's writing finds: those that hold its longer words. Empty when it finds none.
    static func matching(_ draft: String, in others: [IdeasOther]) -> [IdeasOther] {
        let keys = self.keys(draft)
        guard !keys.isEmpty else { return [] }
        return others.filter { other in
            let words = self.keys([other.words, other.line].compactMap(\.self).joined(separator: " "))
            // "unicorns" finds "unicorn", and the other way round.
            return keys.contains { key in words.contains { $0.hasPrefix(key) || key.hasPrefix($0) } }
        }
    }

    /// Words that are in nearly every idea, so they find nothing in particular.
    private static let common: Set<String> = [
        "the", "and", "for", "you", "your", "can", "could", "would", "should", "that", "this", "with", "have", "want", "wish",
        "when", "what", "from", "like", "more", "make", "add", "get", "let", "its", "but", "not", "are", "was", "were", "one",
        "some", "there", "they", "them", "then", "than", "app", "please", "into", "just", "also", "how", "who", "why", "all",
    ]

    static func keys(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 && !common.contains($0) }
    }
}
