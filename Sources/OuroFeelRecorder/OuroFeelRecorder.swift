#if canImport(UIKit) && !os(watchOS)
public import Foundation
import OuroFeelCore
import QuartzCore
import UIKit

/// Ouro Feel's recorder inside the app: it films what the app draws, one sample per display frame, on the app's own
/// display clock. A UI test cannot film a transition itself, because XCUITest makes the test wait until the app is idle
/// after every tap, and by then the push or the sheet has landed. The recorder runs in the app, where nothing waits:
/// the test starts it with a Darwin notification, taps, stops it, and reads the film it wrote
/// (`OuroFeel.recordedFilm(_:timeout:during:)` on the test side).
///
/// Each sample is every accessibility element the test asked for (by identifier or label), at the place it is drawn
/// in that frame: its accessibility frame mapped from where its view is laid out to where the view's presentation
/// layer draws it (an animating push or sheet moves and scales the layer, not the view), and left out while a layer
/// above it is hidden or transparent. That covers UIKit-level motion: pushes, sheets, zooms, `UIView` animations.
/// Effects SwiftUI applies inside its hosting view (`.offset`, `.scaleEffect`, `.opacity`) show only as far as SwiftUI
/// moves the element's accessibility frame, so judge those with an identifier on the moving view itself.
///
/// Call ``installIfRequested(environment:)`` once at launch. It does nothing unless the UI test launched the app with
/// ``directoryVariable`` set, so a shipped app never records.
@MainActor
public enum OuroFeelRecorder {
    /// The names the test and the app share (``FeelRecording``).
    public static let directoryVariable = FeelRecording.directoryVariable

    static var recorder: Recorder?
    static let installedMarker = "OURO_FEEL_RECORDER_INSTALLED"

    /// Starts listening for the test's start and stop, if the test asked for a recorder.
    public static func installIfRequested(environment: [String: String] = ProcessInfo.processInfo.environment) {
        // One recorder per process: an app that links the recorder and also has the injectable one loaded carries two
        // copies of this type, each with its own `recorder`, so the marker lives in the process's environment.
        guard recorder == nil, getenv(installedMarker) == nil, let path = environment[directoryVariable], !path.isEmpty else { return }
        setenv(installedMarker, "1", 1)
        recorder = Recorder(directory: URL(fileURLWithPath: path, isDirectory: true))
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterAddObserver(center, nil, recorderStarted, FeelRecording.startNotification as CFString, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(center, nil, recorderStopped, FeelRecording.stopNotification as CFString, nil, .deliverImmediately)
    }
}

/// Called when the injectable recorder library is loaded into an app (`OuroFeelRecorderInjectable`, see
/// `OuroFeel.injectedRecorderEnvironment`): installs the recorder on the main queue once the app is running.
@_cdecl("ouro_feel_recorder_install_when_launched")
public func ouroFeelRecorderInstallWhenLaunched() {
    DispatchQueue.main.async { MainActor.assumeIsolated { OuroFeelRecorder.installIfRequested() } }
}

// Not main-actor code: Darwin notifications may arrive on any thread, so the callbacks hop to the main queue themselves.
private let recorderStarted: CFNotificationCallback = { _, _, _, _, _ in
    DispatchQueue.main.async { MainActor.assumeIsolated { OuroFeelRecorder.recorder?.begin() } }
}
private let recorderStopped: CFNotificationCallback = { _, _, _, _, _ in
    DispatchQueue.main.async { MainActor.assumeIsolated { OuroFeelRecorder.recorder?.end() } }
}

@MainActor
final class Recorder: NSObject {
    let directory: URL
    /// The longest film, in seconds, so a test that never says stop cannot fill the disk. A film cut here is marked
    /// stalled at its last frame, so no check passes on what came after.
    let cap: CFTimeInterval = 20
    private var link: CADisplayLink?
    private var wanted: Set<String> = []
    private var copies = false
    private var interruption: Interruption?
    private var id = ""
    private var probe: [String] = []
    private var frames: [FeelFrame] = []
    private var start: CFTimeInterval?

    init(directory: URL) {
        self.directory = directory
    }

    func begin() {
        link?.invalidate()
        frames = []
        start = nil
        stopAt = nil
        stillSince = nil
        // No readable request, no film: recording every element every frame would slow the app it films.
        guard let request = (try? Data(contentsOf: directory.appendingPathComponent(FeelRecording.requestFile)))
            .flatMap({ try? JSONDecoder().decode(FeelRecording.Request.self, from: $0) }) else { return }
        id = request.id
        wanted = Set(request.keys)
        copies = request.copies
        interruption = request.interruptedBy.flatMap { by in request.keys.first.map { Interruption(key: $0, by: by) } }
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        try? Data().write(to: directory.appendingPathComponent(FeelRecording.recordingFile(id)))
    }

    /// How long everything filmed must hold still after the test says stop before the film ends: a tap can return
    /// to the test while its transition is still moving, so the film waits for the page to come to rest.
    let restAfterStop: CFTimeInterval = 0.5
    private var stopAt: CFTimeInterval?
    private var stillSince: CFTimeInterval?

    /// Ends the film once what it watches has held still for ``restAfterStop`` (or the cap is reached).
    func end() {
        guard let link else { return }
        stopAt = link.timestamp
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        let t0 = start ?? now
        start = t0
        if interruption != nil { return interrupt(at: now - t0, link) }
        let seen = sample()
        if !Self.holdsStill(from: frames.last?.seen, to: seen) { stillSince = now }
        frames.append(FeelFrame(t: now - t0, seen: seen))
        if now - t0 >= cap {
            finish(stalledAt: now - t0)
        } else if let stopAt, now - max(stopAt, stillSince ?? t0) >= restAfterStop || now - stopAt >= tailAfterStop {
            // At rest, or something watched never rests (a spinner, a ticking label): the film ends unstalled, and a
            // check on an element still moving says so.
            finish()
        }
    }

    /// The longest a film runs on after the test says stop.
    let tailAfterStop: CFTimeInterval = 3

    /// The same elements, none moved more than the half point the checks allow.
    static func holdsStill(from a: [FeelSeen]?, to b: [FeelSeen]) -> Bool {
        guard let a, a.count == b.count else { return false }
        return zip(a, b).allSatisfy { $0.key == $1.key && FeelFilm.distance($0.frame, $1.frame) <= 0.5 }
    }

    /// ``tick(_:)`` for a movement the recorder interrupts. The film holds the layer that draws the element, since SwiftUI
    /// stretches the accessibility frame of what moves and drops it as soon as something starts to leave.
    private func interrupt(at t: Double, _ link: CADisplayLink) {
        guard var interruption else { return }
        let late = CACurrentMediaTime() - link.targetTimestamp
        let named = element(named: interruption.key), at = named.flatMap { drawn($0) }
        probe.append("\(String(format: "%.3f late %.4f", t, late)) found \(named != nil) \(at.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" } ?? "undrawn") pressed \(interruption.pressedAt != nil) \(interruption.told)")
        opacities = [:]
        // A frame the main thread reached late shows where the movement is now, not at this frame's time: leave it out.
        if CACurrentMediaTime() - link.targetTimestamp < 0.01 {
            if interruption.layer == nil, let element = element(named: interruption.key), let place = drawn(element) {
                for window in windows { interruption.watch(window.layer, in: place.insetBy(dx: -1, dy: -1), of: window) }
            }
            interruption.sample(at: t, shown: { self.opacity(of: $0).map { $0 >= 0.02 } ?? false })
            if interruption.layer != nil, interruption.pressedAt == nil, press(interruption.by) { interruption.pressedAt = t }
        }
        self.interruption = interruption
        let still = t - (interruption.lastMoved ?? 0) >= restAfterStop
        let waited = stopAt.map { link.timestamp - $0 } ?? 0
        guard t >= cap || waited >= tailAfterStop || waited >= restAfterStop && still && interruption.pressedAt != nil else { return }
        // Never interrupted: press it now, which puts back what a toggle left open, so the test can try again.
        if interruption.pressedAt == nil { _ = press(interruption.by) }
        frames = interruption.film
        finish(stalledAt: t >= cap ? t : nil)
    }

    /// Presses a control as VoiceOver does. UIKit leaves a plain control to a synthesized touch, so it is sent its action.
    private func press(_ name: String) -> Bool {
        guard let control = element(named: name) else { return false }
        if control.accessibilityActivate() { return true }
        guard let control = control as? UIControl, control.isEnabled else { return false }
        control.sendActions(for: .touchUpInside)
        return true
    }

    /// The last element with this identifier, as ``sample()`` takes, or else the first with this label.
    private func element(named name: String) -> NSObject? {
        var found: NSObject?
        for window in windows {
            visit(window, depth: 0) { object, key, label in if key == name || label == name && found == nil { found = object } }
        }
        return found
    }

    private func finish(stalledAt: Double? = nil) {
        link?.invalidate()
        link = nil
        // In screen coordinates, as accessibility frames are.
        let window = windows.first.map { $0.convert($0.bounds, to: $0.screen.coordinateSpace) } ?? .zero
        var film = FeelFilm(window: window, frames: frames, stalledAt: stalledAt,
                            timedBy: FeelRecording.timedBy)
        film.interruptedAt = interruption?.pressedAt
        interruption = nil
        let url = directory.appendingPathComponent(FeelRecording.filmFile(id))
        try? film.json.write(to: url, options: .atomic)
        try? probe.joined(separator: "\n").write(to: directory.appendingPathComponent("probe-\(id).txt"), atomically: true, encoding: .utf8)
        probe = []
        frames = []
    }

    private var windows: [UIWindow] {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).filter { !$0.isHidden }
    }

    /// How opaque each layer is drawn this frame, through all its ancestors' presentation layers; nil when hidden.
    private var opacities: [ObjectIdentifier: Float?] = [:]

    /// One sample per key, unless the request asks for every copy: where a key shows twice (the same title on both pages of a push), the one the walk reaches
    /// last, which is the frontmost among sibling views (not always across windows or a custom reading order). Track by
    /// identifier where a label can repeat.
    private func sample() -> [FeelSeen] {
        opacities = [:]
        var seen: [FeelSeen] = []
        for window in windows {
            visit(window, depth: 0) { object, key, label in
                if wanted.isEmpty || wanted.contains(key) || wanted.contains(label), let frame = drawn(object) {
                    seen.append(FeelSeen(key: key, label: label, frame: frame))
                }
            }
        }
        if copies { return seen }  // Every copy, for double draws.
        var last: [String: Int] = [:]
        for (i, s) in seen.enumerated() { last[s.key] = i }
        return seen.enumerated().filter { last[$0.element.key] == $0.offset }.map(\.element)
    }

    /// Every accessibility element, with its identifier (or its label without one) and its label.
    private func visit(_ object: NSObject, depth: Int, _ each: (NSObject, String, String) -> Void) {
        guard depth < 80 else { return }
        // The presentation layer, not the model: a view fading out has its model alpha at 0 while it is still drawn.
        if let view = object as? UIView {
            let shown = view.layer.presentation() ?? view.layer
            if shown.isHidden || shown.opacity < 0.01 { return }
        }
        let identifier = identifier(of: object)
        let label = object.accessibilityLabel ?? ""
        if object.isAccessibilityElement || !identifier.isEmpty {
            let key = identifier.isEmpty ? label : identifier
            if !key.isEmpty { each(object, key, label) }
        }
        if let elements = object.accessibilityElements as? [NSObject] {
            for element in elements { visit(element, depth: depth + 1, each) }
        } else if !(object is UIView) || (object as? UIView)?.subviews.isEmpty == true,
                  case let count = object.accessibilityElementCount(), count > 0, count != NSNotFound {
            // A container that lists its children only by count and index.
            for i in 0..<count {
                if let element = object.accessibilityElement(at: i) as? NSObject { visit(element, depth: depth + 1, each) }
            }
        } else if let view = object as? UIView {
            for sub in view.subviews { visit(sub, depth: depth + 1, each) }
        }
    }

    /// The element's identifier. SwiftUI's elements answer `accessibilityIdentifier` at run time without the Swift
    /// protocol saying so, so it is asked by selector.
    private func identifier(of object: NSObject) -> String {
        if let named = (object as? UIAccessibilityIdentification)?.accessibilityIdentifier { return named }
        let getter = NSSelectorFromString("accessibilityIdentifier")
        guard object.responds(to: getter) else { return "" }
        return object.perform(getter)?.takeUnretainedValue() as? String ?? ""
    }

    /// The element's frame on screen as drawn this frame, or nil while it is invisible: its accessibility frame (in
    /// screen coordinates, where the view is laid out) carried through the presentation layers to where it is drawn,
    /// so a scale or zoom moves and sizes it as well as a slide.
    private func drawn(_ object: NSObject) -> CGRect? {
        let frame = object.accessibilityFrame
        guard frame.width > 0, frame.height > 0, let host = hostView(of: object), let window = host.window else { return nil }
        guard let opacity = opacity(of: host.layer), opacity >= 0.02 else { return nil }
        let screen = window.screen.coordinateSpace
        let local = host.convert(window.convert(frame, from: screen), from: window)
        let shown = host.layer.presentation() ?? host.layer
        let windowShown = window.layer.presentation() ?? window.layer
        return window.convert(shown.convert(local, to: windowShown), to: screen)
    }

    private func hostView(of object: NSObject) -> UIView? {
        var current: Any? = object
        for _ in 0..<40 {
            if let view = current as? UIView { return view }
            // `accessibilityContainer` is on every element at run time, but Swift sees it only on some classes.
            let getter = NSSelectorFromString("accessibilityContainer")
            guard let object = current as? NSObject, object.responds(to: getter) else { return nil }
            current = object.perform(getter)?.takeUnretainedValue()
            if current == nil { return nil }
        }
        return nil
    }

    private func opacity(of layer: CALayer) -> Float? {
        let id = ObjectIdentifier(layer)
        if let cached = opacities[id] { return cached }
        var opacity: Float? = 1
        var layer: CALayer? = layer
        while let model = layer, let so_far = opacity {
            let shown = model.presentation() ?? model
            opacity = shown.isHidden ? nil : so_far * shown.opacity
            layer = model.superlayer
        }
        opacities[id] = opacity
        return opacity
    }
}

/// A movement being interrupted: which layer draws it, where it has been, and when the control was pressed.
@MainActor
private struct Interruption {
    let key: String, by: String
    var pressedAt: Double?
    /// The largest layer that is on its way, once one is.
    private(set) var layer: CALayer?
    private(set) var lastMoved: Double?
    private var watched: [ObjectIdentifier: (layer: CALayer, window: UIWindow, places: [(t: Double, frame: CGRect)])] = [:]

    init(key: String, by: String) { (self.key, self.by) = (key, by) }
    var told: String { "watched \(watched.count) most \(watched.values.map(\.places.count).max() ?? 0) layer \(layer != nil) rested \(rested.count)" }

    var film: [FeelFrame] {
        layer.flatMap { watched[ObjectIdentifier($0)] }?.places.map { FeelFrame(t: $0.t, seen: [FeelSeen(key: key, frame: $0.frame)]) } ?? []
    }

    /// Watches every layer drawn inside `place`, on screen.
    mutating func watch(_ layer: CALayer, in place: CGRect, of window: UIWindow) {
        for sub in layer.sublayers ?? [] {
            if watched[ObjectIdentifier(sub)] == nil, let drawn = Self.drawn(sub, in: window), place.contains(drawn) { watched[ObjectIdentifier(sub)] = (sub, window, []) }
            watch(sub, in: place, of: window)
        }
    }

    mutating func sample(at t: Double, shown: (CALayer) -> Bool) {
        for (id, one) in watched where (layer == nil || layer === one.layer) && shown(one.layer) {
            guard let place = Self.drawn(one.layer, in: one.window) else { continue }
            if let last = one.places.last, FeelFilm.distance(last.frame, place) > 0.1, layer != nil { lastMoved = t }
            watched[id]?.places.append((t, place))
        }
        guard layer == nil else { return }
        // The largest that moves, and only once it is under way: what slides through the element's place can set off first.
        let moving = watched.values.filter { $0.places.last?.t == t && $0.places.suffix(2).count == 2
            && FeelFilm.distance($0.places.suffix(2).first!.frame, $0.places.last!.frame) > 0.1 }
        let largest = moving.max { $0.places.last!.frame.width * $0.places.last!.frame.height < $1.places.last!.frame.width * $1.places.last!.frame.height }
        layer = largest.flatMap { Self.isUnderWay($0.places) ? $0.layer : nil }
        if layer != nil { lastMoved = t }
    }

    /// On the move for the last 0.1 s, and by more than a press's own shrink: far enough to have a speed, and short of
    /// where most movements end.
    private static func isUnderWay(_ places: [(t: Double, frame: CGRect)]) -> Bool {
        guard let last = places.last else { return false }
        let recent = places.drop { last.t - $0.t > 0.1 }
        return recent.count >= 4 && FeelFilm.distance(recent.first!.frame, last.frame) >= 8
            && zip(recent, recent.dropFirst()).allSatisfy { FeelFilm.distance($0.frame, $1.frame) > 0.1 }
    }

    /// Where a layer is drawn, on screen; nil once it has left the window.
    private static func drawn(_ layer: CALayer, in window: UIWindow) -> CGRect? {
        guard sequence(first: layer, next: \.superlayer).contains(where: { $0 === window.layer }) else { return nil }
        let shown = layer.presentation() ?? layer
        return window.convert(shown.convert(shown.bounds, to: window.layer.presentation() ?? window.layer), to: window.screen.coordinateSpace)
    }
}
#endif
