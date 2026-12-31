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
    public private(set) var page: IdeasPage?
    public private(set) var screen: Screen = .board
    public private(set) var landing: Landing?
    /// The idea with the news that opened the board, so the board starts where it's on screen.
    private(set) var opensAt: String?
    /// The ideas whose news was read on this visit, so none leaves the board while somebody looks at it.
    private var read: Set<String> = []
    /// Goes up each time the person is taken somewhere, so leaving one frame never takes down the next.
    private(set) var visit = 0
    /// The visit whose drawing has coloured in. Folding puts up a new copy of the thing, which must not start again.
    @ObservationIgnored private var colouredVisit: Int?
    var hasColouredIn: Bool { colouredVisit == visit }
    func colouredIn(on visit: Int) { colouredVisit = visit }
    public private(set) var failure: Failure? { didSet { if failure == nil { refusal = nil } } }
    /// Why the service said no, when it did.
    private var refusal: String?
    public private(set) var isLoading = false
    /// Whether the last load didn't come back.
    public private(set) var didNotLoad = false
    /// The ideas with something on its way to the service. A second press on one does nothing.
    public private(set) var busy: Set<String> = []
    public private(set) var isSending = false
    /// What's on the paper.
    public var draft = ""
    public var photo: Data?
    /// The idea just sent, so its paper can stick to the board once.
    private(set) var justSent: String? { didSet { if let justSent { sentHere.insert(justSent) } } }
    /// Sent since the app opened, so "in a few minutes" is still true of it.
    private(set) var sentHere: Set<String> = []
    /// The page is only what was sent from here, because the real one hasn't loaded.
    private var isPartial = false
    private var isTakingBack = false
    /// A picture is still being added to the paper, and Send waits for it.
    var isAddingPicture = false
    /// Goes up with every change made here, so a page loaded before one isn't shown.
    @ObservationIgnored private var changes = 0
    /// The words last searched for, and the ideas the service found for them.
    private var found: (words: String, ids: Set<String>)?
    /// What was last sent from the paper with no answer back, and whether its words may have changed there since.
    @ObservationIgnored private var tried: (idea: IdeasDraft, isChanged: Bool)?
    /// About how long the service takes to read an idea.
    @ObservationIgnored var readTime: Duration = .seconds(12)
    @ObservationIgnored private var reload: Task<Void, Never>?
    /// Goes up as each drawing comes, or doesn't.
    var picturesDone = 0
    /// The copies of each caption on screen now, and the captions that stayed long enough to be read.
    @ObservationIgnored private var onScreen: [Caption: Set<UUID>] = [:]
    @ObservationIgnored private var readCaptions: Set<Caption> = []
    /// How long a caption is up before it counts as read, and how long it's gone before the person has left it.
    @ObservationIgnored var captionTimes: (read: Duration, left: Duration) = (.milliseconds(500), .seconds(1))
    /// Whether "Tell me on my phone" can be offered.
    private(set) var canAskPhone = false

    private let store: IdeasStore
    private let phone: IdeasPhone?
    private let show: (@MainActor (_ spot: String) -> Void)?
    /// Kept until a send works, so trying again is the same idea.
    private var draftID = UUID().uuidString
    /// The paper as it was before somebody's own words were handed back to them.
    private var keptDraft = ""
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
    public var canSend: Bool { !trimmedDraft.isEmpty && !isSending && !isAddingPicture && (isRewording || isOpen) }

    /// Whether the board is still waiting for its page.
    var needsLoad: Bool { page == nil || isPartial }

    /// The one line about an idea. With drawings left out, the drawing's own words stand in for it.
    func line(_ line: String?, _ drawing: IdeasDrawing?) -> String? {
        line ?? (parts.contains(.drawings) ? nil : drawing?.says)
    }

    /// What went wrong, in words for the person.
    var problem: String? { refusal ?? IdeasText.problem(failure) }
    /// The line under the paper before Send.
    var beforeSend: String { words.beforeSend(board: parts.contains(.board), readBy: page?.readBy ?? words.readBy) }

    var isRewording: Bool { if case .rewording = screen { true } else { false } }
    private var trimmedDraft: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func mine(_ id: String) -> IdeasMine? { yours.first { $0.id == id } }
    /// The question the row opens. One they've already read waits until they've met everything that's new.
    private var asked: IdeasMine? { yours.first { $0.state == .asked && $0.unseen } ?? (hasUnseen ? nil : yours.first { $0.state == .asked }) }
    private var arrived: (id: String, words: String?)? {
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
                                                          keeping: read.union(others.filter { $0.wanted && $0.unseen }.map(\.id)))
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

    /// Loads the page. Call it when the app opens and when it comes back, so the row can say there's news.
    public func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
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
                break
            }
            didNotLoad = needsLoad
        } catch {
            didNotLoad = true
        }
        canAskPhone = await phone?.canAsk() ?? false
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
        return true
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
    }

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

    /// One copy of a caption came on screen or went. It's taken down once it has been read and the person has left.
    ///
    /// A tab that isn't in front can put a caption up and take it away before anybody is there. Folding puts up a copy in
    /// the new layout and takes the old one away. Neither is leaving.
    func caption(_ caption: Caption, _ copy: UUID, isOnScreen: Bool) {
        if isOnScreen {
            onScreen[caption, default: []].insert(copy)
            Task {
                try? await Task.sleep(for: captionTimes.read)
                guard isUp(caption), readCaptions.insert(caption).inserted else { return }
                if case .new(let id) = caption, let new = page?.new, new.id == id { await met(new) }
            }
        } else {
            onScreen[caption]?.remove(copy)
            Task {
                try? await Task.sleep(for: captionTimes.left)
                guard !isUp(caption), readCaptions.remove(caption) != nil else { return }
                switch caption {
                case .landing(let visit): if visit == self.visit { landing = nil }
                case .new(let id): if let new = page?.new, new.id == id { left(new) }
                }
            }
        }
    }

    private func isUp(_ caption: Caption) -> Bool { onScreen[caption]?.isEmpty == false }

    /// The person has met the newest thing in the app. Its line stays until they leave it, and never comes back.
    func met(_ new: IdeasNew) async {
        // Lost, it only shows the line once more.
        try? await store.saw([IdeasSeen(id: new.id, state: IdeasOther.Place.in.rawValue)])
    }

    func left(_ new: IdeasNew) {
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
        read.formUnion(fresh.map(\.id).filter { id in mine(id) != nil || others.contains { $0.id == id && $0.wanted } })
        // Lost, it only lights the row once more.
        try? await store.saw(fresh)
    }

    var unseen: [IdeasSeen] {
        yours.filter(\.unseen).map { IdeasSeen(id: $0.id, state: $0.stateAsSent) }
            + others.filter(\.unseen).map { IdeasSeen(id: $0.id, state: $0.place.rawValue) }
    }

    /// Whether an idea they wanted has news on this visit, read by now or not. Its answer is on the row, because news
    /// behind a tap would be missed. It stays there when they stop wanting the idea, until they leave.
    func isNews(_ other: IdeasOther) -> Bool { read.contains(other.id) || (other.wanted && other.unseen) }

    /// Tells the service about something the person did themselves, which is no news to them.
    private func met(_ id: String, _ state: String) async {
        // Lost, it only lights the row once more.
        try? await store.saw([IdeasSeen(id: id, state: state)])
    }

    // MARK: Writing

    /// Sends what's on the paper: a new idea, or the new words for one that's been handed back.
    public func send() async {
        guard canSend else { return }
        let text = trimmedDraft
        let changing: String? = if case .rewording(let id) = screen { id } else { nil }
        // Sent again, the page may still show the first try, in one piece or several.
        let isAgain = changing == nil && tried != nil
        isSending = true
        failure = nil
        do {
            if let changing {
                keep(try await store.changeWords(changing, text))
                draft = keptDraft
                keptDraft = ""
                toBoard(from: changing)
                justSent = changing
            } else {
                let sent = try await deliver(IdeasDraft(id: draftID, words: text, photo: photo))
                keepNew(sent)
                draft = ""
                photo = nil
                draftID = UUID().uuidString
                tried = nil
                justSent = sent.id
            }
            isSending = false
            reloadOnceRead()
        } catch {
            isSending = false
            failed(.send, error)
            guard refusal != nil else { return }
            // New words that came too late are still the person's. They're on the paper, ready to send as a new idea.
            if changing != nil {
                if !keptDraft.isEmpty { draft = keptDraft }
                keptDraft = ""
                screen = .board
            }
            await refresh()
            return
        }
        if isPartial || isAgain { await refresh() }
    }

    /// Sends a new idea. When an earlier try may have arrived, that one is changed or replaced, so nobody's idea is on
    /// the board twice, and nothing the person has since taken off the paper is sent again.
    private func deliver(_ idea: IdeasDraft) async throws -> IdeasMine {
        let earlier = tried
        if let tried {
            do {
                if tried.idea.photo != idea.photo {
                    try await store.takeDown(tried.idea.id)
                } else if tried.idea == idea, !tried.isChanged {
                    return try await store.send(idea)
                } else {
                    self.tried?.isChanged = true
                    return try await store.changeWords(tried.idea.id, idea.words)
                }
            } catch is IdeasRefusal {
                // It never arrived, was taken back or has its answer, so this is an idea of its own.
            }
            draftID = UUID().uuidString
        }
        let idea = IdeasDraft(id: draftID, words: idea.words, photo: idea.photo)
        tried = (idea, false)
        do {
            return try await store.send(idea)
        } catch let refusal as IdeasRefusal {
            // This one isn't there, and an earlier one still may be.
            tried = earlier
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

    /// Sends `text` as a new idea of its own, and leaves what's on the paper alone.
    func sendApart(_ text: String) async throws {
        let id = UUID().uuidString
        try await apart(id) { self.keepNew(try await self.store.send(IdeasDraft(id: id, words: text))) }
        if isPartial { await refresh() }
    }

    /// Changes the words of one of the person's ideas, and leaves what's on the paper alone.
    func changeApart(_ id: String, _ text: String) async throws {
        try await apart(id) { self.keep(try await self.store.changeWords(id, text)) }
    }

    private func apart(_ id: String, _ work: () async throws -> Void) async throws {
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
        if isOwn, let mine = mine(id) { await met(id, mine.stateAsSent) }
    }

    /// Hands the person's paper back to them, with their words on it.
    public func changeWords(_ id: String) {
        guard let mine = mine(id), mine.canChange, !isRewording, !isSending, !busy.contains(id) else { return }
        keptDraft = draft
        draft = mine.words
        failure = nil
        opensAt = nil
        screen = .rewording(id)
    }

    /// Back to the board from the question, or from changing their words, with nothing sent.
    public func backToBoard() {
        guard !isRewording || !isSending else { return }
        if isRewording {
            draft = keptDraft
            keptDraft = ""
        }
        failure = nil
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
        failure = nil
        opensAt = nil
        screen = .question(id)
    }

    public func takeDown(_ id: String) async {
        await change(id) {
            try await self.store.takeDown(id)
            self.changes += 1
            self.page?.yours.removeAll { $0.id == id }
        }
    }

    /// Deletes everything the person sent and wanted.
    public func takeAllBack() async {
        guard !isTakingBack else { return }
        // Something still going through would arrive after everything was deleted.
        await quiet()
        isTakingBack = true
        do {
            try await store.takeAllBack()
            failure = nil
            changes += 1
            if var left = page {
                left.yours = []
                left.others = left.others.map { $0.wanting(false) }
                page = left
            }
        } catch {
            failed(.takeAllBack, error)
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
        await change(id) {
            // What they were looking at when they pressed isn't news to them. An answer that comes after it is.
            var pressed = other.wanting(wanted)
            pressed.unseen = false
            self.replace(pressed)
            do {
                var now = try await self.store.want(id, wanted)
                isOwn = wanted && now.unseen && now.place == other.place && now.answer == other.answer
                if isOwn { now.unseen = false }
                self.replace(now)
            } catch {
                self.replace(other)
                throw error
            }
        }
        if isOwn { await met(id, other.place.rawValue) }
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
        canAskPhone = await phone.canAsk()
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
        if failure == .idea(id) { failure = nil }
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
        failure = kind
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
                if idea.wanted || idea.unseen { return true }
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
        guard let words = other.words ?? other.line ?? other.drawing?.says else { return title }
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
