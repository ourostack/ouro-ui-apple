import Foundation
import Network
import Observation
import OSLog
import OuroA2UI
import OuroHX
import SwiftUI
import Synchronization
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Runs an app's shared code: tells it what happened, keeps the screen it gives back, and does the jobs it asks for.
///
/// Make one for the whole app, and show it with ``OuroApp``. It is a preview, and can change until an app has shipped with it on iPhone,
/// Android and the web.
///
/// ```swift
/// static let host = makeHost()
///
/// static func makeHost() -> OuroAppHost {
///     let brain = ListBrain()
///     return OuroAppHost(store: store, rules: rules) { await brain.reply(to: $0) }
/// }
/// ```
///
/// The function gets one message at a time, away from the main thread. An ``OuroAppMessage/Content/start(_:)`` can come more than once:
/// read what was saved again then, and keep only what a person did that isn't saved yet.
@MainActor @Observable
public final class OuroAppHost {
    private(set) var tree: ComposedNode?
    /// Why the app's own page is up instead of the screen.
    private(set) var fallback: OuroAppFallback?
    /// Whether that page can offer to carry on here.
    private(set) var canCarryOn = false
    /// Where the shared code last asked focus to go.
    private(set) var focus: OuroAppFocus?
    private(set) var refusals: [String: Int] = [:]

    private let engine: OuroAppEngine
    private let watching: OuroAppWatching
    private var isOpen = false
    /// Whether a view can still say how the hinge is. Until it has, a start would say that a shut foldable is open.
    @ObservationIgnored var awaitsHinge = OuroHingeReading.isExpected
    @ObservationIgnored private var waitingForHinge: [@MainActor (OuroAppHost) -> Void] = []

    /// - Parameters:
    ///   - rules: What may be on the screen. The parts that draw it answer for it.
    ///   - report: Takes what went wrong, in words for the app's error report. It's logged as well.
    ///   - brain: The app's shared code.
    public init(store: OuroAppStore, jobs: OuroAppJobs = OuroAppJobs(), rules: any OuroAppScreenRules,
                report: @escaping @Sendable (String) -> Void = { _ in }, brain: @escaping @Sendable (OuroAppMessage) async -> OuroAppReply) {
        let relay = OuroAppRelay()
        let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "OuroApp", category: "OuroApp")
        engine = OuroAppEngine(store: store, jobs: jobs, rules: rules, device: Self.deviceNow(), calendar: OuroAppWatching.calendar, show: { shown in
            // The main queue keeps their order.
            DispatchQueue.main.async { MainActor.assumeIsolated { relay.host?.take(shown) } }
        }, report: { words in
            logger.error("\(words, privacy: .private)")
            report(words)
        }, brain: brain)
        watching = OuroAppWatching(engine)
        relay.host = self
    }

    // The engine closes in good order and keeps itself until its last save has landed. Until then it still has to hear that the app
    // goes to the background or ends.
    deinit { engine.close { [watching] in _ = watching } }

    /// Opens the host where no screen shows, as for work the system wakes the app for. Leave that work with ``OuroAppStore/leaveErrand(_:)``
    /// first. In the background it returns once the system has been asked for time.
    ///
    /// ``OuroApp`` opens it when it appears. A host that is open already only looks for errands.
    /// - Parameter inBackground: The system opened the app in the background.
    public func open(inBackground: Bool = false) { start(link: nil, inBackground: inBackground) }

    private func start(link: URL?, inBackground: Bool) {
        isOpen = true
        engine.open(link: link?.absoluteString, inBack: inBackground)
    }

    /// Gives the shared code a link. ``OuroApp`` passes on the ones SwiftUI hands it.
    public func open(_ link: URL) {
        guard isOpen else { return start(link: link, inBackground: false) }
        engine.tell(.link(link.absoluteString))
    }

    /// Gives the shared code a push, and opens the host if nothing has.
    ///
    /// It comes as a ``OuroAppMessage/DeviceChange/push(_:)``. It's on disk when this returns, unless `report` says it couldn't be
    /// written, and goes once the shared code has answered it and the saves running by then have landed. Otherwise it comes again as an
    /// ``OuroAppMessage/Content/errand(id:_:)``. For a push that must arrive, call ``OuroAppStore/leaveErrand(_:)`` instead: that one stays
    /// until the shared code says it's done.
    public func push(_ payload: OuroAppValue) {
        open(inBackground: true)
        engine.push(payload)
    }

    /// `drawn` is the tree the part was drawn from.
    func send(_ event: OuroAppEvent, drawn: ComposedNode) { engine.send(event, drawn: drawn) }

    func carryOn() { engine.carryOn() }

    /// Closes in good order, and returns once its last save has landed.
    func close() async {
        await withCheckedContinuation { done in engine.close { done.resume() } }
    }

    func appeared() {
        // In the back the system must be asked for time at once, and a shut foldable can be told of later.
        guard !Self.isInBackground else { return open(inBackground: true) }
        onceHingeIsKnown { host in
            // The app may have left the front since.
            guard !Self.isInBackground else { return host.open(inBackground: true) }
            host.open()
            host.engine.comeToFront()
        }
    }

    // SwiftUI's scene phase says "background" in a window that isn't a SwiftUI scene's.
    private static var isInBackground: Bool {
        #if canImport(UIKit)
        UIApplication.shared.applicationState == .background
        #else
        false
        #endif
    }

    /// Does this when a view has said how the hinge is, and at once on a phone that doesn't fold. On an iPhone Duo simulator a view heard it
    /// 0.25 to 0.55 s after it appeared (9 launches, #1039), so this waits 2 s at most.
    func onceHingeIsKnown(_ work: @escaping @MainActor (OuroAppHost) -> Void) {
        guard awaitsHinge, !isOpen else { return work(self) }
        waitingForHinge.append(work)
        guard waitingForHinge.count == 1 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(2)) { [weak self] in
            MainActor.assumeIsolated { self?.stopAwaitingHinge() }
        }
    }

    func hingeIs(_ hinge: OuroHinge) {
        // A view has no hinge as it moves from one screen to the other. That says nothing about the device.
        if hinge != .none { engine.update { $0.foldedShut = hinge == .closed } }
        stopAwaitingHinge()
    }

    private func stopAwaitingHinge() {
        awaitsHinge = false
        let waiting = waitingForHinge
        waitingForHinge = []
        waiting.forEach { $0(self) }
    }

    func update(textSize: Double, reducedMotion: Bool) {
        engine.update {
            $0.textSize = textSize
            $0.reducedMotion = reducedMotion
        }
    }

    private func take(_ shown: OuroAppEngine.Shown) {
        switch shown {
        case .draw(let tree):
            self.tree = tree
            fallback = nil
            canCarryOn = false
            refusals = refusals.filter { tree.holds($0.key) }
        case .focus(let id): focus = OuroAppFocus(id: id, turn: (focus?.turn ?? 0) + 1)
        case .say(let words): AccessibilityNotification.Announcement(words).post()
        case .refused(let id): refusals[id, default: 0] += 1
        case .fallback(let reason):
            fallback = reason
            canCarryOn = false
        case .offerTakeover: canCarryOn = true
        }
    }

    private static func deviceNow() -> OuroAppMessage.Device {
        let (zone, firstDayOfWeek) = OuroAppWatching.calendar(around: Int64(Date().timeIntervalSince1970 * 1000))
        return OuroAppMessage.Device(timeZone: zone, firstDayOfWeek: firstDayOfWeek, language: OuroAppWatching.language, isOnline: true,
                                     textSize: 1, reducedMotion: false)
    }
}

/// Where focus should go. Asking for the same part again is a new turn.
public struct OuroAppFocus: Sendable, Equatable {
    public var id: String
    public var turn: Int
}

@MainActor
private final class OuroAppRelay {
    weak var host: OuroAppHost?
}

/// Tells the engine what the system says about the app and the device. It stops when the host goes.
final class OuroAppWatching: Sendable {
    private let tokens = Mutex<[OuroAppToken]>([])
    private let network = NWPathMonitor()

    static var language: String { Locale.preferredLanguages.first ?? "en" }

    @Sendable static func calendar(around now: Int64) -> (zone: OuroAppTimeZone, firstDayOfWeek: Int) {
        (OuroAppTimeZone(.current, around: now), firstDayOfWeek(of: .current))
    }

    /// Apple counts from Sunday, which is 1. Core counts from Monday.
    static func firstDayOfWeek(of calendar: Calendar) -> Int { (calendar.firstWeekday + 5) % 7 + 1 }

    init(_ engine: OuroAppEngine) {
        func on(_ name: Notification.Name, _ work: @escaping @Sendable (OuroAppEngine) -> Void) {
            let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak engine] _ in
                if let engine { work(engine) }
            }
            let kept = OuroAppToken(token)
            tokens.withLock { $0.append(kept) }
        }
        on(.NSSystemTimeZoneDidChange) { $0.lookAtCalendar() }
        on(.NSSystemClockDidChange) { $0.lookAtCalendar() }
        on(NSLocale.currentLocaleDidChangeNotification) {
            $0.lookAtCalendar()
            $0.update { $0.language = OuroAppWatching.language }
        }
        #if canImport(UIKit)
        on(UIApplication.didEnterBackgroundNotification) { $0.goToBack() }
        on(UIApplication.willEnterForegroundNotification) { $0.comeToFront() }
        on(UIApplication.willTerminateNotification, Self.lastWord)
        #elseif canImport(AppKit)
        on(NSApplication.didBecomeActiveNotification) { $0.comeToFront() }
        on(NSApplication.willTerminateNotification, Self.lastWord)
        #endif
        network.pathUpdateHandler = { [weak engine] path in
            let isOnline = path.status == .satisfied
            engine?.update { $0.isOnline = isOnline }
        }
        network.start(queue: DispatchQueue(label: "OuroApp.network"))
    }

    deinit {
        network.cancel()
        tokens.withLock { $0.removeAll() }
    }

    /// The process ends when this returns, so it waits for the last save, but not for long.
    @Sendable private static func lastWord(_ engine: OuroAppEngine) {
        let done = DispatchSemaphore(value: 0)
        engine.close { done.signal() }
        _ = done.wait(timeout: .now() + 3)
    }
}

/// An observer that ends when it's let go of.
private final class OuroAppToken: NSObject, @unchecked Sendable {
    private let token: any NSObjectProtocol
    init(_ token: any NSObjectProtocol) { self.token = token }
    deinit { NotificationCenter.default.removeObserver(token) }
}
