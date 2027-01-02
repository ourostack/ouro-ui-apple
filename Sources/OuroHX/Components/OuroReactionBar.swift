public import SwiftUI

/// One reaction on a message: an emoji, how many chose it and whether the person did, as web's `Reaction`.
public struct OuroReaction: Identifiable, Hashable, Sendable {
    /// What `onReact` is called with, and what identifies the reaction ("like", "party").
    public let key: String
    public let emoji: String
    /// What VoiceOver and the tooltip call it ("Like"); the key when none is given.
    public let name: String
    public let count: Int
    /// Whether the person's own reaction is among the count.
    public let mine: Bool
    /// Words for the tooltip in place of the name, such as who reacted.
    public let tooltip: String?
    public var id: String { key }

    public init(key: String, emoji: String, name: String? = nil, count: Int = 0, mine: Bool = false, tooltip: String? = nil) {
        OuroAccessibleName.check(name ?? key, as: "OuroReaction's name")
        self.key = key
        self.emoji = emoji
        self.name = name ?? key
        self.count = count
        self.mine = mine
        self.tooltip = tooltip
    }
}

/// The resolved colours of a reaction bar as seen. A pill's count reads at 5:1 on its fill (7:1 under increased
/// contrast), core claim `contrast.text`; the person's own is tinted and edged in the primary colour, and its edge and
/// the focus ring are graphics, so each reads at 3:1 (WCAG 1.4.11).
public struct OuroReactionBarPalette: Sendable {
    public var fill: Color.Resolved
    public var label: Color.Resolved
    public var edge: Color.Resolved
    public var mineFill: Color.Resolved
    public var mineLabel: Color.Resolved
    public var mineEdge: Color.Resolved
    public var ring: Color.Resolved
    public var surface: Color.Resolved

    public init(style: OuroHXStyle) {
        if let pair = style.onFill {
            // The person's own is a surface, and the others are an edge on the fill.
            (surface, label, edge, ring) = (pair.surface, pair.words, pair.words, pair.words)
            fill = Color.Resolved(red: 0, green: 0, blue: 0, opacity: 0)
            (mineFill, mineLabel, mineEdge) = (pair.words, pair.surface, pair.words)
            return
        }
        let c = style.colors
        let page = OuroInk.r(c.background)
        let graphic = style.contrast == .increased ? OuroColor.increasedLineContrast : 3
        surface = page
        fill = OuroInk.r(c.muted)
        label = OuroInk.readable(OuroInk.r(c.foreground), on: fill, style)
        edge = OuroColor.push(OuroInk.r(c.border), against: page, to: style.contrast == .increased ? graphic : 1.2)
        mineFill = OuroInk.tint(OuroInk.r(c.primary), over: page, 0.15)
        mineLabel = OuroInk.readable(OuroInk.r(c.foreground), on: mineFill, style)
        mineEdge = OuroColor.push(OuroInk.r(c.primary), against: mineFill, to: graphic, alsoAgainst: page)
        ring = OuroColor.push(OuroInk.r(c.ring), against: page, to: graphic)
    }
}

/// Metrics and wording every ``OuroReactionBar`` shares, as data.
public enum OuroReactionBarMetrics {
    public static let defaultLabel = "Reactions"
    public static let defaultMineLabel = "including you"
    public static let defaultMoreLabel = "Add reaction"
    /// The drawn pill's height.
    public static let pillHeight: CGFloat = 30
    public static let spacing: CGFloat = 6

    /// A reaction's touch target: 44 points to touch (core claim `target.touch`), the pill's own with a pointer.
    public static func targetHeight(_ input: OuroInput) -> CGFloat { input == .touch ? 44 : pillHeight }

    /// What VoiceOver reads for a reaction: its name and count ("Like, 3"), and for a read-only one the person's own
    /// is said ("Like, 3, including you").
    public static func name(_ reaction: OuroReaction, readOnly: Bool, mineLabel: String = defaultMineLabel) -> String {
        var words = reaction.count > 0 ? "\(reaction.name), \(reaction.count)" : reaction.name
        if readOnly && reaction.mine { words += ", \(mineLabel)" }
        return words
    }

    /// What VoiceOver hears after a press, which the app answers by adding or taking back the person's reaction.
    public static func announcement(for reaction: OuroReaction) -> String {
        reaction.mine ? "Removed \(reaction.name)" : "Added \(reaction.name)"
    }

    /// The reactions shown: those with counts in the order given, then each quick one not already among them.
    public static func shown(_ reactions: [OuroReaction], quick: [OuroReaction]) -> [OuroReaction] {
        let present = Set(reactions.map(\.key))
        return reactions + quick.filter { !present.contains($0.key) }
    }
}

private struct OuroReactionFlow: Layout {
    var spacing: CGFloat
    var scale: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(width: bounds.width, subviews)
        for (subview, frame) in zip(subviews, result.frames) {
            subview.place(
                at: CGPoint(x: OuroMessageMetrics.snap(bounds.minX + frame.minX, scale: scale), y: OuroMessageMetrics.snap(bounds.minY + frame.minY, scale: scale)),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let measured = subview.sizeThatFits(.unspecified)
            let size = CGSize(
                width: OuroMessageMetrics.snapUp(measured.width, scale: scale),
                height: OuroMessageMetrics.snapUp(measured.height, scale: scale)
            )
            if x > 0 && x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return (CGSize(width: widest, height: y + rowHeight), frames)
    }
}

/// Ouro HX's reactions to a message: each one's emoji and how many chose it, with the person's own pressed and
/// tinted, and quick reactions to add with a single press, web's `ReactionBar`.
///
/// ```swift
/// OuroReactionBar(reactions: message.reactions, quick: quickReactions, onReact: { toggle($0, on: message) })
/// OuroReactionBar(reactions: message.reactions, onReact: react, onMore: { pickerOpen = true })
/// ```
///
/// Pressing a reaction calls `onReact` with its key, so the app adds the person's reaction or takes it back; it
/// feels a selection tick and VoiceOver hears "Added Like" or "Removed Like". Each is a toggle button, selected when
/// it is the person's own, that VoiceOver names with its count ("Like, 3"). Without `onReact` the reactions are
/// read-only text; with nothing to show it draws nothing. `onMore` adds an "Add reaction" button at the end that
/// opens the app's own picker. `disabledReason` keeps the counts and says why reacting is off, to VoiceOver as a hint.
/// Use ``OuroSegmentedControl`` instead for a choice between options, and ``OuroBadge`` for a single count. Put it in
/// ``OuroMessage``'s `footer`.
public struct OuroReactionBar: View {
    let reactions: [OuroReaction]
    let quick: [OuroReaction]
    let label: String
    let mineLabel: String
    let moreLabel: String
    let disabledReason: String?
    let onReact: ((String) -> Void)?
    let onMore: (() -> Void)?
    let moreOpen: Bool
    @State private var reacted = 0
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.ouroOnFill) private var onFill
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var scale
    @ScaledMetric(relativeTo: .body) private var emojiSide: CGFloat = 24

    public init(
        reactions: [OuroReaction],
        quick: [OuroReaction] = [],
        label: String = OuroReactionBarMetrics.defaultLabel,
        mineLabel: String = OuroReactionBarMetrics.defaultMineLabel,
        moreLabel: String = OuroReactionBarMetrics.defaultMoreLabel,
        disabledReason: String? = nil,
        onReact: ((String) -> Void)? = nil,
        onMore: (() -> Void)? = nil,
        moreOpen: Bool = false
    ) {
        OuroAccessibleName.check(label, as: "OuroReactionBar's label")
        if onReact != nil, onMore != nil { OuroAccessibleName.check(moreLabel, as: "OuroReactionBar's moreLabel") }
        self.reactions = reactions
        self.quick = quick
        self.label = label
        self.mineLabel = mineLabel
        self.moreLabel = moreLabel
        self.disabledReason = disabledReason
        self.onReact = onReact
        self.onMore = onMore
        self.moreOpen = moreOpen
    }

    public var body: some View {
        let shown = onReact == nil ? reactions : OuroReactionBarMetrics.shown(reactions, quick: quick)
        if shown.isEmpty {
            EmptyView()
        } else {
            let palette = OuroReactionBarPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast, onFill: onFill))
            OuroReactionFlow(spacing: OuroReactionBarMetrics.spacing, scale: scale) {
                ForEach(shown) { reaction in pill(reaction, palette) }
                if onReact != nil, let onMore { more(onMore, palette) }
            }
            .ouroHaptic(.selected, trigger: reacted)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text(label))
        }
    }

    private func face(_ reaction: OuroReaction, _ palette: OuroReactionBarPalette) -> some View {
        let emoji = reaction.emoji
        return HStack(spacing: 4) {
            // Drawn on a Canvas rather than Text so Apple Color Emoji scales with Dynamic Type without leaking a
            // decorative StaticText node into Accessibility Audit's text-clipping and contrast passes.
            Canvas { context, size in
                context.draw(Text(emoji).font(.body), at: CGPoint(x: size.width / 2, y: size.height / 2))
            }
            .frame(width: emojiSide, height: emojiSide)
            .accessibilityHidden(true)
            if reaction.count > 0 {
                Text("\(reaction.count)")
                    .font(.footnote.weight(.medium).monospacedDigit())
                    .foregroundStyle(Color(reaction.mine ? palette.mineLabel : palette.label))
                    .fixedSize()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .frame(minHeight: OuroReactionBarMetrics.pillHeight)
        .background(Color(reaction.mine ? palette.mineFill : palette.fill), in: Capsule(style: .continuous))
        .overlay { Capsule(style: .continuous).strokeBorder(Color(reaction.mine ? palette.mineEdge : palette.edge), lineWidth: reaction.mine ? 1.5 : 1) }
    }

    @ViewBuilder
    private func pill(_ reaction: OuroReaction, _ palette: OuroReactionBarPalette) -> some View {
        if let onReact {
            Button {
                guard disabledReason == nil else { return }
                OuroAnnounce.post(OuroReactionBarMetrics.announcement(for: reaction), priority: .default)
                reacted += 1
                onReact(reaction.key)
            } label: {
                face(reaction, palette)
                    .modifier(OuroOnFillMarks(shape: Capsule(style: .continuous), edge: onFill == nil ? nil : reaction.mine ? palette.mineLabel : palette.label, onFill: onFill))
                    .frame(minWidth: OuroReactionBarMetrics.targetHeight(.current), minHeight: OuroReactionBarMetrics.targetHeight(.current))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.ouroPress)
            .focusEffectDisabled(onFill != nil)
            .help(disabledReason ?? reaction.tooltip ?? reaction.name)
            .accessibilityLabel(Text(OuroReactionBarMetrics.name(reaction, readOnly: false)))
            .accessibilityHint(Text(disabledReason ?? ""))
            .accessibilityAddTraits(reaction.mine ? .isSelected : [])
        } else {
            face(reaction, palette)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(OuroReactionBarMetrics.name(reaction, readOnly: true, mineLabel: mineLabel)))
                .accessibilityAddTraits(.isStaticText)
        }
    }

    private func more(_ action: @escaping () -> Void, _ palette: OuroReactionBarPalette) -> some View {
        Button(action: action) {
            Image(systemName: "face.smiling")
                .font(.body)
                .foregroundStyle(Color(palette.label))
                .padding(.horizontal, 10)
                .frame(minHeight: OuroReactionBarMetrics.pillHeight)
                .background(Color(palette.fill), in: Capsule(style: .continuous))
                .overlay { Capsule(style: .continuous).strokeBorder(Color(palette.edge), lineWidth: 1) }
                .modifier(OuroOnFillMarks(shape: Capsule(style: .continuous), edge: onFill == nil ? nil : palette.label, onFill: onFill))
                .frame(minWidth: OuroReactionBarMetrics.targetHeight(.current), minHeight: OuroReactionBarMetrics.targetHeight(.current))
                .contentShape(Rectangle())
        }
        .buttonStyle(.ouroPress)
            .focusEffectDisabled(onFill != nil)
        .help(moreLabel)
        .accessibilityLabel(Text(moreLabel))
        .accessibilityValue(Text(moreOpen ? "Expanded" : "Collapsed"))
    }
}
