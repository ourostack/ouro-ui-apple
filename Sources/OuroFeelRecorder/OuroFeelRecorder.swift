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
    private var pictures: PictureFilm?
    /// What the first frame showed, by key, with the layer that draws it and where that was; nil when not asked for.
    private var first: [String: Drawn]?
    /// Every layer that showed in the first frame.
    private let shownFirst = NSHashTable<CALayer>.weakObjects()
    /// Held weakly, so a window or a page the app lets go of while it's filmed still goes.
    private struct Drawn {
        let seen: FeelSeen, place: CGRect
        weak var layer: CALayer?
        weak var window: UIWindow?
        /// What was already drawn over any of it while it showed, such as artwork beside it, so that hides nothing.
        let over = NSHashTable<CALayer>.weakObjects()
    }
    private var id = ""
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
        first = request.covered ? [:] : nil
        shownFirst.removeAllObjects()
        interruption = request.interruptedBy.flatMap { by in request.keys.first.map { Interruption(key: $0, by: by) } }
        pictures = request.pictures ? PictureFilm(screen: inFront.first?.screen.bounds.size ?? .zero, turning: request.turns ? turnable() : [], things()) : nil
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
        if let pictures { return shoot(pictures, link) }
        var seen = sample()
        if first != nil { seen = followed(seen) }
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

    private typealias Layers = [(layer: CALayer, window: UIWindow, place: CGRect)]

    /// Every layer, from the back to the front.
    private func drawnLayers() -> Layers {
        windows.flatMap { window in Interruption.layers(in: window.layer, of: window).map { ($0.layer, window, $0.place) } }
    }

    /// The layer that draws an element: the largest one inside its frame, the frontmost of equals.
    private func own(_ frame: CGRect, in layers: Layers) -> Layers.Element? {
        layers.filter { frame.insetBy(dx: -1, dy: -1).contains($0.place) }
            .max { $0.place.width * $0.place.height < $1.place.width * $1.place.height }
    }

    /// ``sample()``, with what the first frame showed followed for as long as its layer is drawn. A page sliding in over it
    /// takes it from VoiceOver at once, while you still see it, and can have a control of its own by the same name. What is
    /// out of place says whether something opaque hides it. A layer that has left the window, or draws other words now, is gone.
    private func followed(_ seen: [FeelSeen]) -> [FeelSeen] {
        if frames.isEmpty {
            let layers = drawnLayers(), shown = layers.filter { (opacity(of: $0.layer) ?? 0) >= 0.02 }
            for one in shown { shownFirst.add(one.layer) }
            for one in seen where first?[one.key] == nil {
                guard let its = own(one.frame, in: layers) else { continue }
                let drawn = Drawn(seen: one, place: its.place, layer: its.layer, window: its.window)
                for layer in shown where layer.place.intersects(its.place) { drawn.over.add(layer.layer) }
                first?[one.key] = drawn
            }
            return seen
        }
        let copies = Dictionary(grouping: seen, by: \.key)
        let out = (first ?? [:]).filter { key, one in
            // A thing and its own words are listed twice, one inside the other.
            copies[key].map { its in its.allSatisfy { $0.frame.intersects(its[0].frame) } && FeelFilm.distance(its[0].frame, one.seen.frame) > 1 } ?? true
        }.sorted { $0.key < $1.key }.compactMap { key, one -> (key: String, was: Drawn, layer: CALayer, window: UIWindow, now: CGRect)? in
            guard let layer = one.layer, let window = one.window, let now = Interruption.drawn(layer, in: window),
                  let opacity = opacity(of: layer), opacity >= 0.02 else { return nil }
            return (key, one, layer, window, now)
        }
        guard !out.isEmpty else { return seen }
        let layers = drawnLayers()
        let owned = seen.compactMap { one in own(one.frame, in: layers).map { (key: one.key, layer: $0.layer, midY: one.frame.midY) } }
        var result = seen
        for (key, was, layer, window, now) in out {
            let home = was.seen.frame
            var here = FeelSeen(key: key, label: was.seen.label, frame: CGRect(x: home.minX + now.minX - was.place.minX, y: home.minY + now.minY - was.place.minY,
                                                                              width: home.width + now.width - was.place.width, height: home.height + now.height - was.place.height))
            here.hidden = isHidden(layer, at: now, in: window, over: was.over, layers)
            let same = result.indices.filter { result[$0].key == key }
            if let one = same.first.map({ result[$0].frame }) {
                // What wasn't there draws it, while its own layer is where it was or clear of it: another control with its name.
                // Its accessibility frame reaches from where it's drawn to where it's going.
                let new = own(one, in: layers).map { !shownFirst.contains($0.layer) } == true
                if new, FeelFilm.distance(here.frame, home) <= 1 || !one.intersects(here.frame) {
                    result.removeAll { $0.key == key }
                    result.append(here)
                } else {
                    for index in same { result[index].hidden = here.hidden }
                }
            } else if !isEmptied(layer), !owned.contains(where: { $0.layer === layer && first?[$0.key]?.layer !== layer && abs($0.midY - here.frame.midY) <= 8 }) {
                result.append(here)
            }
        }
        return result
    }

    private func isEmptied(_ layer: CALayer) -> Bool {
        (layer.delegate as? UILabel).map { ($0.text ?? "").isEmpty } ?? false
    }

    /// Whether something opaque that wasn't over it at the start is in front of all of it, or it is off the screen.
    private func isHidden(_ layer: CALayer, at place: CGRect, in window: UIWindow, over first: NSHashTable<CALayer>, _ layers: Layers) -> Bool {
        let onScreen = place.intersection(window.convert(window.bounds, to: window.screen.coordinateSpace))
        return onScreen.isEmpty || layers.drop { $0.layer !== layer }.contains { over in
            over.place.contains(onScreen) && !first.contains(over.layer) && isOpaque(over.layer)
                && sequence(first: over.layer, next: \.superlayer).allSatisfy { above in
                    // Its own artwork, or a page still being unrolled, whose clip covers less than it does.
                    above !== layer && (above === over.layer || !above.masksToBounds || Interruption.drawn(above, in: over.window)?.contains(onScreen) == true)
                }
        }
    }

    /// Whether nothing shows through this layer. When in doubt something does: confetti fills the screen too.
    private func isOpaque(_ layer: CALayer) -> Bool {
        let shown = layer.presentation() ?? layer
        var fills = [shown.backgroundColor?.alpha ?? 0]
        if let colors = (shown as? CAGradientLayer)?.colors as? [CGColor] { fills.append(colors.map(\.alpha).min() ?? 0) }
        if let shape = shown as? CAShapeLayer, let path = shape.path, path.isRect(nil), path.boundingBoxOfPath.contains(shape.bounds) { fills.append(shape.fillColor?.alpha ?? 0) }
        return (fills.contains { $0 >= 0.98 } || shown.contents != nil && shown.isOpaque) && opacity(of: layer).map { $0 >= 0.98 } == true
            && sequence(first: layer, next: \.superlayer).allSatisfy { $0.mask == nil }
    }

    /// ``tick(_:)`` for a movement the recorder interrupts. The film holds the layer that draws the element, since SwiftUI
    /// stretches the accessibility frame of what moves and drops it as soon as something starts to leave.
    private func interrupt(at t: Double, _ link: CADisplayLink) {
        guard var interruption else { return }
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

    /// ``tick(_:)`` for a film of pictures. Each is stamped with when it was taken, since taking one can hold up the next.
    private func shoot(_ pictures: PictureFilm, _ link: CADisplayLink) {
        let t = CACurrentMediaTime() - (start ?? link.timestamp), windows = inFront
        // A phone that folds or turns has another shape, and nothing after can be compared with what was before.
        let isSameShape = windows.first.map { $0.screen.bounds.size == pictures.film.screen } == true
        if isSameShape { pictures.shoot(windows, at: t) }
        if pictures.isTimeToLook(at: t) { pictures.looked(things(), at: t) }
        pictures.turn(at: t) { element(named: $0) }
        let isDone = pictures.isDone(at: t) && stopAt.map { link.timestamp - $0 >= restAfterStop } == true
        guard isDone || t >= cap || !isSameShape else { return }
        pictures.putBack { element(named: $0) }
        self.link?.invalidate()
        self.link = nil
        self.pictures = nil
        let ended = isSameShape ? isDone || !pictures.isDone(at: t) ? nil : "it reached \(Int(cap)) s" : "the screen changed size"
        try? pictures.finished(things(), at: t, ended: ended).packed?.write(to: directory.appendingPathComponent(FeelRecording.picturesFile(id)), options: .atomic)
    }

    /// The windows of the scene in front, on its own screen, from the back to the front.
    private var inFront: [UIWindow] {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return ((scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.windows ?? []).filter { window in
            // As it's drawn now: one that fades out has an alpha of 0 from the start.
            let shown = window.layer.presentation() ?? window.layer
            return !window.isHidden && shown.opacity > 0.01 && !window.bounds.isEmpty
        }.sorted { $0.windowLevel < $1.windowLevel }
    }

    /// What's on screen by name, for a film of pictures.
    private func things() -> [FeelPictures.Thing] {
        opacities = [:]
        var things: [FeelPictures.Thing] = []
        for window in inFront {
            visit(window, depth: 0) { object, key, label in
                guard let frame = drawn(object), frame.intersects(window.screen.bounds) else { return }
                let isTab = hostView(of: object).map { sequence(first: $0, next: \.superview).contains { $0 is UITabBar } } == true
                things.append(.init(FeelSeen(key: key, label: label, frame: frame), isChosen: object.accessibilityTraits.contains(.selected), isTab: isTab))
            }
        }
        return things
    }

    /// Everything on screen that VoiceOver can turn up or down: a wheel, a picker, pages side by side. Not UIKit's own slider: nobody moves one in
    /// steps, so what it changes goes with the finger.
    private func turnable() -> [PictureFilm.Turnable] {
        opacities = [:]
        var found: [PictureFilm.Turnable] = [], frames: [String: CGRect] = [:]
        for window in inFront {
            visit(window, depth: 0, unnamed: true) { object, key, _ in
                guard object.accessibilityTraits.contains(.adjustable), !object.accessibilityTraits.contains(.notEnabled),
                      !(object is UISlider), !(hostView(of: object) is UISlider), !found.contains(where: { $0.element === object }),
                      let frame = drawn(object), window.screen.bounds.contains(CGPoint(x: frame.midX, y: frame.midY)),
                      // The same thing read twice, not another row's wheel of the same name.
                      frames[key]?.intersects(frame) != true else { return }
                let isFirst = !key.isEmpty && frames[key] == nil
                if isFirst { frames[key] = frame }
                found.append(.init(name: isFirst ? key : "what is at \(Int(frame.midX)), \(Int(frame.midY))", element: object))
            }
        }
        return found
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
        first = nil
        shownFirst.removeAllObjects()
        let url = directory.appendingPathComponent(FeelRecording.filmFile(id))
        try? film.json.write(to: url, options: .atomic)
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
    private func visit(_ object: NSObject, depth: Int, unnamed: Bool = false, _ each: (NSObject, String, String) -> Void) {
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
            if unnamed || !key.isEmpty { each(object, key, label) }
        }
        if let elements = object.accessibilityElements as? [NSObject] {
            for element in elements { visit(element, depth: depth + 1, unnamed: unnamed, each) }
        } else if !(object is UIView) || (object as? UIView)?.subviews.isEmpty == true,
                  case let count = object.accessibilityElementCount(), count > 0, count != NSNotFound {
            // A container that lists its children only by count and index.
            for i in 0..<count {
                if let element = object.accessibilityElement(at: i) as? NSObject { visit(element, depth: depth + 1, unnamed: unnamed, each) }
            }
        } else if let view = object as? UIView {
            for sub in view.subviews { visit(sub, depth: depth + 1, unnamed: unnamed, each) }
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
    /// The last movement that ended unpressed, which is the film when no other follows.
    private var rested: [FeelFrame] = []
    private var watched: [ObjectIdentifier: (layer: CALayer, window: UIWindow, places: [(t: Double, frame: CGRect)])] = [:]

    init(key: String, by: String) { (self.key, self.by) = (key, by) }

    var film: [FeelFrame] {
        layer.flatMap { watched[ObjectIdentifier($0)] }?.places.map { FeelFrame(t: $0.t, seen: [FeelSeen(key: key, frame: $0.frame)]) } ?? rested
    }

    /// Watches every layer drawn inside `place`, on screen.
    mutating func watch(_ layer: CALayer, in place: CGRect, of window: UIWindow) {
        for one in Self.layers(in: layer, of: window) where watched[ObjectIdentifier(one.layer)] == nil && place.contains(one.place) {
            watched[ObjectIdentifier(one.layer)] = (one.layer, window, [])
        }
    }

    /// Every layer under this one, and where each is drawn.
    static func layers(in layer: CALayer, of window: UIWindow) -> [(layer: CALayer, place: CGRect)] {
        (layer.sublayers ?? []).flatMap { sub in (drawn(sub, in: window).map { [(layer: sub, place: $0)] } ?? []) + layers(in: sub, of: window) }
    }

    mutating func sample(at t: Double, shown: (CALayer) -> Bool) {
        for (id, one) in watched where (layer == nil || layer === one.layer) && shown(one.layer) {
            guard let place = Self.drawn(one.layer, in: one.window) else { continue }
            if let last = one.places.last, FeelFilm.distance(last.frame, place) > 0.1, layer != nil { lastMoved = t }
            watched[id]?.places.append((t, place))
        }
        // It came to rest with nothing to press, as what the last take left behind does: the one to interrupt is still to come.
        if layer != nil, pressedAt == nil, t - (lastMoved ?? t) > 0.1 { (rested, layer, watched) = (film, nil, [:]) }
        guard layer == nil else { return }
        // The largest that moves, and only once it is under way: what slides through the element's place can set off first.
        let moving = watched.values.filter { $0.places.last?.t == t && $0.places.suffix(2).count == 2
            && FeelFilm.distance($0.places.suffix(2).first!.frame, $0.places.last!.frame) > 0.1 }
        let largest = moving.max { $0.places.last!.frame.width * $0.places.last!.frame.height < $1.places.last!.frame.width * $1.places.last!.frame.height }
        layer = largest.flatMap { FeelFilm.isUnderWay($0.places) ? $0.layer : nil }
        if layer != nil { lastMoved = t }
    }

    /// Where a layer is drawn, on screen; nil once it has left the window.
    static func drawn(_ layer: CALayer, in window: UIWindow) -> CGRect? {
        guard sequence(first: layer, next: \.superlayer).contains(where: { $0 === window.layer }) else { return nil }
        let shown = layer.presentation() ?? layer
        return window.convert(shown.convert(shown.bounds, to: window.layer.presentation() ?? window.layer), to: window.screen.coordinateSpace)
    }
}
#endif
