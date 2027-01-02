import Foundation
import OuroA2UI
import Synchronization

/// Does what ``OuroAppDecisions`` says: the clock, the lock, the inbox, the jobs and the calls to the brain.
///
/// Everything runs on one queue. It never waits for the main thread, so the main thread may wait for it.
final class OuroAppEngine: @unchecked Sendable {
    typealias Brain = @Sendable (OuroAppMessage) async -> OuroAppReply

    enum Shown: Sendable {
        case draw(ComposedNode)
        case focus(String)
        case say(String)
        case refused(id: String)
        /// The brain has answered an event, and what that changed has been shown.
        case answered(id: String)
        case fallback(OuroAppFallback)
        case offerTakeover
    }

    /// Tests make these short.
    struct Pace: Sendable {
        /// Between two tries for a lock that another process has.
        var lockTry = Duration.milliseconds(250)
        /// How long to try before the page that says so.
        var lockBusy = Duration.seconds(1)
        /// How long to leave the lock to another host in which a person chose to carry on.
        var lockLeft = Duration.seconds(4)
        var tick = Duration.milliseconds(500)
        /// How long a start in front waits for a foldable's hinge. On an iPhone Duo simulator a view heard it 0.25 to 0.55 s after it appeared
        /// (9 launches, #1039).
        var hinge = Duration.seconds(2)
        /// How long a closing host may take.
        var giveUp = Duration.seconds(30)
    }

    private struct JobKey: Hashable {
        var id: String
        var generation: Int
    }

    private let queue = DispatchQueue(label: "OuroApp.host", qos: .userInitiated)
    private let brain: Brain
    private let brainThread = OuroAppBrainExecutor()
    private let store: OuroAppStore
    private let storage: OuroAppStorage
    private let inbox: OuroAppInbox
    private let runner: OuroAppJobRunner
    private let show: @Sendable (Shown) -> Void
    private let report: @Sendable (String) -> Void
    private let pace: Pace
    private let stay = OuroAppStay()

    // Only on `queue`.
    private let lock: OuroAppLock
    private var decisions: OuroAppDecisions
    private var device: OuroAppMessage.Device
    /// The system's time zone around a time, and its first day of the week. Nil leaves the device's as they were given.
    private let calendar: (@Sendable (Int64) -> (zone: OuroAppTimeZone, firstDayOfWeek: Int))?
    private var running: [JobKey: OuroAppRunningJob] = [:]
    private var call: Task<Void, Never>?
    private var isOpen = false
    /// What happened while the first try for the lock went on. It waits until the host has opened.
    private var opening: (link: String?, inBack: Bool, since: DispatchTime, early: [(OuroAppEngine) -> Void])?
    /// Whether a view can still say how the hinge is. Until it has, a start would say that a shut foldable is open.
    private var awaitsHinge: Bool
    private var lockSince: DispatchTime?
    private var saidLockIsBusy = false
    private var lockProblem: OuroAppFailure?
    /// Until then the lock is another host's to take.
    private var lockLeftUntil: DispatchTime?
    /// What is in `asks` and isn't news. The files stay until somebody gets the lock, so that every open host hears them.
    private var heard: Set<String> = []
    /// Inbox entries that aren't news.
    private var known: Set<String> = []
    /// Links and pushes written to the inbox before the host had opened. They're never written again, because another process may have
    /// counted a try or finished with one since.
    private var early: Set<String> = []
    /// Links and pushes that couldn't be written to the inbox, as on a full disk. The brain still gets them.
    private var unwritten: [String: OuroAppErrand] = [:]
    private var watches: [any DispatchSourceFileSystemObject] = []
    private var isTicking = false
    private var ticked = DispatchTime.now()
    private var wake: (at: Int64, timer: any DispatchSourceTimer)?
    /// A host that closes keeps itself until its last save has landed.
    private var untilClosed: OuroAppEngine?
    private var whenClosed: [@Sendable () -> Void] = []

    init(store: OuroAppStore, jobs: OuroAppJobs, rules: any OuroAppScreenRules, device: OuroAppMessage.Device,
         calendar: (@Sendable (Int64) -> (zone: OuroAppTimeZone, firstDayOfWeek: Int))? = nil, pace: Pace = Pace(),
         awaitsHinge: Bool = false, show: @escaping @Sendable (Shown) -> Void, report: @escaping @Sendable (String) -> Void, brain: @escaping Brain) {
        self.store = store
        self.brain = brain
        self.show = show
        self.report = report
        self.pace = pace
        self.device = device
        self.calendar = calendar
        self.awaitsHinge = awaitsHinge
        storage = OuroAppStorage(store)
        inbox = OuroAppInbox(store)
        runner = OuroAppJobRunner(jobs: jobs, storage: storage, report: report)
        lock = OuroAppLock(store)
        decisions = OuroAppDecisions(rules: rules)
    }

    deinit {
        running.values.forEach { $0.stop() }
        call?.cancel()
        watches.forEach { $0.cancel() }
        wake?.timer.cancel()
        stay.end()
        lock.release()
    }
}

// MARK: What happens to it

extension OuroAppEngine {
    /// In the back, it returns once the system has been asked for time.
    func open(link: String?, inBack: Bool) {
        queue.sync {
            if isOpen, inBack, !decisions.inForeground {
                // An errand left just before this shouldn't wait for the folder's own news, because the app may sleep first.
                askToStay()
                lookInInbox()
                if decisions.lock == .released { stay.end() }
            }
            guard !isOpen, opening == nil else { return }
            let waits = awaitsHinge && !inBack
            opening = (waits ? nil : link, inBack, .now(), [])
            if inBack { askToStay() }
            if waits {
                // The app can end during the wait, and a message of its own is on disk at once.
                if let link { message(OuroAppMessage(now: Self.now(), .device(.link(link)))) }
                queue.asyncAfter(deadline: .now() + pace.hinge.interval) { [weak self] in self?.stopAwaitingHinge() }
            }
            later { engine in
                engine.watch()
                engine.tryToOpen()
            }
        }
    }

    /// Gives the brain a push. It returns once the push is in the inbox and, in the back, the system has been asked for time, because
    /// the app can be ended or put to sleep right after this.
    func push(_ payload: OuroAppValue) {
        let now = Self.now()
        queue.sync {
            if opening?.inBack ?? (isOpen && !decisions.inForeground) { askToStay() }
            message(OuroAppMessage(now: now, .device(.push(payload))))
        }
    }

    /// Changes of the device go through `update`, and a push through `push`.
    func tell(_ change: OuroAppMessage.DeviceChange) {
        let now = Self.now()
        later { $0.message(OuroAppMessage(now: now, .device(change))) }
    }

    func send(_ event: OuroAppEvent, drawn: ComposedNode) {
        let now = Self.now()
        whenOpen { $0.step(.event(now: now, event, drawn: drawn)) }
    }

    /// What a view says of the hinge. Nil is nothing about the device: a view has no hinge as it moves from one screen to the other.
    func hingeIs(shut: Bool?) {
        if let shut { update { $0.foldedShut = shut } }
        later { $0.stopAwaitingHinge() }
    }

    private func stopAwaitingHinge() {
        guard awaitsHinge else { return }
        awaitsHinge = false
        guard opening?.inBack == false else { return }
        // The time to try for the lock starts here.
        opening?.since = .now()
        later { $0.tryToOpen() }
    }

    /// Keeps the device as it is now for the next start, and tells the brain what changed.
    func update(_ change: @escaping @Sendable (inout OuroAppMessage.Device) -> Void) {
        let now = Self.now()
        later { engine in
            var new = engine.device
            change(&new)
            let changes = engine.keep(new)
            // Until the host has opened there's nobody to tell, and its first start says it all.
            guard engine.opening == nil else { return }
            changes.forEach { engine.message(OuroAppMessage(now: now, .device($0))) }
        }
    }

    private func keep(_ new: OuroAppMessage.Device) -> [OuroAppMessage.DeviceChange] {
        let old = device
        device = new
        var changes: [OuroAppMessage.DeviceChange] = []
        if new.timeZone != old.timeZone { changes.append(.timeZone(new.timeZone)) }
        if new.firstDayOfWeek != old.firstDayOfWeek { changes.append(.firstDayOfWeek(new.firstDayOfWeek)) }
        if new.language != old.language { changes.append(.language(new.language)) }
        if new.isOnline != old.isOnline { changes.append(.online(new.isOnline)) }
        if new.textSize != old.textSize { changes.append(.textSize(new.textSize)) }
        if new.reducedMotion != old.reducedMotion { changes.append(.reducedMotion(new.reducedMotion)) }
        if new.foldedShut != old.foldedShut { changes.append(.foldedShut(new.foldedShut)) }
        return changes
    }

    /// The zone, its rules, the clock or the region may have changed.
    func lookAtCalendar() { whenOpen { $0.lookNow() } }

    private func lookNow() {
        keepCalendar()
        settle()
    }

    /// Every step looks, so a changed day or zone reaches the brain before whatever comes next: a phone that slept through a flight or a
    /// new year hears of it late, and a wake can come first. It doesn't settle: that could end the time a push has just asked the system for.
    private func keepCalendar() {
        guard calendar != nil, untilClosed == nil else { return }
        for change in keep(deviceNow()) { take(.message(OuroAppMessage(now: Self.now(), .device(change)), keepAs: nil)) }
    }

    private func deviceNow() -> OuroAppMessage.Device {
        guard let calendar else { return device }
        var now = device
        (now.timeZone, now.firstDayOfWeek) = calendar(Self.now())
        return now
    }

    func comeToFront() {
        let now = Self.now()
        whenOpen { engine in
            engine.stay.end()
            engine.lookNow()
            // The system says so at launch too.
            guard !engine.decisions.inForeground else { return }
            engine.message(OuroAppMessage(now: now, .life(.foreground)))
        }
    }

    /// Returns once the system has been asked for time, because the app can be put to sleep right after this.
    func goToBack() {
        let now = Self.now()
        queue.sync {
            guard isOpen || opening != nil else { return }
            askToStay()
            message(OuroAppMessage(now: now, .life(.background)))
            stopAwaitingHinge()
        }
    }

    func carryOn() {
        let now = Self.now()
        whenOpen { engine in
            engine.lockLeftUntil = nil
            engine.step(.carryOn(now: now))
        }
    }

    /// Lets go of the lock before it returns.
    func timeUp() {
        queue.sync {
            if opening != nil { openBusy() }
            step(.timeUp(now: Self.now()))
        }
    }

    /// Closes in good order: the brain gets a last word, and its saves land. The host stays in memory until then.
    func close(_ done: @escaping @Sendable () -> Void = {}) {
        queue.async { [self] in
            guard isOpen || opening != nil else { return done() }
            whenClosed.append(done)
            guard untilClosed == nil else { return finishClosing() }
            untilClosed = self
            giveUpLater()
            message(OuroAppMessage(now: Self.now(), .life(.closing)))
            stopAwaitingHinge()
        }
    }

    // MARK: Small steps

    private static func now() -> Int64 { Int64((Date().timeIntervalSince1970 * 1000).rounded(.down)) }

    private func later(_ work: @escaping @Sendable (OuroAppEngine) -> Void) {
        queue.async { [weak self] in if let self { work(self) } }
    }

    private func whenOpen(_ work: @escaping @Sendable (OuroAppEngine) -> Void) { later { $0.now(or: work) } }

    /// Does this now, or once the host has opened. A host that nobody opened does nothing.
    private func now(or work: @escaping (OuroAppEngine) -> Void) {
        if opening != nil { opening?.early.append(work) } else if isOpen { work(self) }
    }

    private func message(_ message: OuroAppMessage) {
        guard message.isCall else { return now(or: { $0.step(.message(message, keepAs: nil)) }) }
        let id = OuroAppInbox.newID()
        guard opening != nil, message.problem == nil, let entry = message.errand(id: id) else { return now(or: { $0.step(.message(message, keepAs: id)) }) }
        // Opening can take a while, and a crash could come first.
        write(entry, isNew: true)
        early.insert(id)
        now(or: { if $0.early.contains(id) { $0.step(.message(message, keepAs: id)) } })
    }

    private func write(_ entry: OuroAppErrand, isNew: Bool) {
        known.insert(entry.id)
        do throws(OuroAppFailure) {
            try inbox.put(entry)
            unwritten[entry.id] = nil
        } catch {
            if isNew || unwritten[entry.id] != nil { unwritten[entry.id] = entry }
            report("the inbox: \(isNew ? "append" : "count"): \(error.rawValue)")
        }
    }

    /// The disk may have room by now, and this may be the last chance.
    private func writeAgain() {
        for entry in unwritten.values where (try? inbox.put(entry)) != nil { unwritten[entry.id] = nil }
    }

    private func start() -> OuroAppMessage.Start {
        OuroAppMessage.Start(capabilities: runner.jobs.capabilities, seed: OuroAppJobRunner.randomBytes(32), device: deviceNow())
    }

    /// Every job has a limit of its own, so a host never leaves one behind.
    private func giveUpLater() {
        queue.asyncAfter(deadline: .now() + pace.giveUp.interval) { [weak self] in
            guard let self, untilClosed != nil else { return }
            if running.isEmpty { finishClosing(now: true) } else { giveUpLater() }
        }
    }

    private func finishClosing(now giveUp: Bool = false) {
        guard untilClosed != nil else { return }
        guard giveUp || decisions.phase == .stopped || (decisions.phase == .fallback && decisions.lock == .released) else { return }
        lockSince = nil
        // Whoever waits for this may take the store next, so nothing here may touch it again.
        isOpen = false
        opening = nil
        writeAgain()
        lock.release()
        stay.end()
        whenClosed.forEach { $0() }
        whenClosed = []
        // The last of it may go with this, so it's the last thing here.
        queue.async { [self] in untilClosed = nil }
    }
}

// MARK: One step

extension OuroAppEngine {
    private func step(_ input: OuroAppDecisions.Input) {
        guard isOpen else { return }
        keepCalendar()
        take(input)
        settle()
    }

    private func take(_ input: OuroAppDecisions.Input) {
        let before = decisions.active
        for effect in decisions.step(input) { perform(effect) }
        if case .event(let event) = before?.content, decisions.active != before { show(.answered(id: event.id)) }
    }

    private func settle() {
        if !lock.isHeld { writeAgain() }
        if decisions.lock == .released { stay.end() }
        keepTime()
        finishClosing()
    }

    private func perform(_ effect: OuroAppDecisions.Effect) {
        switch effect {
        case .lock(.acquire), .lock(.wait):
            guard !lock.isHeld else { return }
            let since = DispatchTime.now()
            lockSince = since
            // The page is up already when the app opened and found the lock taken.
            saidLockIsBusy = effect == .lock(.wait)
            later { if $0.lockSince == since { $0.tryLock() } }
        case .lock(.release):
            lockSince = nil
            writeAgain()
            lock.release()
        case .inbox(.delete, let entry):
            unwritten[entry.id] = nil
            attempt("the inbox: delete") { () throws(OuroAppFailure) in try inbox.delete(entry) }
        case .inbox(.count, let entry): write(entry, isNew: false)
        case .inbox(.append, let entry): if early.remove(entry.id) == nil { write(entry, isNew: true) }
        case .send(let message, let generation): send(message, generation)
        case .draw(let tree): show(.draw(tree))
        case .focus(let id): show(.focus(id))
        case .say(let words): show(.say(words))
        case .refuseEvent(let id, _): show(.refused(id: id))
        case .startJob(let job, let generation): startJob(job, JobKey(id: job.id, generation: generation))
        case .cancelJob(let id, let generation): running.removeValue(forKey: JobKey(id: id, generation: generation))?.stop()
        case .fallback(let reason): show(.fallback(reason))
        case .offerTakeover: show(.offerTakeover)
        case .askTakeover:
            let name = UUID().uuidString
            heard.insert(name)
            attempt("asking for the store") { () throws(OuroAppFailure) in
                try OuroAppFiles.replace(asks.appending(path: name), with: Data(), by: store.hostFolder.appending(path: "arriving"))
            }
        // Apple's systems have no back outside an app's own screen.
        case .backGoesTo, .platformBack: break
        case .dropBrain: call?.cancel()
        case .persistStarts(let count):
            attempt("the count of starts") { () throws(OuroAppFailure) in try storage.setUnprovedStarts(count) }
        case .report(let words): report(words)
        }
    }

    private func attempt(_ what: String, _ work: () throws(OuroAppFailure) -> Void) {
        do throws(OuroAppFailure) { try work() } catch { report("\(what): \(error.rawValue)") }
    }

    /// Each call waits for the one before it, so a brain that was dropped in the middle of one never meets the next.
    private func send(_ message: OuroAppMessage, _ generation: Int) {
        ticked = .now()
        let before = call
        call = Task.detached(executorPreference: brainThread) { [brain, weak self] in
            await before?.value
            let reply = await brain(message)
            self?.later { $0.step(.reply(reply, generation: generation, now: Self.now())) }
        }
    }

    private func startJob(_ job: OuroAppJob, _ key: JobKey) {
        running[key] = runner.start(job.work) { [weak self] answer in
            self?.later { engine in
                guard engine.running.removeValue(forKey: key) != nil else { return }
                engine.step(.jobResult(id: key.id, generation: key.generation, answer, now: Self.now()))
            }
        }
        queue.asyncAfter(deadline: .now() + runner.jobs.limit(for: job.work).interval) { [weak self] in
            // One that changed the store just before this is about to say so.
            guard let self, let late = running[key], late.stop() else { return }
            running[key] = nil
            step(.jobTimeout(id: key.id, generation: key.generation, now: Self.now()))
        }
    }
}

// MARK: The clock

extension OuroAppEngine {
    private func keepTime() {
        if decisions.active != nil {
            guard !isTicking else { return }
            isTicking = true
            queue.asyncAfter(deadline: .now() + pace.tick.interval) { [weak self] in
                guard let self else { return }
                isTicking = false
                if decisions.active != nil { tick() }
            }
            return
        }
        // The minute can only be marked with the lock, so without it there's nothing to wake for.
        let proved = decisions.lock == .held ? decisions.startedAt.map { $0.addingReportingOverflow(OuroAppDecisions.goodStart).partialValue } : nil
        guard let at = [decisions.wakeAt, proved].compactMap({ $0 }).min() else {
            wake?.timer.cancel()
            wake = nil
            return
        }
        guard wake?.at != at else { return }
        wake?.timer.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        // Never longer than a day: a wait that's too long to count is looked at again.
        let wait = min(max(Double(at) - Double(Self.now()), 0), 86_400_000)
        timer.schedule(wallDeadline: .now() + wait / 1000)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            wake = nil
            tick()
        }
        wake = (at, timer)
        timer.resume()
    }

    /// Only running time counts, so a gap while the app slept counts as one tick at most twice over.
    private func tick() {
        let time = DispatchTime.now()
        let gap = Double(time.uptimeNanoseconds - min(ticked.uptimeNanoseconds, time.uptimeNanoseconds)) / 1_000_000
        ticked = time
        step(.clock(now: Self.now(), ran: Int64(min(gap, pace.tick.interval * 2000)), start: start()))
    }
}

// MARK: The lock

extension OuroAppEngine {
    private var asks: URL { store.hostFolder.appending(path: "asks", directoryHint: .isDirectory) }

    /// A host in the back asks the system for time before it takes the lock, because iOS ends an app that sleeps with one.
    private func askToStay() { stay.begin { [weak self] in self?.timeUp() } }

    /// The store as it is now, if the lock is free.
    private func takeLock() -> OuroAppDecisions.Store? {
        var problem: OuroAppFailure?
        switch lock.take() {
        case .taken: break
        case .failed(let failure): problem = failure
        case .got:
            do throws(OuroAppFailure) {
                var read = try storage.read()
                known.formUnion(read.inbox.map(\.id))
                read.inbox += unwritten.values.filter { entry in !read.inbox.contains { $0.id == entry.id } }.sorted { $0.id < $1.id }
                for ask in (try? FileManager.default.contentsOfDirectory(at: asks, includingPropertiesForKeys: nil)) ?? [] { unlink(ask.path) }
                lockProblem = nil
                return read
            } catch {
                lock.release()
                problem = error
            }
        }
        if let problem, problem != lockProblem { report("the store can't be opened: \(problem.rawValue)") }
        lockProblem = problem
        return nil
    }

    private func tryToOpen() {
        guard let opening, opening.inBack || !awaitsHinge else { return }
        if opening.inBack { askToStay() }
        if !isLeftToAnother(), var read = takeLock() {
            let link = opening.link
            // These come next, as the links and pushes they are. One that another process has tried is an errand now, or gone.
            early.formIntersection(read.inbox.filter { $0.tries == 0 }.map(\.id))
            read.inbox.removeAll { early.contains($0.id) }
            isOpen = true
            device = deviceNow()
            self.opening = nil
            step(.open(now: Self.now(), start: started(link), store: read, keepAs: link.map { _ in OuroAppInbox.newID() }, inBack: opening.inBack))
            opening.early.forEach { $0(self) }
        } else if DispatchTime.now() >= opening.since + pace.lockBusy.interval {
            openBusy()
        } else {
            queue.asyncAfter(deadline: .now() + min(pace.lockTry, pace.lockBusy).interval) { [weak self] in self?.tryToOpen() }
        }
    }

    /// Whether somebody chose to carry on in another host a moment ago. A request left by a process that died soon stops counting.
    private func isLeftToAnother() -> Bool {
        let left = (try? FileManager.default.contentsOfDirectory(at: asks, includingPropertiesForKeys: nil)) ?? []
        return left.contains { ask in
            guard let made = try? FileManager.default.attributesOfItem(atPath: ask.path)[.modificationDate] as? Date else { return false }
            return (0 ..< pace.lockLeft.interval).contains(Date().timeIntervalSince(made))
        }
    }

    private func openBusy() {
        guard let opening else { return }
        isOpen = true
        device = deviceNow()
        self.opening = nil
        let errand = opening.link.map { OuroAppErrand(id: OuroAppInbox.newID(), value: ["link": .string($0)]) }
        step(.openBusy(now: Self.now(), start: started(opening.link), errand: errand, inBack: opening.inBack))
        opening.early.forEach { $0(self) }
        lookAtAsks()
    }

    private func started(_ link: String?) -> OuroAppMessage.Start {
        var start = start()
        start.link = link
        return start
    }

    private func tryLock() {
        guard let since = lockSince, decisions.lock == .waiting else { return }
        if !decisions.inForeground { askToStay() }
        lookAtAsks()
        if lockLeftUntil.map({ $0 <= .now() }) ?? true, let read = takeLock() {
            lockSince = nil
            step(.lockAcquired(now: Self.now(), store: read, start: start()))
            return
        }
        // Another copy of the app has the store now, and this one's shared code was told to save before it let go. A job that needs no
        // store may still be running.
        if untilClosed != nil, running.isEmpty, DispatchTime.now() >= since + pace.lockBusy.interval { return finishClosing(now: true) }
        if untilClosed == nil, !saidLockIsBusy, DispatchTime.now() >= since + pace.lockBusy.interval {
            saidLockIsBusy = true
            step(.lockBusy(now: Self.now()))
        }
        queue.asyncAfter(deadline: .now() + pace.lockTry.interval) { [weak self] in
            // A newer request has its own tries.
            if let self, lockSince == since { tryLock() }
        }
    }

    // MARK: What other processes leave

    private func watch() {
        watch(inbox.folder) { $0.lookInInbox() }
        watch(asks) { $0.lookAtAsks() }
    }

    private func watch(_ folder: URL, _ changed: @escaping @Sendable (OuroAppEngine) -> Void) {
        do throws(OuroAppFailure) { try OuroAppFiles.makeFolder(folder) } catch { return report("\(folder.lastPathComponent) can't be watched: \(error.rawValue)") }
        let file = Darwin.open(folder.path, O_EVTONLY | O_CLOEXEC)
        guard file >= 0 else { return report("\(folder.lastPathComponent) can't be watched") }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: file, eventMask: .write, queue: queue)
        source.setEventHandler { [weak self] in if let self { changed(self) } }
        source.setCancelHandler { Darwin.close(file) }
        source.resume()
        watches.append(source)
    }

    private func lookInInbox() {
        // Opening reads it all.
        guard isOpen, let entries = try? inbox.all() else { return }
        let news = entries.filter { !known.contains($0.id) }
        // One this host still has to write isn't news when it lands.
        known = Set(entries.map(\.id)).union(unwritten.keys)
        for entry in news { step(.inboxArrived(entry, now: Self.now())) }
    }

    private func lookAtAsks() {
        guard isOpen, let left = try? FileManager.default.contentsOfDirectory(atPath: asks.path) else { return }
        let isNews = !heard.isSuperset(of: left)
        heard = Set(left)
        guard isNews else { return }
        lockLeftUntil = .now() + pace.lockLeft.interval
        let since = lockSince, said = saidLockIsBusy, wasAsked = decisions.takeoverAskedAt != nil
        step(.takeoverAsked(now: Self.now()))
        // A request that was taken back and made again still counts from when the wait began.
        if let since, lockSince != nil { (lockSince, saidLockIsBusy) = (since, said) }
        if !wasAsked { letGoInTime() }
    }

    /// Two seconds after another host asked, by the clock the decisions read, this one has let go.
    private func letGoInTime() {
        guard let asked = decisions.takeoverAskedAt else { return }
        let left = min(max(asked + OuroAppDecisions.takeoverTimeout - Self.now(), 1), OuroAppDecisions.takeoverTimeout)
        queue.asyncAfter(deadline: .now() + Double(left) / 1000) { [weak self] in
            guard let self, decisions.takeoverAskedAt == asked else { return }
            tick()
            letGoInTime()
        }
    }
}

// MARK: Threads and time

/// The brain's own thread, so one that hangs takes none of the threads the rest of the app shares.
final class OuroAppBrainExecutor: TaskExecutor {
    private let queue = DispatchQueue(label: "OuroApp.brain", qos: .userInitiated)

    func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        queue.async { job.runSynchronously(on: self.asUnownedTaskExecutor()) }
    }
}

/// Asks the system to keep the app awake while it has the lock in the back. It works in an extension too.
final class OuroAppStay: Sendable {
    private let done = Mutex<DispatchSemaphore?>(nil)

    func begin(timeUp: @escaping @Sendable () -> Void) {
        #if !os(macOS)
        let new = done.withLock { done -> DispatchSemaphore? in
            guard done == nil else { return nil }
            done = DispatchSemaphore(value: 0)
            return done
        }
        guard let new else { return }
        ProcessInfo.processInfo.performExpiringActivity(withReason: "An app's shared code is finishing its work") { [weak self] expired in
            // The system calls this again, on another thread, when the time runs out.
            guard expired else { return new.wait() }
            timeUp()
            self?.end(only: new)
        }
        #endif
    }

    /// One that has run out never ends the next, which may have begun meanwhile.
    func end(only: DispatchSemaphore? = nil) {
        only?.signal()
        done.withLock { done in
            guard only == nil || only === done else { return }
            done?.signal()
            done = nil
        }
    }
}

extension Duration {
    var interval: Double { Double(components.seconds) + Double(components.attoseconds) / 1e18 }
}
