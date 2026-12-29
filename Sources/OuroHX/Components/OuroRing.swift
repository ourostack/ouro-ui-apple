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
    /// Behind the ring.
    public var surface: Color.Resolved
    /// The ring's label, above it.
    public var label: Color.Resolved
    /// The chosen thing's name, under the label.
    public var chosen: Color.Resolved
    /// The circle the things sit on.
    public var track: Color.Resolved
    /// A thing's words, and what is behind and round them.
    public var mark: Color.Resolved
    public var markFill: Color.Resolved
    public var markEdge: Color.Resolved
    /// The words of the thing at the top, and what is behind them.
    public var topMark: Color.Resolved
    public var topFill: Color.Resolved
    /// The keyboard's focus ring, as in every component's palette.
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
    /// How far across a ring is with its marks, where there is room. The circle itself is smaller by one mark.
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
        let radius = Self.radius(diameter: diameter, largest: sizes.map { max($0.width, $0.height) }.max() ?? 0)
        func holds(_ index: Int) -> Bool {
            let angle = (OuroTurn.place(index: index, count: sizes.count).angle + rotation) * .pi / 180
            let across = abs(x - Double(radius) * sin(angle)), down = abs(y + Double(radius) * cos(angle))
            return across <= Double(sizes[index].width) / 2 && down <= Double(sizes[index].height) / 2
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
/// or VoiceOver. An app that saves on every change hears of each thing a flick passes. Setting it from outside turns the ring there, once a finger on it has lifted, and an app that turns a choice
/// down gets the ring back on what it kept.
///
/// The middle turns nothing, so a page can scroll from there. Home and End go to the first and last thing.
///
/// Give each option a value of its own. A selection that is no option's shows nothing chosen, and VoiceOver says "No
/// selection". Keep what shows on the ring short, or give a `mark`, and count on about eight things: nothing stops
/// neighbours on a fuller ring from overlapping. The marks stop growing at the largest ordinary text size. When they are not
/// the whole name, or the text is larger than that, the chosen name shows above the ring too and grows all the way.
///
/// An app with a wheel of its own look draws each thing itself, and says how far across the wheel is. Everything else stays:
/// how it turns and settles, its ticks, its keys and what VoiceOver hears.
///
/// ```swift
/// OuroRing("Reaction", selection: $reaction, options: reactions, hideLabel: true, diameter: 340) { option, isTop in
///     ReactionBadge(option.value, isLit: isTop)
/// }
/// ```
public struct OuroRing<Value: Hashable>: View {
    private let label: String
    @Binding private var selection: Value
    private let options: [OuroRingOption<Value>]
    private let hideLabel: Bool
    private let diameter: CGFloat
    /// The app's own look for a thing, given whether it is the chosen one at the top.
    private let look: ((OuroRingOption<Value>, Bool) -> AnyView)?
    @State private var choices: OuroRingChoices<Value>
    /// Where the touch the ring is following began.
    @State private var touch: CGPoint?
    /// The ring changed under a touch, which does nothing more until it lifts.
    @State private var spent = false
    /// Grows with every move, and animates for as long as the move takes.
    @State private var moves = 0.0
    @State private var frames: Animation?
    /// The last move that ran its course.
    @State private var ended: OuroRingTurn.Move?
    @State private var across: CGFloat
    @State private var sizes: [Value: CGSize] = [:]
    @GestureState private var touching = false
    @FocusState private var focused: Bool
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.dynamicTypeSize) private var textSize

    public init(_ label: String, selection: Binding<Value>, options: [OuroRingOption<Value>], hideLabel: Bool = false, diameter: CGFloat = OuroRingMetrics.diameter) {
        self.init(label, selection, options, hideLabel, diameter, look: nil)
    }

    /// A ring whose things the app draws. `mark` is given each option and whether it is the chosen one at the top.
    public init<Mark: View>(
        _ label: String, selection: Binding<Value>, options: [OuroRingOption<Value>], hideLabel: Bool = false,
        diameter: CGFloat = OuroRingMetrics.diameter, @ViewBuilder mark: @escaping (OuroRingOption<Value>, Bool) -> Mark
    ) {
        self.init(label, selection, options, hideLabel, diameter, look: { AnyView(mark($0, $1)) })
    }

    private init(
        _ label: String, _ selection: Binding<Value>, _ options: [OuroRingOption<Value>], _ hideLabel: Bool, _ diameter: CGFloat,
        look: ((OuroRingOption<Value>, Bool) -> AnyView)?
    ) {
        OuroAccessibleName.check(label, as: "OuroRing's label")
        self.label = label
        self._selection = selection
        self.options = options
        self.hideLabel = hideLabel
        self.diameter = diameter
        self.look = look
        _across = State(initialValue: diameter)
        _choices = State(initialValue: OuroRingChoices(options.map(\.value), app: selection.wrappedValue))
    }

    private var turn: OuroRingTurn { choices.turn }
    private var chosen: Int? { options.firstIndex { $0.value == selection } }
    /// Whether the ring can't show the chosen name in full: it shows something else, or the text is larger than it grows.
    private var namesTheChosen: Bool { look != nil || textSize > .xxxLarge || options.contains { $0.mark != nil } }
    private var usable: Bool { isEnabled && !options.isEmpty }
    private static var now: Double { Date.now.timeIntervalSinceReferenceDate }

    public var body: some View {
        let palette = OuroRingPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        VStack(spacing: 12) {
            if !hideLabel || namesTheChosen {
                VStack(spacing: 2) {
                    if !hideLabel { Text(label).font(.headline).foregroundStyle(Color(palette.label)) }
                    if namesTheChosen { Text(chosen.map { options[$0].label } ?? " ").foregroundStyle(Color(palette.chosen)) }
                }
                .multilineTextAlignment(.center)
            }
            OuroRingFrames(moves: moves) { now in
                let top = turn.top(at: now)
                circle(rotation: turn.rotation(at: now), top: top, filled: chosen != nil || !turn.isAtRest, palette)
                    .ouroHaptic(.selected, trigger: [turn.layout, top]) { $0[0] == $1[0] }
                    .onChange(of: top) { _, index in send(choices.passed(index, app: selection)) }
                    // Each frame is already where the ring is, so an app's own animation adds nothing to it.
                    .transaction { $0.animation = nil }
            }
            // Set here, so an app that turns its own animations off, or changes them, still gets a ring that turns.
            .transaction(value: moves) { $0.animation = frames }
            .frame(maxWidth: diameter)
            // When a page moves the ring with an animation, the circle goes with its name.
            .geometryGroup()
        }
        .frame(maxWidth: .infinity)
        .opacity(isEnabled ? 1 : 0.5)
        .modifier(OuroRingSpoken(label: label, names: options.map(\.label), chosen: chosen, step: step, go: { go(to: $0) }))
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
        .onChange(of: selection) { _, value in choices.appChose(value, at: Self.now, reduced: reduceMotion) }
        .onChange(of: options.map(\.value)) { _, values in
            spent = spent || turn.finger != nil
            choices.replace(values, app: selection)
        }
        .onChange(of: isEnabled) { _, enabled in
            guard !enabled else { return }
            spent = spent || turn.finger != nil
            choices.disable(app: selection, at: Self.now, reduced: reduceMotion)
        }
        .onChange(of: touching) { _, touching in
            guard !touching else { return }
            spent = false
            // The system took the touch away, which isn't a person letting go.
            send(choices.lose(app: selection, at: Self.now, reduced: reduceMotion))
        }
        .onChange(of: turn.move) { _, move in
            guard let move else { return }
            frames = .linear(duration: max(0, move.ends - Self.now))
            moves += 1
        }
        .task(id: turn.move) {
            guard let move = turn.move else { return }
            try? await Task.sleep(for: .seconds(max(0, move.ends - Self.now)))
            // Only the ring's own state here: this task holds the binding as it was when the move began.
            if !Task.isCancelled { ended = move }
        }
        .onChange(of: ended) { _, move in
            guard let move, move == turn.move else { return }
            send(choices.ended(app: selection, at: Self.now, reduced: reduceMotion))
        }
        .onAppear { choices.appChose(selection, at: Self.now, reduced: reduceMotion) }
        .onDisappear { send(choices.leave(app: selection)) }
    }

    private func circle(rotation: Double, top: Int, filled: Bool, _ palette: OuroRingPalette) -> some View {
        OuroRingLayout(rotation: rotation, diameter: diameter) {
            Circle().stroke(Color(palette.track), lineWidth: 1)
            Color.clear.contentShape(OuroRingBand(), eoFill: true)
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                let isTop = index == top && filled
                thing(option, isTop: isTop, palette)
                    .frame(minWidth: OuroRingMetrics.target, minHeight: OuroRingMetrics.target)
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

    @ViewBuilder private func thing(_ option: OuroRingOption<Value>, isTop: Bool, _ palette: OuroRingPalette) -> some View {
        if let look {
            look(option, isTop)
        } else {
            Text(option.mark ?? option.label)
                .font(.body.weight(.medium))
                .multilineTextAlignment(.center)
                .foregroundStyle(Color(isTop ? palette.topMark : palette.mark))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .frame(minWidth: OuroRingMetrics.target, minHeight: OuroRingMetrics.target)
                .background(Color(isTop ? palette.topFill : palette.markFill), in: .capsule)
                .overlay { if !isTop { Capsule().strokeBorder(Color(palette.markEdge), lineWidth: 1) } }
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touching) { _, touching, _ in touching = true }
            .onChanged { value in
                // A touch that hasn't moved from a new place is a new one, even if the end of the last never came.
                let isNew = touch != value.startLocation && value.translation == .zero
                if isNew { spent = false }
                guard !spent else { return }
                let x = Double(value.location.x - across / 2), y = Double(value.location.y - across / 2)
                let at = value.time.timeIntervalSinceReferenceDate, now = Self.now
                let angle = OuroTurn.angleOf(x: x, y: y)
                if turn.finger == nil || isNew {
                    touch = value.startLocation
                    let marks = options.map { sizes[$0.value] ?? .zero }
                    choices.land(angle: angle, at: now, touched: at, on: OuroRingMetrics.mark(x: x, y: y, rotation: turn.rotation(at: now), sizes: marks, diameter: across))
                } else {
                    let moved = hypot(value.translation.width, value.translation.height)
                    send(choices.drag(angle: angle, at: at, moved: moved, app: selection))
                }
            }
            .onEnded { value in
                guard !spent else { return }
                send(choices.lift(app: selection, at: Self.now, touched: value.time.timeIntervalSinceReferenceDate, reduced: reduceMotion))
            }
    }

    /// Moves to the next or previous thing, round the ring.
    private func step(_ by: Int) {
        guard ready() else { return }
        send(choices.step(by, app: selection, at: Self.now, reduced: reduceMotion))
    }

    private func go(to index: Int) {
        guard ready() else { return }
        send(choices.go(to: index, app: selection, at: Self.now, reduced: reduceMotion))
    }

    /// Whether a key or VoiceOver may turn the ring: never one that is off, or under a finger.
    private func ready() -> Bool { usable && !(touching && turn.finger != nil) }

    private func send(_ value: Value?) {
        if let value { selection = value }
    }
}

/// One adjustable control: the ring's label and the chosen thing. SwiftUI gives an adjustable element no role on a Mac, so
/// there it is a slider, which VoiceOver says can be moved.
private struct OuroRingSpoken: ViewModifier {
    let label: String
    let names: [String]
    let chosen: Int?
    let step: (Int) -> Void
    let go: (Int) -> Void

    func body(content: Content) -> some View {
        #if os(macOS)
        content.accessibilityRepresentation {
            // With nothing chosen it is below the first thing.
            let none = -1.0
            Slider(value: Binding(get: { chosen.map(Double.init) ?? none }, set: { go(max(0, Int($0.rounded()))) }),
                   in: (chosen == nil ? none : 0)...Double(max(names.count - 1, 1)), step: 1) {
                Text(label)
            }
            .accessibilityValue(value)
            .accessibilityAdjustableAction(adjust)
        }
        #else
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(label))
            .accessibilityValue(value)
            .accessibilityAdjustableAction(adjust)
        #endif
    }

    private var value: Text { Text(chosen.map { names[$0] } ?? OuroSelectMetrics.emptyValue) }

    private func adjust(_ direction: AccessibilityAdjustmentDirection) {
        switch direction {
        case .increment: step(1)
        case .decrement: step(-1)
        @unknown default: break
        }
    }
}

/// Draws its content again on every frame while `moves` animates, with the time it is now. A `TimelineView` drew no frames in the
/// Mac tests' window, which nobody sees, so they couldn't watch the ring turn; an animation draws there too.
private struct OuroRingFrames<Content: View>: View, Animatable {
    var moves: Double
    @ViewBuilder let content: (Double) -> Content

    nonisolated var animatableData: Double {
        get { moves }
        set { moves = newValue }
    }

    var body: some View { content(Date.now.timeIntervalSinceReferenceDate) }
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
    var diameter: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let side = min(proposal.width ?? diameter, proposal.height ?? .infinity, diameter)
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

/// What a ring asks its app to choose, as data: each function that can choose returns the value to set, or nil. The app may take
/// a choice at once, late or never, so `app` is always what it has now. At rest the ring is on that.
struct OuroRingChoices<Value: Equatable> {
    private(set) var values: [Value]
    private(set) var turn: OuroRingTurn
    /// The last thing this tap, drag, flick or key press chose.
    private var last: Value?
    /// The last choice the ring and the app told each other of. A person can go back to what a slow app still has.
    private var told: Value
    /// Choices the app hasn't answered since the ring began to turn, which tells its answers from its own changes.
    private var pending: [Value] = []

    init(_ values: [Value], app: Value) {
        self.values = values
        told = app
        turn = OuroRingTurn(at: values.firstIndex(of: app) ?? 0, count: values.count)
    }

    mutating func land(angle: Double, at now: Double, touched: Double? = nil, on mark: Int? = nil) {
        last = nil
        turn.grab(angle: angle, at: now, touched: touched, on: mark)
    }

    mutating func drag(angle: Double, at touched: Double, moved: Double, app: Value) -> Value? {
        turn.follow(angle: angle, at: touched, moved: moved)
        // Under a finger the top is where the finger has it, whatever the time.
        return passed(turn.top(at: touched), app: app)
    }

    /// A thing reached the top. It is chosen when a finger or a flick brought it there.
    mutating func passed(_ index: Int, app: Value) -> Value? { turn.leads ? ask(index, app: app) : nil }

    mutating func lift(app: Value, at now: Double, touched: Double? = nil, reduced: Bool) -> Value? {
        turn.lift(at: now, touched: touched, reduced: reduced).flatMap { ask($0, app: app) }
    }

    /// The system took the touch away. A drag chooses the nearest thing, and a touch that wasn't one yet chooses nothing.
    mutating func lose(app: Value, at now: Double, reduced: Bool) -> Value? {
        guard turn.finger != nil else { return nil }
        let dragged = turn.leads
        let index = turn.lose(at: now, reduced: reduced)
        if dragged { return ask(index, app: app) }
        last = nil
        follow(app, at: now, reduced: reduced)
        return nil
    }

    /// Steps count from the choice before, even one the app hasn't taken yet.
    mutating func step(_ by: Int, app: Value, at now: Double, reduced: Bool) -> Value? {
        guard !values.isEmpty else { return nil }
        guard let from = values.firstIndex(of: last ?? app) else { return go(to: turn.destination, app: app, at: now, reduced: reduced) }
        return go(to: (from + by + values.count) % values.count, app: app, at: now, reduced: reduced)
    }

    mutating func go(to index: Int, app: Value, at now: Double, reduced: Bool) -> Value? {
        last = nil
        turn.go(to: index, at: now, reduced: reduced)
        return ask(index, app: app)
    }

    /// The app's selection changed. Its answer to a choice leaves the turn alone; a change of its own turns the ring there, once a
    /// finger on it has lifted.
    mutating func appChose(_ value: Value, at now: Double, reduced: Bool) {
        if let answered = pending.firstIndex(of: value) {
            pending.removeSubrange(...answered)
            if pending.isEmpty { told = value }
            if !turn.isAtRest { return }
        }
        pending = []
        told = value
        guard turn.finger == nil else { return }
        last = nil
        follow(value, at: now, reduced: reduced)
    }

    /// A move ran its course.
    mutating func ended(app: Value, at now: Double, reduced: Bool) -> Value? {
        let flicked = turn.coasted
        turn.rest()
        // A flick that ended with nothing drawn never showed its last thing at the top. The app gets a moment to answer.
        if flicked, let value = ask(turn.destination, app: app) {
            turn.wait(at: now, reduced: reduced)
            return value
        }
        last = nil
        pending = []
        follow(app, at: now, reduced: reduced)
        return nil
    }

    mutating func replace(_ values: [Value], app: Value) {
        let layout = turn.layout + 1
        self = OuroRingChoices(values, app: app)
        turn = OuroRingTurn(at: values.firstIndex(of: app) ?? 0, count: values.count, layout: layout)
    }

    mutating func disable(app: Value, at now: Double, reduced: Bool) {
        last = nil
        pending = []
        turn.go(to: values.firstIndex(of: app) ?? turn.destination, at: now, reduced: reduced)
    }

    /// The ring left the screen, so whatever it was doing is over.
    mutating func leave(app: Value) -> Value? {
        let leads = turn.leads
        turn.rest()
        let value = leads ? ask(turn.destination, app: app) : nil
        last = nil
        pending = []
        return value
    }

    /// Turns to what the app has, when the ring is or is going somewhere else, and ends a flick that would choose over it.
    private mutating func follow(_ app: Value, at now: Double, reduced: Bool) {
        if let index = values.firstIndex(of: app) {
            if turn.leads || index != turn.destination { turn.go(to: index, at: now, reduced: reduced) }
        } else if turn.leads {
            turn.go(to: turn.top(at: now), at: now, reduced: reduced)
        }
    }

    /// The value to ask the app for, once for each thing in turn.
    private mutating func ask(_ index: Int, app: Value) -> Value? {
        guard values.indices.contains(index) else { return nil }
        let value = values[index]
        let isNew = last.map { $0 != value } ?? (value != app || value != told)
        last = value
        guard isNew else { return nil }
        told = value
        pending.append(value)
        return value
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

    /// `touched` is the touch's own time, for when that isn't on the ring's clock: SwiftUI's touches carry times years from the
    /// clock's, and can arrive late (#772). A touch's times are only ever compared with each other.
    mutating func grab(angle: Double, at now: Double, touched: Double? = nil, on mark: Int? = nil) {
        caught = isTurning(at: now)
        landed = mark
        coasted = false
        dragged = false
        rotation = rotation(at: now)
        move = nil
        finger = OuroTurn.grab(rotation: rotation, angle: angle, at: touched ?? now)
    }

    /// `moved` is how far the finger is from where it landed, in points, and `touched` the touch's own time.
    mutating func follow(angle: Double, at touched: Double, moved: Double) {
        guard let turning = finger else { return }
        if moved >= OuroTurn.tapWithin { dragged = true }
        finger = OuroTurn.follow(turning, angle: angle, at: touched)
    }

    /// The finger lifts. The thing it chose, or nil when the ring coasts first.
    mutating func lift(at now: Double, touched: Double? = nil, reduced: Bool) -> Int? {
        guard let turning = finger else { return nil }
        guard dragged else {
            if caught { return lose(at: now, reduced: reduced) }
            rotation = turning.rotation
            let index = landed ?? OuroTurn.under(angle: turning.angle, rotation: rotation, count: count)
            go(to: index, at: now, reduced: reduced)
            return index
        }
        let release = OuroTurn.release(turning, at: touched ?? now, count: count, reduced: reduced)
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

    /// Stays where it is for as long as a move takes.
    mutating func wait(at now: Double, reduced: Bool) {
        move = Move(from: rotation, stopsAt: rotation, to: rotation, began: now, reduced: reduced)
    }

    mutating func rest() {
        rotation = OuroTurn.nearestStop(rotation: move?.to ?? finger?.rotation ?? rotation, count: max(count, 1))
        coasted = false
        finger = nil
        move = nil
    }
}
