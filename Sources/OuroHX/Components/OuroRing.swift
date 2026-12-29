import Foundation
public import SwiftUI

/// One thing on an ``OuroRing``: its value, its name, and what the ring shows for it.
public struct OuroRingOption<Value: Hashable>: Identifiable {
    public let value: Value
    /// Its name: what VoiceOver says and what shows above the ring once it is chosen.
    public let label: String
    /// What it shows on the ring, such as an emoji or a letter, where its name would be too long. Nil shows the name.
    public let mark: String?
    public var id: Value { value }

    public init(_ label: String, mark: String? = nil, value: Value) {
        OuroAccessibleName.check(label, as: "OuroRingOption's label")
        self.label = label
        self.mark = mark
        self.value = value
    }
}

/// The resolved colours of an ``OuroRing``: the names and marks read at 5:1 (7:1 under increased contrast), core claim
/// `contrast.text`; the focus ring reads at 3:1.
public struct OuroRingPalette: Sendable {
    public var surface: Color.Resolved
    public var label: Color.Resolved
    public var chosen: Color.Resolved
    public var track: Color.Resolved
    public var mark: Color.Resolved
    public var markFill: Color.Resolved
    public var markEdge: Color.Resolved
    public var topMark: Color.Resolved
    public var topFill: Color.Resolved
    public var ring: Color.Resolved

    public init(style: OuroHXStyle) {
        let tabs = OuroTabsPalette(style: style)
        let top = OuroButtonPalette(tone: .primary, variant: .solid, style: style)
        surface = tabs.surface
        label = tabs.selected
        chosen = tabs.unselected
        track = tabs.rule
        mark = tabs.selected
        markFill = tabs.surface
        markEdge = tabs.rule
        topMark = top.label
        topFill = top.surface
        ring = tabs.ring
    }
}

/// Metrics every ``OuroRing`` shares, as data.
public enum OuroRingMetrics {
    /// A thing's least size: a target a finger can hit (core claim `target.touch`).
    public static let target: CGFloat = 44
    /// How far across the ring is, where there is room.
    public static let diameter: CGFloat = 280
    /// The widest a mark may be, as a share of the ring, so facing marks never meet.
    static let widestMark: CGFloat = 0.4
    /// The middle, as a share of the circle the marks sit on, where a finger turns nothing: so near the centre, a
    /// point's movement is a large part of a turn.
    static let middle: CGFloat = 0.5

    /// The radius of the circle the marks' centres sit on, for a ring this far across whose largest mark is this size.
    static func radius(diameter: CGFloat, largest: CGFloat) -> CGFloat {
        max(0, (diameter - max(target, largest)) / 2)
    }

    /// The thing whose mark is under a point, given as its offset from the centre, on a ring turned this far. A wide mark
    /// near the middle reaches past its own share of the turn, so its own shape is asked before its angle.
    static func mark(x: Double, y: Double, rotation: Double, sizes: [CGSize], diameter: CGFloat) -> Int? {
        let radius = radius(diameter: diameter, largest: sizes.map { max($0.width, $0.height) }.max() ?? 0)
        func holds(_ index: Int) -> Bool {
            let angle = (OuroTurn.place(index: index, count: sizes.count).angle + rotation) * .pi / 180
            return abs(x - radius * sin(angle)) <= sizes[index].width / 2 && abs(y + radius * cos(angle)) <= sizes[index].height / 2
        }
        guard !sizes.isEmpty else { return nil }
        // The one at the top is drawn over the rest.
        let top = OuroTurn.onTop(rotation: rotation, count: sizes.count)
        return holds(top) ? top : sizes.indices.last(where: holds)
    }
}

/// Things laid out round a centre and turned until one clicks into place at the top, such as a picker wheel. The one at
/// the top is the chosen one. It never lands anywhere by chance: it is a selector, not a spinner.
///
/// **A preview,** as core's [Turn](https://github.com/ourostack/ouro-ui-core/blob/main/standard/hx/turn.md) is: it may
/// change in any release until an app has shipped with Turn on iPhone, Android and the web.
///
/// ```swift
/// OuroRing("Size", selection: $size, options: [
///     OuroRingOption("Small", value: Size.small),
///     OuroRingOption("Medium", value: Size.medium),
///     OuroRingOption("Large", value: Size.large),
/// ])
/// ```
///
/// A finger or a pointer turns it. Let go with speed and it coasts, then settles on Turn's spring; a tap on a thing turns
/// it to the top the short way, and a touch on a turning ring stops it. Each new thing at the top gives a selection tick,
/// where the device has one. The arrow keys move to the next or previous thing, as VoiceOver's swipe up and down do, and
/// VoiceOver hears one adjustable control: its label and the chosen thing. Under Reduce Motion it never coasts, and eases
/// to its stop. The selection follows the top while a finger or a flick turns the ring, and is set at once by a tap, a key
/// or VoiceOver. Setting it from outside turns the ring there, once a finger on it has lifted, and an app that turns a choice
/// down gets the ring back on what it kept.
///
/// Give each option a value of its own. A selection that is no option's shows nothing chosen. Keep what shows on the ring
/// short, or give a `mark`: the marks stop growing at the largest ordinary text size, and the chosen name above the ring
/// grows all the way.
public struct OuroRing<Value: Hashable>: View {
    private let label: String
    @Binding private var selection: Value
    private let options: [OuroRingOption<Value>]
    @State private var turn: OuroRingTurn
    /// What this turn of the ring has asked the app to choose, in order, which tells its own changes from the app's.
    @State private var asked: [Value] = []
    /// The ring changed under a finger, so that touch does nothing more.
    @State private var spent = false
    @State private var across = OuroRingMetrics.diameter
    @State private var sizes: [Value: CGSize] = [:]
    @GestureState private var touching = false
    @FocusState private var focused: Bool
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    public init(_ label: String, selection: Binding<Value>, options: [OuroRingOption<Value>]) {
        OuroAccessibleName.check(label, as: "OuroRing's label")
        self.label = label
        self._selection = selection
        self.options = options
        let index = options.firstIndex { $0.value == selection.wrappedValue }
        _turn = State(initialValue: OuroRingTurn(at: index ?? 0, count: options.count))
    }

    private var chosen: Int? { options.firstIndex { $0.value == selection } }
    private var usable: Bool { isEnabled && !options.isEmpty }
    private static var now: Double { Date.now.timeIntervalSinceReferenceDate }

    public var body: some View {
        let palette = OuroRingPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        VStack(spacing: 12) {
            VStack(spacing: 2) {
                Text(label).font(.headline).foregroundStyle(Color(palette.label))
                Text(chosen.map { options[$0].label } ?? " ").foregroundStyle(Color(palette.chosen))
            }
            .multilineTextAlignment(.center)
            TimelineView(.animation(paused: turn.move == nil)) { frame in
                let now = frame.date.timeIntervalSinceReferenceDate
                let top = turn.top(at: now)
                circle(rotation: turn.rotation(at: now), top: top, filled: chosen != nil || !turn.isAtRest, palette)
                    .ouroHaptic(.selected, trigger: [turn.layout, top]) { $0[0] == $1[0] }
                    .onChange(of: top) { _, index in if turn.leads { choose(index) } }
            }
            .frame(maxWidth: OuroRingMetrics.diameter)
        }
        .frame(maxWidth: .infinity)
        .opacity(isEnabled ? 1 : 0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(chosen.map { options[$0].label } ?? ""))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(1)
            case .decrement: step(-1)
            @unknown default: break
            }
        }
        .focusable(usable)
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, .home, .end]) { press in
            guard usable else { return .ignored }
            switch press.key {
            case .home: go(to: 0)
            case .end: go(to: options.count - 1)
            case .downArrow, .rightArrow: step(1)
            default: step(-1)
            }
            return .handled
        }
        .onChange(of: selection) { _, value in
            // A finger keeps the ring until it lifts, and a flick's own choices come back here as it passes them.
            guard turn.finger == nil, !(turn.leads && asked.contains(value)) else { return }
            follow()
        }
        .onChange(of: options.map(\.value)) {
            spent = turn.finger != nil
            asked = []
            turn = OuroRingTurn(at: chosen ?? 0, count: options.count, layout: turn.layout + 1)
        }
        .onChange(of: isEnabled) { _, enabled in
            guard !enabled else { return }
            spent = turn.finger != nil
            asked = []
            turn.go(to: chosen ?? turn.destination, at: Self.now, reduced: reduceMotion)
        }
        .onChange(of: touching) { _, touching in
            guard !touching else { return }
            spent = false
            // The system took the touch away, which isn't a person letting go: it settles where it is.
            if turn.finger != nil { choose(turn.lose(at: Self.now, reduced: reduceMotion)) }
        }
        .task(id: turn.move) {
            guard let move = turn.move else { return }
            try? await Task.sleep(for: .seconds(max(0, move.ends - Self.now)))
            // Only the ring's own state here: this task holds the binding as it was when the move began.
            if !Task.isCancelled { turn.rest() }
        }
        .onChange(of: turn.isAtRest) { _, atRest in if atRest { settled() } }
        .onDisappear {
            guard !turn.isAtRest else { return }
            let led = turn.leads
            turn.rest()
            if led { choose(turn.destination) }
            asked = []
        }
    }

    private func circle(rotation: Double, top: Int, filled: Bool, _ palette: OuroRingPalette) -> some View {
        OuroRingLayout(rotation: rotation) {
            Circle().stroke(Color(palette.track), lineWidth: 1)
            Color.clear.contentShape(OuroRingBand(), eoFill: true)
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                let isTop = index == top && filled
                Text(option.mark ?? option.label)
                    .font(.body.weight(.medium))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color(isTop ? palette.topMark : palette.mark))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .frame(minWidth: OuroRingMetrics.target, minHeight: OuroRingMetrics.target)
                    .background(Color(isTop ? palette.topFill : palette.markFill), in: .capsule)
                    .overlay { if !isTop { Capsule().strokeBorder(Color(palette.markEdge), lineWidth: 1) } }
                    .overlay {
                        if index == top, focused { Capsule().strokeBorder(Color(palette.ring), lineWidth: 2).padding(-4) }
                    }
                    .contentShape(.rect)
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { sizes[option.value] = $0 }
                    .zIndex(index == top ? 1 : 0)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { across = $0 }
        .gesture(drag, including: usable ? .all : .none)
        // Clockwise is clockwise in every language, and a finger is read where it is on the glass.
        .environment(\.layoutDirection, .leftToRight)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touching) { _, touching, _ in touching = true }
            .onChanged { value in
                guard !spent else { return }
                let x = Double(value.location.x - across / 2), y = Double(value.location.y - across / 2)
                let at = value.time.timeIntervalSinceReferenceDate
                if turn.finger == nil {
                    asked = []
                    let marks = options.map { sizes[$0.value] ?? .zero }
                    let on = OuroRingMetrics.mark(x: x, y: y, rotation: turn.rotation(at: at), sizes: marks, diameter: across)
                    turn.grab(angle: OuroTurn.angleOf(x: x, y: y), at: at, on: on)
                } else {
                    turn.follow(angle: OuroTurn.angleOf(x: x, y: y), at: at, moved: hypot(value.translation.width, value.translation.height))
                    if turn.leads { choose(turn.top(at: at)) }
                }
            }
            .onEnded { value in
                guard !spent, turn.finger != nil else { return }
                // A coast sets the selection as each thing passes the top.
                if let index = turn.lift(at: value.time.timeIntervalSinceReferenceDate, reduced: reduceMotion) { choose(index) }
            }
    }

    /// Moves to the next or previous thing from the chosen one, round the ring.
    private func step(_ by: Int) {
        guard usable else { return }
        guard let chosen else { return go(to: turn.destination) }
        go(to: (chosen + by + options.count) % options.count)
    }

    private func go(to index: Int) {
        guard turn.finger == nil else { return }
        asked = []
        turn.go(to: index, at: Self.now, reduced: reduceMotion)
        choose(index)
    }

    /// Asks the app for a choice, once for each thing in turn.
    private func choose(_ index: Int) {
        guard options.indices.contains(index), asked.last != options[index].value else { return }
        let value = options[index].value
        let isNew = !asked.isEmpty || selection != value
        asked.append(value)
        if isNew { selection = value }
    }

    /// Turns to what the app has chosen, when the ring is somewhere else.
    private func follow() {
        asked = []
        if let chosen, chosen != turn.destination { turn.go(to: chosen, at: Self.now, reduced: reduceMotion) }
    }

    /// The ring has come to rest. An app that turned the choice down, or hasn't taken it yet, gets the ring back on what it has.
    private func settled() {
        // A coast that ended between two frames never showed its last thing at the top.
        if turn.coasted, options.indices.contains(turn.destination), asked.last != options[turn.destination].value {
            choose(turn.destination)
            asked = []
        } else {
            follow()
        }
    }
}

/// Where a finger turns the ring, beside the marks themselves: all of it but the middle.
private struct OuroRingBand: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path(ellipseIn: rect)
        let inset = rect.width / 2 * (1 - OuroRingMetrics.middle)
        path.addEllipse(in: rect.insetBy(dx: inset, dy: inset))
        return path
    }
}

/// Lays the track, the band a finger turns, and then each thing round a circle, clockwise from the top, turned by `rotation`. The things stay upright.
private struct OuroRingLayout: Layout {
    var rotation: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let side = min(proposal.width ?? OuroRingMetrics.diameter, proposal.height ?? .infinity, OuroRingMetrics.diameter)
        return CGSize(width: side, height: side)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        guard subviews.count >= 2 else { return }
        let things = subviews.dropFirst(2)
        let room = ProposedViewSize(width: bounds.width * OuroRingMetrics.widestMark, height: nil)
        let largest = things.map { $0.sizeThatFits(room) }.map { max($0.width, $0.height) }.max() ?? 0
        let radius = OuroRingMetrics.radius(diameter: bounds.width, largest: largest)
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        subviews[0].place(at: centre, anchor: .center, proposal: ProposedViewSize(width: radius * 2, height: radius * 2))
        subviews[1].place(at: centre, anchor: .center, proposal: ProposedViewSize(bounds.size))
        for (index, thing) in things.enumerated() {
            let angle = (OuroTurn.place(index: index, count: things.count).angle + rotation) * .pi / 180
            thing.place(at: CGPoint(x: bounds.midX + radius * sin(angle), y: bounds.midY - radius * cos(angle)), anchor: .center, proposal: room)
        }
    }
}

/// How a ring turns, as data, so a test can check it without a finger or a screen. Times are seconds on one clock.
struct OuroRingTurn: Equatable {
    /// A ring on its way to a stop: a coast, when it was flicked, and then the spring, or an ease under Reduce Motion.
    struct Move: Hashable {
        var from: Double
        var speed = 0.0
        var coastFor = 0.0
        /// Where the coast ends and the settling begins.
        var stopsAt: Double
        var to: Double
        var began: Double
        var reduced: Bool

        var ends: Double { began + coastFor + (reduced ? OuroTurn.reducedFor : OuroRingTurn.springFor) }

        func rotation(at now: Double) -> Double {
            let elapsed = max(0, now - began)
            if elapsed < coastFor {
                return OuroTurn.coast(.init(rotation: from, speed: speed, angle: 0, at: 0), time: elapsed)
            }
            if now >= ends { return to }
            return stopsAt + (to - stopsAt) * (reduced ? OuroTurn.ease(elapsed - coastFor) : OuroTurn.spring(elapsed - coastFor))
        }
    }

    /// After this long the spring is within a tenth of a degree of its stop, even from half a turn away.
    static let springFor = 0.9

    /// A ring this near its stop looks still, in degrees, so a touch on it is a tap and not a catch.
    static let still = 1.5

    let count: Int
    /// Which set of things this is a ring of. A new set puts another index at the top without anything turning.
    let layout: Int
    /// Where the ring is when nothing moves it.
    private(set) var rotation: Double
    private(set) var finger: OuroTurn.Turning?
    private(set) var move: Move?
    /// The finger went further than a tap.
    private var dragged = false
    /// The finger landed on a turning ring, so lifting it chooses nothing new.
    private var caught = false
    /// The thing whose mark the finger landed on.
    private var landed: Int?
    /// The last move was a flick's.
    private(set) var coasted = false

    init(at index: Int, count: Int, layout: Int = 0) {
        self.count = count
        self.layout = layout
        rotation = count > 0 ? OuroTurn.stopFor(index: index, rotation: 0, count: count) : 0
    }

    var isAtRest: Bool { finger == nil && move == nil }

    /// Whether what is at the top is being chosen as it passes: under a finger, and in the coast after a flick.
    var leads: Bool { dragged && finger != nil || (move?.coastFor ?? 0) > 0 }

    /// The thing the ring is at, or is going to.
    var destination: Int { count > 0 ? OuroTurn.onTop(rotation: move?.to ?? finger?.rotation ?? rotation, count: count) : 0 }

    func rotation(at now: Double) -> Double { finger?.rotation ?? move?.rotation(at: now) ?? rotation }

    /// The thing at the top. The spring swings past its stop and back; however far, that never puts another thing there.
    func top(at now: Double) -> Int {
        guard count > 0 else { return 0 }
        var shown = rotation(at: now)
        if finger == nil, let move, now - move.began >= move.coastFor {
            shown = min(max(shown, min(move.stopsAt, move.to)), max(move.stopsAt, move.to))
        }
        return OuroTurn.onTop(rotation: shown, count: count)
    }

    /// Whether the ring looks as if it is turning. The spring passes its stop at speed, so its swing is asked, not its place.
    private func isTurning(at now: Double) -> Bool {
        guard let move else { return false }
        let elapsed = now - move.began - move.coastFor
        guard elapsed >= 0 else { return true }
        let left = move.reduced ? 1 - OuroTurn.ease(elapsed) : OuroTurn.swing(elapsed)
        return abs(move.to - move.stopsAt) * left > Self.still
    }

    mutating func grab(angle: Double, at now: Double, on mark: Int? = nil) {
        caught = isTurning(at: now)
        landed = mark
        coasted = false
        dragged = false
        rotation = rotation(at: now)
        move = nil
        finger = OuroTurn.grab(rotation: rotation, angle: angle, at: now)
    }

    /// `moved` is how far the finger is from where it landed, in points.
    mutating func follow(angle: Double, at now: Double, moved: Double) {
        guard let turning = finger else { return }
        if moved >= OuroTurn.tapWithin { dragged = true }
        finger = OuroTurn.follow(turning, angle: angle, at: now)
    }

    /// The finger lifts. The thing it chose, or nil when the ring coasts first.
    mutating func lift(at now: Double, reduced: Bool) -> Int? {
        guard let turning = finger else { return nil }
        guard dragged else {
            if caught { return lose(at: now, reduced: reduced) }
            rotation = turning.rotation
            let index = landed ?? OuroTurn.under(angle: turning.angle, rotation: rotation, count: count)
            go(to: index, at: now, reduced: reduced)
            return index
        }
        let release = OuroTurn.release(turning, at: now, count: count, reduced: reduced)
        rotation = turning.rotation
        finger = nil
        coasted = release.coastFor > 0
        move = Move(from: rotation, speed: turning.speed, coastFor: release.coastFor, stopsAt: release.stopsAt, to: release.rest, began: now, reduced: reduced)
        return release.coastFor > 0 ? nil : destination
    }

    /// The finger was taken away: the ring settles on the nearest stop.
    mutating func lose(at now: Double, reduced: Bool) -> Int {
        rotation = rotation(at: now)
        finger = nil
        let index = OuroTurn.onTop(rotation: rotation, count: count)
        go(to: index, at: now, reduced: reduced)
        return index
    }

    /// Turns to a thing the short way from where the ring is.
    mutating func go(to index: Int, at now: Double, reduced: Bool) {
        guard count > 0 else { return }
        let from = rotation(at: now)
        let to = OuroTurn.stopFor(index: index, rotation: from, count: count)
        finger = nil
        coasted = false
        rotation = from
        move = from == to ? nil : Move(from: from, stopsAt: from, to: to, began: now, reduced: reduced)
    }

    mutating func rest() {
        rotation = OuroTurn.nearestStop(rotation: move?.to ?? finger?.rotation ?? rotation, count: max(count, 1))
        finger = nil
        move = nil
    }
}
