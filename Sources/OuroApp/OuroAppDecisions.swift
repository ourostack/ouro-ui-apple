import Foundation
import OuroA2UI

/// What may be on the screen, and what a person may do to it. The parts that draw it answer both.
public protocol OuroAppScreenRules: Sendable {
    /// Why this can't be drawn, in words for a log. Empty when it can.
    func problems(in tree: ComposedNode) -> [String]
    /// Why this event doesn't count, in words for a log. Empty when it does. `drawn` is what was on the screen when the person acted.
    func problems(with event: OuroAppEvent, on tree: ComposedNode, drawn: ComposedNode) -> [String]
}

/// Something left to do, kept in the inbox until a brain has finished with it.
struct OuroAppErrand: Sendable, Equatable {
    var id: String
    var value: OuroAppValue
    /// How many brains have stopped with it.
    var tries = 0
}

/// Core's reference host (`src/app-host-reference.mts` in ouro-ui-core), ported: what the host does next, and nothing about how.
///
/// It has no clock, files or screen. Every input changes the state, and then `settle` alone decides what is sent, when a brain starts and
/// when the lock goes. `app-host.cases.json` replays against it. A change starts in core.
struct OuroAppDecisions: Sendable {
    /// How long a brain may take over one message, counting only time the app runs.
    static let replyTimeout: Int64 = 10_000
    /// A brain that has answered its start and lasts this long has started well. So has one that goes to the back or closes in good order.
    static let goodStart: Int64 = 60_000
    /// After this many bad starts in a row, the app's fallback shows.
    static let badStarts = 2
    /// How long a host that has the lock may keep it once a person has chosen to carry on in another one.
    static let takeoverTimeout: Int64 = 2_000

    enum Platform: Sendable { case web, phone }
    enum Phase: String, Sendable { case new, running, background, waiting, closing, stopped, fallback }
    enum Lock: String, Sendable { case held, released, waiting }

    /// What the host reads each time it gets the lock: another process may have changed all of it.
    struct Store: Sendable, Equatable {
        var revision: Int
        var unprovedStarts: Int
        var inbox: [OuroAppErrand]
    }

    enum Input: Sendable {
        /// `keepAs` names the inbox entry that a link becomes if no brain can take it.
        case open(now: Int64, start: OuroAppMessage.Start, store: Store, keepAs: String?, inBack: Bool)
        /// Another process has the lock. What it was opened for is left as an errand.
        case openBusy(now: Int64, start: OuroAppMessage.Start, errand: OuroAppErrand?, inBack: Bool)
        /// Another process hasn't let go of the lock for a second.
        case lockBusy(now: Int64)
        case lockAcquired(now: Int64, store: Store, start: OuroAppMessage.Start)
        /// The app moved to the front or the back, or the device changed. `keepAs` comes with every link and push. Never a back.
        case message(OuroAppMessage, keepAs: String?)
        /// The person went back. The host decides who gets it.
        case back(now: Int64)
        case event(now: Int64, OuroAppEvent, drawn: ComposedNode)
        /// The generation says which brain it came from: a dropped one can still be talking.
        case reply(OuroAppReply, generation: Int, now: Int64)
        case jobResult(id: String, generation: Int, OuroAppAnswer, now: Int64)
        case jobTimeout(id: String, generation: Int, now: Int64)
        case inboxArrived(OuroAppErrand, now: Int64)
        case brainFault(generation: Int, now: Int64, start: OuroAppMessage.Start)
        case takeoverAsked(now: Int64)
        /// A person chose to carry on here.
        case carryOn(now: Int64)
        /// The system is about to put the app to sleep.
        case timeUp(now: Int64)
        /// `ran` is how long the app has been running since the last clock, or since the message in flight was sent if that's later.
        case clock(now: Int64, ran: Int64, start: OuroAppMessage.Start)
    }

    enum Effect: Sendable, Equatable {
        enum LockAction: String, Sendable { case acquire, release, wait }
        enum InboxAction: String, Sendable { case append, count, delete }

        case lock(LockAction)
        case inbox(InboxAction, OuroAppErrand)
        case send(OuroAppMessage, generation: Int)
        case draw(ComposedNode)
        case focus(id: String)
        case say(String)
        /// The event won't be answered, so its part stops waiting.
        case refuseEvent(id: String, name: String)
        case startJob(OuroAppJob, generation: Int)
        case cancelJob(id: String, generation: Int)
        case fallback(OuroAppFallback)
        case offerTakeover
        case askTakeover
        /// Who has back from now on: the brain, or the platform, which has it until the first of these.
        case backGoesTo(brain: Bool)
        /// Do what back does here without the app.
        case platformBack
        case dropBrain(generation: Int)
        case persistStarts(Int)
        case report(String)
    }

    private enum Queued: Sendable {
        case message(OuroAppMessage)
        case event(OuroAppMessage, OuroAppEvent, drawn: ComposedNode)
        case call(Call)

        var message: OuroAppMessage {
            switch self {
            case .message(let message), .event(let message, _, _): message
            case .call(let call): call.message
            }
        }
        var isAnswer: Bool { if case .answer = message.content { true } else { false } }
    }

    private struct Call: Sendable {
        var message: OuroAppMessage
        var keepAs: String
    }

    private struct OpenJob: Sendable {
        enum State { case running, finishing, answerWaiting, answerDelivered, ended }
        var job: OuroAppJob
        var generation: Int
        /// `finishing` is a save whose brain has gone: it runs to its end and nobody is told.
        var state: State
        /// While it runs in the back, the host keeps the lock.
        var holdsLock: Bool
    }

    /// An entry the brain is done with, and the saves it still waits for. `answered`: it answered the link or push and never named the entry.
    private struct Leaving: Sendable {
        var entry: String
        var saves: Set<String>
        var generation: Int
        var answered: Bool
    }

    var platform: Platform
    let rules: any OuroAppScreenRules

    private(set) var phase = Phase.new
    private(set) var inForeground = true
    private(set) var lock = Lock.released
    /// The store's revision, and the one the brain knows. Nil: there is no brain, and the next thing it gets is a start.
    private(set) var revision = 0
    private(set) var loadedRevision: Int?
    private(set) var generation = 0
    /// Starts in a row that haven't proved good, this one included.
    private(set) var unprovedStarts = 0
    private(set) var wakeAt: Int64?
    private(set) var inbox: [OuroAppErrand] = []
    /// The newest tree that passed its check: what is on the screen, and what events are checked against.
    private(set) var tree: ComposedNode?
    /// The message in flight.
    private(set) var active: OuroAppMessage?
    private(set) var startedAt: Int64?

    /// There is work to do in the back, so its jobs keep the lock.
    private var backWork = false
    private var nextStart: OuroAppMessage.Start?
    /// The link that opened the app, until a brain has answered a start that held it.
    private var openedWith: (link: String, keepAs: String, tries: Int)?
    private var capabilities: [String] = []
    private var queue: [Queued] = []
    private var activeCall: Call?
    private var activeMilliseconds: Int64 = 0
    private var jobs: [OpenJob] = []
    /// The ids of this brain's jobs that have ended.
    private var usedIDs: Set<String> = []
    /// Entries this brain has been given.
    private var given: Set<String> = []
    /// Entries whose try was saved before this brain got them, because a crash leaves no time to.
    private var counted: Set<String> = []
    private enum Takeover { case asked, given }
    private var takeover: Takeover?
    /// When another process asked for the lock. It goes `takeoverTimeout` later at the latest.
    private(set) var takeoverAskedAt: Int64?
    /// What the brain last said: whether back does something on its screen.
    private var canBack = false
    private var backToldBrain = false
    /// Another process has had the lock for a while.
    private var lockIsBusy = false
    /// The page for `storeInUse` is up.
    private(set) var inUsePage = false
    /// The inbox entry of the link or push in flight. It goes once the brain has answered and its saves have landed.
    private var keptInFlight: String?
    private var leaving: [Leaving] = []
    /// The newest typing sent for each field, so a repeat of it isn't sent once the field has gone.
    private var lastWords: [String: [String: OuroAppValue]] = [:]
    private var effects: [Effect] = []

    init(platform: Platform = .phone, rules: any OuroAppScreenRules) {
        self.platform = platform
        self.rules = rules
    }
}

// MARK: One step

extension OuroAppDecisions {
    /// Takes one input, and gives what to do about it, in the order to do it.
    mutating func step(_ input: Input) -> [Effect] {
        effects = []
        let now = input.now
        if let problem = input.problem {
            report(problem)
            return effects
        }
        if let start = input.start { nextStart = start }
        take(input, now)
        settle(now)
        settleBack()
        // A long life has many jobs, so only the ids of those that are over are kept.
        for item in jobs where item.state == .ended && item.generation == generation { usedIDs.insert(item.job.id) }
        jobs.removeAll { $0.state == .ended }
        defer { effects = [] }
        return effects
    }

    private mutating func take(_ input: Input, _ now: Int64) {
        switch input {
        case .open(_, let start, let store, let keepAs, let inBack):
            inForeground = !inBack
            backWork = inBack
            effects.append(.lock(.acquire))
            var store = store
            if let link = start.link, let keepAs {
                openedWith = (link, keepAs, 0)
                if platform == .phone, let entry = keep(OuroAppMessage(now: now, .device(.link(link))), keepAs) { store.inbox.append(entry) }
            }
            gotLock(store)
        case .openBusy(_, _, let errand, let inBack):
            inForeground = !inBack
            backWork = inBack
            lock = .waiting
            effects.append(.lock(.wait))
            // It's in the inbox now, so it reaches the brain from there and only from there.
            if let errand { effects.append(.inbox(.append, errand)) }
            lockIsBusy = true
            showInUse()
        case .lockBusy:
            guard !ended, lock == .waiting else { return }
            lockIsBusy = true
            if inForeground, !inUsePage { showInUse() }
        case .lockAcquired(_, let store, _):
            switch lock {
            case .held: report("it has the lock already")
            // It came as the host was taking its request back.
            case .released: effects.append(.lock(.release))
            case .waiting: gotLock(store)
            }
        case .message(let message, let keepAs): take(message, keepAs)
        case .back:
            if backIsTheBrains { queue.append(.message(OuroAppMessage(now: now, .device(.back)))) } else { effects.append(.platformBack) }
        case .event(_, let event, let drawn):
            if ended { refuse(event) } else { queue.append(.event(OuroAppMessage(now: now, .event(event)), event, drawn: drawn)) }
        case .reply(let reply, let from, _):
            if from == generation, loadedRevision != nil { take(reply, now) }
        case .jobResult(let id, let from, let answer, _): jobEnded(id, from, answer, now)
        case .jobTimeout(let id, let from, _): jobEnded(id, from, nil, now)
        case .inboxArrived(let entry, _):
            guard !ended else { return }
            if !inbox.contains(where: { $0.id == entry.id }) { inbox.append(entry) }
            wakeForWork()
        case .brainFault(let from, _, _):
            if from == generation { brainStopped(now) }
        case .takeoverAsked:
            // One that was already waiting goes behind the one where somebody tapped.
            if lock == .waiting { effects += [.lock(.release), .lock(.acquire)] }
            guard lock == .held, takeoverAskedAt == nil else { return }
            takeoverAskedAt = now
            // One that is closing or shows its fallback lets go by itself, and has no brain to tell. The limit still counts.
            guard !ended else { return }
            takeover = .asked
            inForeground = false
            queue.append(.message(OuroAppMessage(now: now, .life(.background))))
        case .carryOn:
            guard !ended, lock != .held else { return }
            if !inForeground { queue.append(.message(OuroAppMessage(now: now, .life(.foreground)))) }
            inForeground = true
            backWork = false
            askForLock()
            effects.append(.askTakeover)
        case .timeUp:
            if !inForeground, lock != .released { stopAndLetGo(now) }
        case .clock(_, let ran, _): clock(now, ran)
        }
    }

    private mutating func take(_ message: OuroAppMessage, _ keepAs: String?) {
        if case .life(let life) = message.content { inForeground = life == .foreground }
        if message.isCall, let keepAs {
            // A phone writes it down the moment it comes, so a crash can't lose it.
            if platform == .phone, let entry = keep(message, keepAs) { inbox.append(entry) }
            if ended || (isClosing && lock != .held) {
                if platform == .web { keep(message, keepAs) }
            } else {
                queue.append(.call(Call(message: message, keepAs: keepAs)))
                wakeForWork()
            }
            return
        }
        guard !ended else { return }
        queue.append(.message(message))
        guard case .life(let life) = message.content else { return }
        if inForeground { backWork = false }
        if life == .closing, lock != .held { keepWaitingCalls() }
        if life == .closing, loadedRevision == nil { leave() } else if life != .background { askForLock() }
        if inForeground, lockIsBusy, !inUsePage { showInUse() }
    }

    /// A job's end. No answer means it ran out of time.
    private mutating func jobEnded(_ id: String, _ from: Int, _ given: OuroAppAnswer?, _ now: Int64) {
        guard let index = jobs.firstIndex(where: { $0.job.id == id && $0.generation == from }),
              jobs[index].state == .running || jobs[index].state == .finishing else { return }
        var result = OuroAppAnswer.failed(.timedOut)
        if let given {
            // The brain is waiting and the job is over, whatever the host made of it.
            if let problem = jobs[index].job.work.problem(with: given) {
                report("job \(id): \(problem)")
                result = .failed(.refused)
            } else {
                result = given
            }
        } else {
            effects.append(.cancelJob(id: id, generation: from))
        }
        let told = jobs[index].state != .finishing
        jobs[index].state = .ended
        if jobs[index].job.work.isSave {
            let landed = result.failure == nil
            if landed {
                revision += 1
                if loadedRevision != nil { loadedRevision = revision }
            }
            saveEnded(jobs[index], landed: landed)
        }
        if told { answer(index, result, now) }
    }

    /// Stops what holds the lock and lets go at once: iOS ends an app that sleeps with a lock.
    private mutating func stopAndLetGo(_ now: Int64) {
        for index in jobs.indices where (jobs[index].state == .running && (jobs[index].holdsLock || ended)) || jobs[index].state == .finishing {
            cancel(index, answerAt: now)
        }
        if isClosing { leave() }
        guard !ended else { return }
        keepCallInFlight()
        keepWaitingCalls()
        startedWell()
        letGo()
    }

    private mutating func clock(_ now: Int64, _ ran: Int64) {
        if active != nil { activeMilliseconds += ran }
        // Somebody is waiting in the other process, so this one lets go even if it has come to the front again.
        if takeoverIsDue(now) { return stopAndLetGo(now) }
        if active != nil, activeMilliseconds >= Self.replyTimeout { return brainStopped(now) }
        if lastedAMinute(now) { startedWell() }
        guard let wake = wakeAt, now >= wake else { return }
        wakeAt = nil
        queue.append(.message(OuroAppMessage(now: now, .wake)))
        wakeForWork()
    }
}

// MARK: Small steps

extension OuroAppDecisions {
    /// Nothing starts or is sent again: the app is on its way out, or its fallback is showing.
    var ended: Bool { phase == .closing || phase == .stopped || phase == .fallback }

    /// A time before it was asked means the device's clock was set back, and then nobody knows how long it has been.
    private func takeoverIsDue(_ now: Int64) -> Bool {
        guard let takeoverAskedAt else { return false }
        let waited = Int128(now) - Int128(takeoverAskedAt)
        return waited < 0 || waited >= Int128(Self.takeoverTimeout)
    }

    private var backIsTheBrains: Bool { canBack && !ended && !inUsePage && !isClosing }

    /// The platform hears who has back as soon as that changes, before anybody goes back.
    private mutating func settleBack() {
        guard backIsTheBrains != backToldBrain else { return }
        backToldBrain.toggle()
        effects.append(.backGoesTo(brain: backToldBrain))
    }

    /// Done later, a waiting back could take a person somewhere they never asked to go. One already sent is the brain's to answer.
    private mutating func forgetBacks() { queue.removeAll { $0.message.content == .device(.back) } }

    private var isClosing: Bool { active?.isClosing == true || queue.contains { $0.message.isClosing } }

    private mutating func report(_ reason: String) { effects.append(.report(reason)) }
    private mutating func refuse(_ event: OuroAppEvent) { effects.append(.refuseEvent(id: event.id, name: event.name)) }

    private mutating func answer(_ index: Int, _ result: OuroAppAnswer, _ now: Int64) {
        jobs[index].state = .answerWaiting
        queue.append(.message(OuroAppMessage(now: now, .answer(id: jobs[index].job.id, result))))
    }

    /// Stops a job, and takes its answer back out of the queue if it's waiting there.
    private mutating func cancel(_ index: Int, answerAt: Int64?) {
        let item = jobs[index]
        guard item.state != .ended, item.state != .answerDelivered else { return }
        if item.state == .running || item.state == .finishing { effects.append(.cancelJob(id: item.job.id, generation: item.generation)) }
        if item.generation == generation {
            queue.removeAll { if case .answer(let id, _) = $0.message.content { id == item.job.id } else { false } }
        }
        jobs[index].state = .ended
        saveEnded(item, landed: false)
        if let answerAt, item.state != .finishing { answer(index, .failed(.cancelled), answerAt) }
    }

    /// An errand goes once every save it waits for has landed. When one didn't, the entry stays.
    private mutating func saveEnded(_ item: OpenJob, landed: Bool) {
        let id = item.job.id
        guard landed else {
            leaving.removeAll { $0.generation == item.generation && $0.saves.contains(id) }
            return
        }
        for index in leaving.indices where leaving[index].generation == item.generation { leaving[index].saves.remove(id) }
        clearInbox()
    }

    private mutating func clearInbox() {
        guard lock == .held else { return }
        for done in leaving where done.saves.isEmpty {
            guard let index = inbox.firstIndex(where: { $0.id == done.entry }) else { continue }
            effects.append(.inbox(.delete, inbox.remove(at: index)))
        }
        leaving.removeAll(where: \.saves.isEmpty)
    }

    private mutating func clearStarts() {
        guard lock == .held else { return }
        startedAt = nil
        guard unprovedStarts != 0 else { return }
        unprovedStarts = 0
        if platform == .phone { effects.append(.persistStarts(0)) }
    }

    /// Only a brain that is still there, and has answered its start, has started well.
    private mutating func startedWell() {
        if loadedRevision != nil, !isStarting { clearStarts() }
    }

    private var isStarting: Bool { if case .start = active?.content { true } else { false } }

    private func lastedAMinute(_ now: Int64) -> Bool {
        startedAt.map { Int128(now) - Int128($0) >= Int128(Self.goodStart) } ?? false
    }

    private mutating func askForLock() {
        guard lock == .released else { return }
        lock = .waiting
        effects.append(.lock(.acquire))
    }

    /// An app that has let go in the back takes the lock again for this.
    private mutating func wakeForWork() {
        guard lock == .released else { return }
        if !inForeground { backWork = true }
        askForLock()
    }

    private mutating func count(_ index: Int, _ more: Int) {
        inbox[index].tries += more
        effects.append(.inbox(.count, inbox[index]))
    }

    private mutating func showInUse() {
        forgetBacks()
        inUsePage = true
        effects += [.fallback(.storeInUse), .offerTakeover]
    }

    private func isBusy(with entry: String) -> Bool {
        if case .errand(entry, _) = active?.content { true } else { keptInFlight == entry }
    }

    /// A brain that hasn't stopped did no harm with what it isn't still busy with.
    private mutating func takeBackTries() {
        guard lock == .held else { return }
        for index in inbox.indices where counted.contains(inbox[index].id) && !isBusy(with: inbox[index].id) { count(index, -1) }
    }

    private mutating func letGo() {
        forgetBacks()
        takeoverAskedAt = nil
        backWork = false
        lockIsBusy = false
        // It ended in good order, so what it was given did no harm, except perhaps what it's still busy with.
        takeBackTries()
        // What it's still busy with keeps its count until the brain answers, so one brain never counts twice.
        counted = counted.filter(isBusy(with:))
        // Letting go also takes back a request that hasn't been met.
        if lock != .released { effects.append(.lock(.release)) }
        lock = .released
        if takeover != nil, !ended {
            takeover = .given
            showInUse()
            // A person who came back here gets it when the other one closes. It asks nobody to let go.
            if inForeground { askForLock() }
        }
    }

    private mutating func gotLock(_ store: Store) {
        lock = .held
        lockIsBusy = false
        revision = store.revision
        inbox = store.inbox
        // A phone's waiting links and pushes are in the inbox, where another process may have dealt with them meanwhile.
        if platform == .phone {
            let there = Set(inbox.filter(mayGive).map(\.id))
            queue.removeAll { if case .call(let call) = $0 { !there.contains(call.keepAs) } else { false } }
        }
        // In a browser the host outlives its brain, so it counts for itself: a page reloaded in a hurry isn't a bad start.
        if platform == .phone { unprovedStarts = store.unprovedStarts }
        // Another process has changed what this brain read, so it's out of date.
        if let loadedRevision, loadedRevision != store.revision {
            let closing = isClosing
            forgetBrain()
            if closing { leave() }
        }
        clearInbox()
        if !ended, loadedRevision == nil, unprovedStarts >= Self.badStarts { showFallback(.badStarts) }
    }

    private mutating func refuseWaitingEvents() {
        for case .event(_, let event, _) in queue { refuse(event) }
        queue.removeAll { if case .event = $0 { true } else { false } }
    }

    /// No brain here can take these, so they go in the inbox for the next one. That needs no lock. A phone's are there already.
    private mutating func keepWaitingCalls() {
        if platform == .web {
            if let openedWith {
                effects.append(.inbox(.append, OuroAppErrand(id: openedWith.keepAs, value: ["link": .string(openedWith.link)], tries: openedWith.tries)))
            }
            for case .call(let call) in queue { keep(call.message, call.keepAs) }
        }
        openedWith = nil
        queue.removeAll { if case .call = $0 { true } else { false } }
    }

    /// The app may be ended in its sleep, so what the brain hasn't answered yet goes in the inbox too, and out again if it does answer.
    private mutating func keepCallInFlight() {
        guard platform == .web else {
            activeCall = nil
            return
        }
        guard active != nil, let id = activeCall?.keepAs ?? openedWith?.keepAs else { return }
        if let activeCall { keep(activeCall.message, id) }
        activeCall = nil
        keptInFlight = id
        given.insert(id)
    }

    @discardableResult
    private mutating func keep(_ message: OuroAppMessage, _ id: String, tries: Int = 0) -> OuroAppErrand? {
        guard let entry = message.errand(id: id, tries: tries) else { return nil }
        effects.append(.inbox(.append, entry))
        return entry
    }

    private mutating func eventCounts(_ event: OuroAppEvent, drawn: ComposedNode) -> Bool {
        guard let tree else { return false }
        let words = event.name == "change" && event.value?["edit"]?.number != nil ? event.value : nil
        let here = tree.holds(event.id)
        // What a person typed in a field that has gone still counts, but once, checked against the tree that held it.
        if !here, words == nil || words == lastWords[event.id] { return false }
        guard rules.problems(with: event, on: here ? tree : drawn, drawn: drawn).isEmpty else { return false }
        if let words { lastWords[event.id] = words }
        return true
    }

    /// Forgets everything that belonged to the old brain. Its saves run on; what a person or the system did waits for the new one.
    private mutating func forgetBrain(stopped: Bool = false) {
        guard loadedRevision != nil else { return }
        forgetBacks()
        effects.append(.dropBrain(generation: generation))
        if case .event(let event) = active?.content { refuse(event) }
        for index in jobs.indices {
            switch jobs[index].state {
            case .running where jobs[index].job.work.isSave: jobs[index].state = .finishing
            case .running: cancel(index, answerAt: nil)
            case .finishing: break
            default: jobs[index].state = .ended
            }
        }
        queue.removeAll {
            guard case .message(let message) = $0 else { return false }
            switch message.content {
            case .device, .life: return false
            default: return true
            }
        }
        if stopped {
            // It may be what stopped it, so it waits its turn among the errands. A phone's is there already, its try counted.
            if platform == .web, let activeCall, let entry = keep(activeCall.message, activeCall.keepAs, tries: 1) { inbox.append(entry) }
            if isStarting { openedWith?.tries += 1 }
            if lock == .held {
                for index in inbox.indices where given.contains(inbox[index].id) && !counted.contains(inbox[index].id) { count(index, 1) }
            }
            backWork = false
        } else {
            takeBackTries()
            if let activeCall { queue.insert(.call(activeCall), at: 0) }
        }
        active = nil
        activeCall = nil
        keptInFlight = nil
        loadedRevision = nil
        canBack = false
        startedAt = nil
        wakeAt = nil
        given = []
        counted = []
        // It answered these, but what it learned from them went with it.
        leaving.removeAll(where: \.answered)
        lastWords = [:]
    }

    private mutating func showFallback(_ reason: OuroAppFallback) {
        // A brain that says it can't run has answered, so it isn't busy with the link that opened the app.
        if reason == .version { keptInFlight = nil }
        forgetBrain()
        refuseWaitingEvents()
        keepWaitingCalls()
        queue = []
        phase = .fallback
        effects.append(.fallback(reason))
        // The next launch tries again: an app that never got past its fallback could never be mended by an update to its data.
        if reason != .brainStopped { clearStarts() }
    }

    /// Closes with no brain: none starts just to be told.
    private mutating func leave() {
        forgetBrain()
        refuseWaitingEvents()
        keepWaitingCalls()
        queue = []
        phase = .closing
    }

    private mutating func brainStopped(_ now: Int64) {
        // Its last reply has come, or it never had one: either way it's no longer needed.
        guard !ended, loadedRevision != nil else { return }
        if lastedAMinute(now) { startedWell() }
        let closing = isClosing
        forgetBrain(stopped: true)
        if closing {
            leave()
        } else if unprovedStarts < Self.badStarts, platform == .web {
            refuseWaitingEvents()
        } else {
            showFallback(unprovedStarts >= Self.badStarts ? .badStarts : .brainStopped)
        }
    }
}

// MARK: What happens next

extension OuroAppDecisions {
    /// An errand that two brains stopped with waits for an update of the app.
    private func mayGive(_ entry: OuroAppErrand) -> Bool { entry.tries < 2 }

    /// After a bad start errands wait until this one has proved good, so an errand that stops the brain can't keep the app shut.
    private var nextErrand: Int? {
        loadedRevision == nil || unprovedStarts > 1 ? nil : inbox.firstIndex { !given.contains($0.id) && mayGive($0) }
    }

    private var phaseOfLock: Phase {
        switch lock {
        case .held: .running
        case .waiting: .waiting
        case .released: .background
        }
    }

    /// Sends the next message, starts a new brain, lets the lock go or stops, whichever is due. Nothing else decides those.
    private mutating func settle(_ now: Int64) {
        if !ended { phase = phaseOfLock }
        let running = jobs.filter { $0.state == .running || $0.state == .finishing }
        if phase == .fallback {
            if running.isEmpty { letGo() }
            return
        }
        if phase == .closing {
            guard running.isEmpty else { return }
            if loadedRevision != nil { effects.append(.dropBrain(generation: generation)) }
            startedWell()
            loadedRevision = nil
            phase = .stopped
            letGo()
            return
        }
        if lock == .held, takeover == .given, inForeground { takeover = nil }
        if lock == .held, inUsePage {
            // The app is back here, so its screen is too.
            inUsePage = false
            if let tree { effects.append(.draw(tree)) }
        }
        guard lock == .held, active == nil else { return }

        if loadedRevision == nil, inForeground || backWork || !queue.isEmpty || inbox.contains(where: mayGive) {
            // A new brain reads what was saved, so the old one's saves end first.
            guard !running.contains(where: { $0.state == .finishing }) else { return }
            guard var start = nextStart else { return }
            start.link = openedWith?.link
            generation += 1
            usedIDs = []
            loadedRevision = revision
            capabilities = start.capabilities
            nextStart = nil
            startedAt = now
            unprovedStarts += 1
            if platform == .phone { effects.append(.persistStarts(unprovedStarts)) }
            if !inForeground { backWork = true }
            // A start doesn't say where the app is, so a brain born in the back hears it next.
            if !inForeground, !queue.contains(where: { if case .life = $0.message.content { true } else { false } }) {
                queue.insert(.message(OuroAppMessage(now: now, .life(.background))), at: 0)
            }
            queue.insert(.message(OuroAppMessage(now: now, .start(start))), at: 0)
        }

        while true {
            if queue.isEmpty {
                if let index = nextErrand {
                    let entry = inbox[index]
                    given.insert(entry.id)
                    if platform == .phone {
                        counted.insert(entry.id)
                        count(index, 1)
                    }
                    queue.append(.message(OuroAppMessage(now: now, .errand(id: entry.id, entry.value))))
                } else {
                    // Nothing to say and nothing to wait for: an app in the back lets go.
                    if (inForeground && takeover != .asked) || running.contains(where: { $0.holdsLock || $0.state == .finishing }) { return }
                    startedWell()
                    // Errands that waited for this start to prove good can go now.
                    if nextErrand != nil { continue }
                    letGo()
                    phase = phaseOfLock
                    return
                }
            }
            let next = queue.removeFirst()
            // Its turn has come, and every reply before it has changed the screen by now.
            if case .event(_, let event, let drawn) = next, !eventCounts(event, drawn: drawn) {
                refuse(event)
                continue
            }
            send(next)
            return
        }
    }

    private mutating func send(_ next: Queued) {
        let message = next.message
        active = message
        activeCall = if case .call(let call) = next { call } else { nil }
        var isWork = activeCall != nil
        switch message.content {
        case .answer(let id, _):
            if let index = jobs.firstIndex(where: { $0.job.id == id && $0.generation == generation }) { jobs[index].state = .answerDelivered }
        case .wake, .errand: isWork = true
        default: break
        }
        if !inForeground, isWork { backWork = true }
        activeMilliseconds = 0
        if platform == .phone, let id = activeCall?.keepAs ?? (isStarting ? openedWith?.keepAs : nil), let index = inbox.firstIndex(where: { $0.id == id }) {
            // Its try is counted before it's given, as an errand's is.
            keptInFlight = id
            given.insert(id)
            counted.insert(id)
            count(index, 1)
        }
        effects.append(.send(message, generation: generation))
    }
}

// MARK: A reply

extension OuroAppDecisions {
    private mutating func take(_ raw: OuroAppReply, _ now: Int64) {
        guard let message = active else { return report("a reply with no message in flight") }
        guard raw.kind == .reply else {
            // Otherwise it isn't a reply, and a brain that sends none is stopped after ten seconds.
            if isStarting, raw.kind == .otherVersion { showFallback(.version) } else { report("not a reply") }
            return
        }
        if isStarting { openedWith = nil }
        active = nil
        activeCall = nil
        // Answering a link or a push is being done with it, wherever it's kept.
        let kept = keptInFlight
        keptInFlight = nil
        if case .answer(let id, _) = message.content, let index = jobs.firstIndex(where: { $0.job.id == id && $0.generation == generation }) {
            jobs[index].state = .ended
        }
        let closing = message.isClosing
        if closing { phase = .closing }
        let reply = raw.checked()
        reply.faults.forEach { report($0) }
        let (sound, jobLeftOut) = soundJobs(reply, now)

        // It answers with the newest state, so a wake still waiting from before is out of date.
        wakeAt = closing ? nil : reply.wakeAt
        queue.removeAll { $0.message.content == .wake }
        show(reply)
        for job in sound { ask(job, closing: closing, now) }
        for id in reply.cancel {
            if let index = jobs.firstIndex(where: { $0.job.id == id && $0.generation == generation }) { cancel(index, answerAt: now) }
        }
        finishErrands(reply.errandsDone, kept: kept, jobLeftOut: jobLeftOut)

        if closing {
            // Nobody is left to hear an answer.
            for index in jobs.indices where jobs[index].state == .running && !jobs[index].job.work.isSave
                && (!jobs[index].job.finish || jobs[index].job.work.opensPage) {
                cancel(index, answerAt: nil)
            }
            refuseWaitingEvents()
            keepWaitingCalls()
            queue = []
        }
    }

    /// The jobs that pass their check. One that fails is refused, because the brain may be waiting for it.
    private mutating func soundJobs(_ reply: OuroAppReply, _ now: Int64) -> (sound: [OuroAppJob], leftOut: Bool) {
        var sound: [OuroAppJob] = [], leftOut = false
        for asked in reply.asked {
            if let id = asked.id, usedIDs.contains(id) || jobs.contains(where: { $0.job.id == id && $0.generation == generation }) || sound.contains(where: { $0.id == id }) {
                report("job \(id) has had its answer promised already")
                leftOut = true
                continue
            }
            if let problem = asked.problem {
                report(problem)
                leftOut = true
                if let id = asked.id {
                    jobs.append(OpenJob(job: OuroAppJob(id: id, .app(kind: "", .null)), generation: generation, state: .ended, holdsLock: false))
                    answer(jobs.count - 1, .failed(.refused), now)
                }
            } else if case .job(let job) = asked {
                sound.append(job)
            }
        }
        return (sound, leftOut)
    }

    private mutating func show(_ reply: OuroAppReply) {
        let problems = reply.treeFault.map { [$0] } ?? reply.tree.map(rules.problems(in:)) ?? []
        guard problems.isEmpty else {
            // The last good screen stays, and so do its focus, its words and its back: these were about a screen nobody sees.
            return report(problems.joined(separator: "; "))
        }
        if let canBack = reply.canBack { self.canBack = canBack }
        if let new = reply.tree {
            // A field that comes back numbers its edits from the start again.
            let before = tree
            lastWords = lastWords.filter { !new.holds($0.key) || before?.holds($0.key) == true }
            tree = new
            // While the page for `storeInUse` is up, the screen waits for the lock.
            if !inUsePage { effects.append(.draw(new)) }
        }
        if let focus = reply.focus {
            if tree?.holds(focus) == true { effects.append(.focus(id: focus)) } else { report("focus \(focus) is not on the screen") }
        }
        if let words = reply.say { effects.append(.say(words)) }
    }

    private mutating func ask(_ job: OuroAppJob, closing: Bool, _ now: Int64) {
        let opensPage = job.work.opensPage, pageIsOpen = jobs.contains { $0.state == .running && $0.job.work.opensPage }
        jobs.append(OpenJob(job: job, generation: generation, state: .ended, holdsLock: job.work.isSave || backWork))
        let kind = job.work.kind
        let known = OuroAppJob.Work.kinds.contains(kind) || (kind.hasPrefix("App.") && capabilities.contains(kind))
        let refusal: OuroAppFailure? = !known ? .unsupported
            : opensPage && (!inForeground || inUsePage || pageIsOpen) ? .refused
            : job.work.isSave && lock != .held ? .locked
            : closing && !job.finish && !job.work.isSave ? .cancelled
            : nil
        if let refusal { return answer(jobs.count - 1, .failed(refusal), now) }
        jobs[jobs.count - 1].state = .running
        effects.append(.startJob(job, generation: generation))
    }

    private mutating func finishErrands(_ done: [String], kept: String?, jobLeftOut: Bool) {
        let saves = jobs.filter { $0.generation == generation && $0.job.work.isSave }
        let running = Set(saves.filter { $0.state == .running }.map(\.job.id))
        // The brain may say it's done while a save still runs, or before it has heard that one failed.
        let failed = jobLeftOut || queue.contains {
            guard case .answer(let id, .failed) = $0.message.content else { return false }
            return saves.contains { $0.job.id == id }
        }
        for id in (kept.map { [$0] } ?? []) + done {
            if (id != kept && !inbox.contains { $0.id == id }) || !given.contains(id) {
                report("no errand \(id) was given")
            } else if !failed {
                leaving.removeAll { $0.entry == id }
                leaving.append(Leaving(entry: id, saves: running, generation: generation, answered: id == kept))
            }
        }
        clearInbox()
    }
}

// MARK: Inputs

extension OuroAppDecisions.Input {
    var now: Int64 {
        switch self {
        case .open(let now, _, _, _, _), .openBusy(let now, _, _, _), .lockBusy(let now), .lockAcquired(let now, _, _), .event(let now, _, _),
             .reply(_, _, let now), .jobResult(_, _, _, let now), .jobTimeout(_, _, let now), .inboxArrived(_, let now), .brainFault(_, let now, _),
             .takeoverAsked(let now), .carryOn(let now), .back(let now), .timeUp(let now), .clock(let now, _, _): now
        case .message(let message, _): message.now
        }
    }

    var start: OuroAppMessage.Start? {
        switch self {
        case .open(_, let start, _, _, _), .openBusy(_, let start, _, _), .lockAcquired(_, _, let start), .brainFault(_, _, let start),
             .clock(_, _, let start): start
        default: nil
        }
    }

    /// Why the host can't take what the kit itself handed it. A reply and a job's result are checked where they're used.
    fileprivate var problem: String? {
        if let start {
            if let problem = OuroAppMessage(now: now, .start(start)).problem { return problem }
            let named = switch self {
            case .open(_, _, _, let keepAs, _): keepAs != nil
            case .openBusy(_, _, let errand, _): errand != nil
            default: true
            }
            return start.link != nil && !named ? "open: a link needs an id for the inbox" : nil
        }
        switch self {
        case .message(let message, let keepAs):
            if message.content == .device(.back) { return "message: back is an input of its own" }
            return message.problem ?? (message.isCall && keepAs == nil ? "keepAs: a link or a push needs an id for the inbox" : nil)
        case .event(let now, let event, _): return OuroAppMessage(now: now, .event(event)).problem
        default: return nil
        }
    }
}

extension OuroAppMessage {
    /// What a link or a push is in the inbox.
    func errand(id: String, tries: Int = 0) -> OuroAppErrand? {
        guard case .device(let change) = content, let value = change.value else { return nil }
        return OuroAppErrand(id: id, value: [change.name: value], tries: tries)
    }
}

extension ComposedNode {
    func holds(_ id: String) -> Bool { self.id == id || children.contains { $0.holds(id) } }
}
