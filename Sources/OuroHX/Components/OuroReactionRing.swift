import SwiftUI

/// One choice in an ``OuroReactionRing``.
public struct OuroReactionRingItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: String
    public let emoji: String
    public let mine: Bool
    public let disabled: Bool

    public init(id: String, label: String, emoji: String, mine: Bool, disabled: Bool) {
        OuroAccessibleName.check(label, as: "OuroReactionRingItem's label")
        self.id = id
        self.label = label
        self.emoji = emoji
        self.mine = mine
        self.disabled = disabled
    }
}

/// A round button that opens a ring of reactions over the page.
///
/// The button's `open` value is read only the first time this view appears. After that, the person opens and shuts the
/// ring, and `onOpenChange` hears each time. Pressing a reaction calls `onPress` once with its id, then shuts the ring.
public struct OuroReactionRing<Center: View>: View {
    private typealias Focus = OuroReactionRingFocus

    private let label: String
    private let closeLabel: String
    private let open: Bool
    private let disabled: Bool
    private let reactions: [OuroReactionRingItem]
    private let center: Center
    private let onOpenChange: ((Bool) -> Void)?
    private let onPress: (String) -> Void
    @State private var isOpen = false
    @State private var didAppear = false
    @State private var position = CGRect.zero
    @FocusState private var focused: Focus?
    @AccessibilityFocusState private var spoken: Focus?
    @State private var focusReturn = OuroFocusReturn()
    @State private var surface = OuroOpenSurface()
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.self) private var environment
    @Environment(\.layoutDirection) private var direction
    @Environment(\.displayScale) private var displayScale
    @Environment(\.isEnabled) private var isEnabled
    @State private var ownPlace = OuroReactionRingPlace()
    /// The open ring is a disc around its button, which its Close stands in for, and not a panel.
    @State private var showsDisc = false
    @State private var window = OuroWeakWindow()
    @State private var ringFocus = OuroReactionRingAdvance()
    @ScaledMetric(relativeTo: .body) private var textSize: CGFloat = 100
    private var assistivePress: ((String) -> Void)?
    private var givenPlace: OuroReactionRingPlace?
    private var place: OuroReactionRingPlace { givenPlace ?? ownPlace }

    // Text smaller than usual would push neighbouring reactions into each other's 44 points.
    private var scale: CGFloat { max(1, textSize / 100) }
    private var disc: CGFloat { OuroReactionRingMetrics.disc * scale }
    private var radius: CGFloat { OuroReactionRingMetrics.radius * scale }
    private var emoji: CGFloat { OuroReactionRingMetrics.emoji * scale }
    private var centerSide: CGFloat { OuroReactionRingMetrics.centre * scale }
    private var target: CGFloat { OuroReactionRingMetrics.target * scale }
    private var gap: CGFloat { OuroReactionRingMetrics.gap * scale }

    public init(
        _ label: String,
        closeLabel: String = "Close",
        open: Bool = false,
        disabled: Bool = false,
        reactions: [OuroReactionRingItem],
        onOpenChange: ((Bool) -> Void)? = nil,
        @ViewBuilder center: () -> Center,
        onPress: @escaping (String) -> Void
    ) {
        OuroAccessibleName.check(label, as: "OuroReactionRing's label")
        OuroAccessibleName.check(closeLabel, as: "OuroReactionRing's closeLabel")
        self.label = label
        self.closeLabel = closeLabel
        self.open = open
        self.disabled = disabled
        self.reactions = reactions
        self.onOpenChange = onOpenChange
        self.center = center()
        self.onPress = onPress
    }

    /// What hears a press that came through the accessibility API, instead of `onPress`.
    package func onAssistivePress(_ press: @escaping (String) -> Void) -> Self {
        var ring = self
        ring.assistivePress = press
        return ring
    }

    /// Keeps the person's place in an open ring in `place`, for when the ring's view is made again elsewhere.
    package func keepingPlace(in place: OuroReactionRingPlace) -> Self {
        var ring = self
        ring.givenPlace = place
        return ring
    }

    public var body: some View {
        let _ = surface.close = { [isOpen = $isOpen] in isOpen.wrappedValue = false }
        let _ = surface.giveBack = giveBack
        let palette = OuroReactionRingPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        Button(action: toggle) {
            Image(systemName: "face.smiling")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Color(palette.icon))
                .frame(width: OuroReactionRingMetrics.button, height: OuroReactionRingMetrics.button)
                .background(Color(palette.buttonFill), in: Circle())
                .overlay { Circle().strokeBorder(Color(palette.buttonBorder), lineWidth: 1) }
                .overlay {
                    if focused == .opener && isEnabled && !disabled {
                        Circle().strokeBorder(Color(palette.ring), lineWidth: 2).padding(-3)
                    }
                }
                .contentShape(Circle())
                .opacity(isOpen && showsDisc ? 0 : disabled || !isEnabled ? 0.5 : 1)
        }
        .buttonStyle(.ouroPress)
        .ouroReturnPresses(toggle)
        .frame(width: OuroReactionRingMetrics.button, height: OuroReactionRingMetrics.button)
        .accessibilityLabel(label)
        .accessibilityValue(isOpen ? Text("Expanded") : Text("Collapsed"))
        .focused($focused, equals: .opener)
        .accessibilityFocused($spoken, equals: .opener)
        .disabled(disabled || !isEnabled)
        .accessibilityHidden(isOpen)
        .background {
            OuroReactionRingPopup(isPresented: isOpen, openerEnabled: !disabled && isEnabled, label: label, position: position, focus: ringFocus, opened: opened, enter: takeFocus, escape: surface.escape, close: close) { opener in
                presentation(palette, opener: opener)
                    .environment(\.self, environment)
            }
        }
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { position = $0 }
        .onAppear {
            guard !didAppear else { return }
            didAppear = true
            isOpen = open && !disabled && isEnabled
        }
        .onChange(of: disabled || !isEnabled) { _, unavailable in
            if unavailable { isOpen = false }
        }
        .onChange(of: reactions) { _, after in
            guard isOpen else { return }
            for position in [focused, spoken] {
                if case let .reaction(id)? = position,
                   !after.contains(where: { Array($0.id.utf8) == id && !$0.disabled }) {
                    takeFocus()
                    break
                }
            }
        }
        .onChange(of: focused) { _, now in
            // An app that asks for focus on an open ring means the ring, and its button is behind it.
            if now == .opener, isOpen { takeFocus() }
        }
        .onChange(of: isOpen) { _, shown in
            if shown { focusReturn.remember(forRing: true) } else { (place.focused, place.spoken) = (nil, nil) }
            onOpenChange?(shown)
        }
    }

    private func presentation(_ palette: OuroReactionRingPalette, opener: CGRect) -> some View {
        GeometryReader { safe in
            GeometryReader { proxy in
                let placement = OuroReactionRingPlacement(
                    window: proxy.size, safe: safe.safeAreaInsets, opener: opener, disc: disc, gap: gap,
                    count: reactions.count, rightToLeft: direction == .rightToLeft
                )
                ZStack(alignment: .topLeading) {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture(perform: close)
                        .accessibilityHidden(true)
                    if let frame = placement.disc {
                        reactionDisc(palette)
                            .position(x: frame.midX, y: frame.midY)
                        closeButton(palette)
                            .position(x: placement.opener.midX, y: placement.opener.midY)
                            .accessibilitySortPriority(-1)
                    } else {
                        reactionPanel(palette, frame: placement.panel)
                            .position(x: placement.panel.midX, y: placement.panel.midY)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(label)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape) { surface.escape() }
                .onKeyPress(.escape) { surface.escape(); return .handled }
                // A Mac sends Shift+Tab as a character of its own. A held Tab stays in the ring too.
                .onKeyPress(keys: [.tab, "\u{19}"], phases: [.down, .repeat]) { key in
                    moveFocus(backward: key.modifiers.contains(.shift) || key.key == "\u{19}")
                    return .handled
                }
                .onChange(of: focused) { _, now in
                    if let now, now != .opener { place.focused = now }
                }
                .onChange(of: spoken) { _, now in
                    if let now, now != .opener { place.spoken = now }
                }
                .onChange(of: placement.disc != nil, initial: true) { before, now in
                    showsDisc = now
                    if before != now { takeFocus() }
                }
            }
            .ignoresSafeArea()
        }
        // Clockwise is clockwise in every language, and the button is where it is on the glass.
        .environment(\.layoutDirection, .leftToRight)
        .ouroWindow(of: surface)
        .onAppear {
            surface.overPage = true
            surface.enter = takeFocus
            surface.open()
        }
        .background {
            // Escape shuts whatever is on top, and Close only its own ring.
            Button("", action: surface.escape).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true).focusable(false)
        }
        .task { takeFocus() }
        .onDisappear {
            let over = surface.covering(in: window.value)
            surface.closed()
            if let over {
                over.enter()
            } else if disabled || !isEnabled {
                focused = nil
                spoken = nil
            } else {
                focusReturn.restore()
                focused = .opener
                spoken = .opener
            }
        }
    }

    private func reactionDisc(_ palette: OuroReactionRingPalette) -> some View {
        ZStack {
            Circle().fill(Color(palette.discFill))
            center
                .environment(\.layoutDirection, direction)
                .frame(width: centerSide, height: centerSide)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
                .disabled(true)
            ForEach(Array(reactions.enumerated()), id: \.element.identity) { index, reaction in
                let place = OuroReactionRingMetrics.place(index: index, count: reactions.count)
                reactionButton(reaction, palette)
                    .position(
                        x: disc / 2 + CGFloat(place.x) * radius,
                        y: disc / 2 + CGFloat(place.y) * radius
                    )
            }
        }
        .frame(width: disc, height: disc)
        .overlay { Circle().strokeBorder(Color(palette.discBorder), lineWidth: 1) }
        .contentShape(Circle())
        .onTapGesture {}
    }

    private func reactionPanel(_ palette: OuroReactionRingPalette, frame: CGRect) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                // Every reaction is drawn, or focus couldn't go to one that is out of view.
                OuroReactionFlow(spacing: gap, scale: displayScale) {
                    ForEach(reactions, id: \.identity) { reaction in
                        reactionButton(reaction, palette).id(Focus.reaction(reaction.identity))
                    }
                    closeButton(palette)
                        .accessibilitySortPriority(-1)
                        .id(Focus.close)
                }
                .frame(maxWidth: .infinity)
                .padding(gap)
            }
            .onChange(of: focused) { _, now in
                if let now, now != .opener { scroll.scrollTo(now) }
            }
        }
        .environment(\.layoutDirection, direction)
        .frame(width: frame.width, height: frame.height)
        .background(Color(palette.discFill), in: RoundedRectangle(cornerRadius: OuroReactionRingMetrics.corner, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: OuroReactionRingMetrics.corner, style: .continuous)
                .strokeBorder(Color(palette.discBorder), lineWidth: 1)
        }
        .contentShape(Rectangle())
        .onTapGesture {}
    }

    private func reactionButton(_ reaction: OuroReactionRingItem, _ palette: OuroReactionRingPalette) -> some View {
        Button {
            press(reaction)
        } label: {
            Text(reaction.emoji)
                .font(.system(size: emoji))
                .frame(width: max(44, target), height: max(44, target))
                .contentShape(Circle())
                .opacity(reaction.disabled ? 0.5 : 1)
                .accessibilityHidden(true)
        }
        .buttonStyle(OuroReactionStyle(mine: reaction.mine, disabled: reaction.disabled, palette: palette))
        .ouroReturnPresses { press(reaction) }
        .accessibilityAction { press(reaction, assistive: true) }
        .accessibilityLabel(reaction.label)
        .accessibilityAddTraits(reaction.mine ? .isSelected : [])
        .overlay {
            if focused == .reaction(reaction.identity) && !reaction.disabled {
                Circle().strokeBorder(Color(palette.ring), lineWidth: 2).padding(-3)
            }
        }
        .focused($focused, equals: .reaction(reaction.identity))
        .accessibilityFocused($spoken, equals: .reaction(reaction.identity))
        .disabled(reaction.disabled)
    }

    private func closeButton(_ palette: OuroReactionRingPalette) -> some View {
        Button(action: close) {
            Image(systemName: "xmark")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color(palette.icon))
                .frame(width: OuroReactionRingMetrics.button, height: OuroReactionRingMetrics.button)
                .background(Color(palette.buttonFill), in: Circle())
                .overlay { Circle().strokeBorder(Color(palette.buttonBorder), lineWidth: 1) }
        }
        .buttonStyle(.ouroPress)
        .ouroReturnPresses(close)
        .accessibilityLabel(closeLabel)
        .overlay {
            if focused == .close {
                Circle().strokeBorder(Color(palette.ring), lineWidth: 2).padding(-3)
            }
        }
        .focused($focused, equals: .close)
        .accessibilityFocused($spoken, equals: .close)
    }

    /// A dialog that opened over the ring has shut, and what had focus in the ring is gone.
    private func giveBack(in window: OuroOpenSurface.PlatformWindow?) {
        guard window == nil || window === self.window.value else { return }
        if isOpen {
            takeFocus()
        } else if disabled || !isEnabled {
            ringFocus.advance()
        } else {
            focused = .opener
            spoken = .opener
        }
    }

    private func toggle() { if !disabled && isEnabled { isOpen.toggle() } }
    private func close() { isOpen = false }

    private func opened(in window: OuroOpenSurface.PlatformWindow) {
        self.window.value = window
        #if os(macOS)
        focusReturn.opened(in: window)
        #endif
    }

    private func press(_ reaction: OuroReactionRingItem, assistive: Bool = false) {
        guard isOpen, isEnabled, !disabled, !reaction.disabled else { return }
        close()
        if assistive, let assistivePress { assistivePress(reaction.id) } else { onPress(reaction.id) }
    }

    /// Puts the keyboard's focus and VoiceOver each back where it was in the ring, or on the person's own reaction, the first
    /// one or Close. The disc, the panel and a ring made again are new views, so what had focus is a new one too.
    private func takeFocus() {
        let (focus, voice) = (place.focused, place.spoken)
        Task {
            try? await Task.sleep(for: .milliseconds(50))
            guard isOpen else { return }
            let usable = reactions.filter { !$0.disabled }
            let first = (usable.first(where: \.mine) ?? usable.first).map { Focus.reaction($0.identity) } ?? .close
            func still(_ kept: Focus) -> Focus { kept == .close || usable.contains { .reaction($0.identity) == kept } ? kept : first }
            focused = still(focus ?? voice ?? first)
            spoken = still(voice ?? focus ?? first)
        }
    }

    private func moveFocus(backward: Bool) {
        let order = reactions.filter { !$0.disabled }.map { Focus.reaction($0.identity) } + [.close]
        let index = focused.flatMap { order.firstIndex(of: $0) } ?? (backward ? 0 : order.count - 1)
        focused = order[(index + (backward ? order.count - 1 : 1)) % order.count]
    }
}

enum OuroReactionRingFocus: Hashable {
    case opener, close
    case reaction([UInt8])
}

/// Where the keyboard's focus and VoiceOver are in an open ring.
@MainActor package final class OuroReactionRingPlace {
    var focused: OuroReactionRingFocus?
    var spoken: OuroReactionRingFocus?

    package init() {}
}

/// Moves focus to the control after a button that can't take it.
@MainActor final class OuroReactionRingAdvance {
    var advance: () -> Void = {}
}

@MainActor private final class OuroWeakWindow {
    weak var value: OuroOpenSurface.PlatformWindow?
}

/// A reaction that shrinks while it's held, as every button here does, and whose fill deepens, which is all that shows
/// with Reduce Motion.
private struct OuroReactionStyle: ButtonStyle {
    let mine: Bool
    let disabled: Bool
    let palette: OuroReactionRingPalette

    func makeBody(configuration: Configuration) -> some View {
        OuroPressStyle().makeBody(configuration: configuration)
            .background {
                if configuration.isPressed {
                    Circle().fill(Color(mine ? palette.minePressedFill : palette.pressedFill))
                } else if mine {
                    Circle().fill(Color(palette.mineFill)).opacity(disabled ? 0.5 : 1)
                }
            }
    }
}

private extension OuroReactionRingItem {
    var identity: [UInt8] { Array(id.utf8) }
}

/// Metrics every ``OuroReactionRing`` shares, as data.
public enum OuroReactionRingMetrics {
    public static let button: CGFloat = 44
    public static let disc: CGFloat = 224
    public static let radius: CGFloat = 82
    public static let gap: CGFloat = 8
    public static let centre: CGFloat = 44
    public static let target: CGFloat = 50
    public static let emoji: CGFloat = 30
    public static let panelWidth: CGFloat = 400
    public static let panelHeight: CGFloat = 500
    static let corner: CGFloat = 24

    /// One reaction's position, using core's shared turn arithmetic.
    public static func place(index: Int, count: Int) -> (angle: Double, x: Double, y: Double) {
        OuroTurn.place(index: index, count: count)
    }
}

struct OuroReactionRingPalette {
    let icon: Color.Resolved
    let buttonFill: Color.Resolved
    let buttonBorder: Color.Resolved
    let discFill: Color.Resolved
    let discBorder: Color.Resolved
    let mineFill: Color.Resolved
    let minePressedFill: Color.Resolved
    let pressedFill: Color.Resolved
    let ring: Color.Resolved

    init(style: OuroHXStyle) {
        let colors = style.colors
        let page = OuroInk.r(colors.background)
        let disc = OuroInk.r(colors.popover)
        let graphic = style.contrast == .increased ? OuroColor.increasedLineContrast : 3
        icon = OuroInk.readable(OuroInk.r(colors.foreground), on: disc, style)
        buttonFill = disc
        buttonBorder = OuroColor.push(OuroInk.r(colors.border), against: disc, to: graphic, alsoAgainst: page)
        discFill = disc
        discBorder = buttonBorder
        mineFill = OuroColor.push(OuroInk.r(colors.accent), against: disc, to: graphic, alsoAgainst: page)
        minePressedFill = OuroColor.mix(mineFill, OuroInk.r(colors.foreground), 0.2)
        pressedFill = OuroColor.mix(disc, OuroInk.r(colors.foreground), 0.12)
        ring = OuroColor.push(OuroInk.r(colors.ring), against: disc, to: graphic, alsoAgainst: page)
    }
}
