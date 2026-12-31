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
/// ring. Pressing a reaction calls `onPress` once with its id, then shuts the ring.
public struct OuroReactionRing<Center: View>: View {
    private let label: String
    private let closeLabel: String
    private let open: Bool
    private let disabled: Bool
    private let reactions: [OuroReactionRingItem]
    private let center: Center
    private let onPress: (String) -> Void
    @State private var isOpen = false
    @State private var didAppear = false
    @FocusState private var focused: String?
    @AccessibilityFocusState private var spoken: String?
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.ouroReactionRingViewport) private var viewport
    @Environment(\.isEnabled) private var isEnabled
    @ScaledMetric(relativeTo: .body) private var disc = OuroReactionRingMetrics.disc
    @ScaledMetric(relativeTo: .body) private var radius = OuroReactionRingMetrics.radius
    @ScaledMetric(relativeTo: .body) private var emoji = OuroReactionRingMetrics.emoji
    @ScaledMetric(relativeTo: .body) private var centerSide = OuroReactionRingMetrics.centre
    @ScaledMetric(relativeTo: .body) private var target = OuroReactionRingMetrics.target
    @ScaledMetric(relativeTo: .body) private var gap = OuroReactionRingMetrics.gap

    public init(
        _ label: String,
        closeLabel: String = "Close",
        open: Bool = false,
        disabled: Bool = false,
        reactions: [OuroReactionRingItem],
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
        self.center = center()
        self.onPress = onPress
    }

    public var body: some View {
        let palette = OuroReactionRingPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        Button(action: toggle) {
            Image(systemName: "face.smiling")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Color(palette.icon))
                .frame(width: OuroReactionRingMetrics.button, height: OuroReactionRingMetrics.button)
                .background(Color(palette.buttonFill), in: Circle())
                .overlay { Circle().strokeBorder(Color(palette.buttonBorder), lineWidth: 1) }
                .overlay {
                    if focused == "opener" && isEnabled && !disabled {
                        Circle().strokeBorder(Color(palette.ring), lineWidth: 2).padding(-3)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .frame(width: OuroReactionRingMetrics.button, height: OuroReactionRingMetrics.button)
        .accessibilityLabel(label)
        .accessibilityExpanded(isOpen)
        .focused($focused, equals: "opener")
        .accessibilityFocused($spoken, equals: "opener")
        .disabled(disabled || !isEnabled)
        .popover(isPresented: $isOpen, attachmentAnchor: .rect(.bounds), arrowEdge: .leading) {
            presentation(palette)
                .presentationCompactAdaptation(.popover)
        }
        .onAppear {
            guard !didAppear else { return }
            didAppear = true
            isOpen = open && !disabled && isEnabled
        }
        .onChange(of: disabled || !isEnabled) { _, unavailable in
            if unavailable { isOpen = false }
        }
        .onChange(of: reactions) { before, after in
            guard isOpen, let focused,
                  before.contains(where: { $0.id == focused }),
                  !after.contains(where: { $0.id == focused && !$0.disabled }) else { return }
            moveFocusIntoRing()
        }
        .onChange(of: isOpen) { _, shown in
            Task { @MainActor in
                if shown {
                    try? await Task.sleep(for: .milliseconds(50))
                    guard isOpen else { return }
                    moveFocusIntoRing()
                } else if disabled || !isEnabled {
                    focused = nil
                    spoken = nil
                } else {
                    focused = "opener"
                    spoken = "opener"
                }
            }
        }
    }

    @ViewBuilder private func presentation(_ palette: OuroReactionRingPalette) -> some View {
        let panel = reactions.count > 10 || viewport.width < disc + OuroReactionRingMetrics.button + 2 * gap
            || viewport.height < disc + 2 * gap
        VStack(spacing: gap) {
            if panel {
                reactionPanel(palette)
            } else {
                reactionDisc(palette)
            }
        }
        .padding(gap)
        .background(Color(palette.discFill), in: RoundedRectangle(cornerRadius: OuroReactionRingMetrics.corner, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: OuroReactionRingMetrics.corner, style: .continuous)
                .strokeBorder(Color(palette.discBorder), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
        .accessibilityAction(.escape) { close() }
        .onKeyPress(.escape) { close(); return .handled }
        .accessibilitySortPriority(1)
    }

    private func reactionDisc(_ palette: OuroReactionRingPalette) -> some View {
        ZStack {
            Circle().fill(Color(palette.discFill))
            center
                .frame(width: centerSide, height: centerSide)
                .accessibilityHidden(true)
            ForEach(Array(reactions.enumerated()), id: \.element.id) { index, reaction in
                let place = OuroReactionRingMetrics.place(index: index, count: reactions.count)
                reactionButton(reaction, palette)
                    .position(
                        x: disc / 2 + CGFloat(place.x) * radius,
                        y: disc / 2 + CGFloat(place.y) * radius
                    )
            }
        }
        .overlay(alignment: .topTrailing) {
            closeButton(palette)
                .offset(x: gap, y: -gap)
                .accessibilitySortPriority(-1)
        }
        .frame(width: disc, height: disc)
        .accessibilitySortPriority(2)
    }

    private func reactionPanel(_ palette: OuroReactionRingPalette) -> some View {
        let columns = [GridItem(.adaptive(minimum: target), spacing: gap)]
        return ScrollView {
            LazyVGrid(columns: columns, spacing: gap) {
                ForEach(reactions) { reaction in reactionButton(reaction, palette) }
                closeButton(palette)
                    .accessibilitySortPriority(-1)
            }
            .frame(maxWidth: .infinity)
            .padding(gap)
        }
        .frame(maxWidth: min(OuroReactionRingMetrics.panelWidth, max(0, viewport.width - 2 * gap)))
        .frame(maxHeight: min(OuroReactionRingMetrics.panelHeight, max(0, viewport.height - 2 * gap)))
    }

    private func reactionButton(_ reaction: OuroReactionRingItem, _ palette: OuroReactionRingPalette) -> some View {
        Button {
            guard !reaction.disabled else { return }
            onPress(reaction.id)
            close()
        } label: {
            Text(reaction.emoji)
                .font(.system(size: emoji))
                .frame(width: target, height: target)
                .background {
                    if reaction.mine { Circle().fill(Color(palette.mineFill)) }
                }
                .contentShape(Circle())
                .accessibilityHidden(true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(reaction.label)
        .accessibilityAddTraits(reaction.mine ? .isSelected : [])
        .overlay {
            if focused == reaction.id && !reaction.disabled {
                Circle().strokeBorder(Color(palette.ring), lineWidth: 2).padding(-3)
            }
        }
        .focused($focused, equals: reaction.id)
        .accessibilityFocused($spoken, equals: reaction.id)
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
        .buttonStyle(.plain)
        .accessibilityLabel(closeLabel)
        .overlay {
            if focused == "close" {
                Circle().strokeBorder(Color(palette.ring), lineWidth: 2).padding(-3)
            }
        }
        .focused($focused, equals: "close")
        .accessibilityFocused($spoken, equals: "close")
    }

    private func toggle() { if !disabled && isEnabled { isOpen.toggle() } }
    private func close() { isOpen = false }

    private func moveFocusIntoRing() {
        let first = reactions.first(where: { $0.mine && !$0.disabled })
            ?? reactions.first(where: { !$0.disabled })
        focused = first?.id ?? "close"
        spoken = first?.id ?? "close"
    }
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
        ring = OuroColor.push(OuroInk.r(colors.ring), against: disc, to: graphic, alsoAgainst: page)
    }
}

package struct OuroReactionRingViewportKey: EnvironmentKey {
    package static let defaultValue = CGSize(width: 1024, height: 768)
}

package extension EnvironmentValues {
    var ouroReactionRingViewport: CGSize {
        get { self[OuroReactionRingViewportKey.self] }
        set { self[OuroReactionRingViewportKey.self] = newValue }
    }
}
