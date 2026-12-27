public import SwiftUI

/// How an ``OuroEmptyState`` lines up: `center` for a page or panel, `leading` with the text around it.
public enum OuroEmptyStateAlignment: Sendable { case center, leading }

/// `plain`, the default, sits open on the page the way Apple's `ContentUnavailableView` does; `outline` draws a dashed
/// edge around the empty area, for a drop zone or a slot that something will fill.
public enum OuroEmptyStateVariant: Sendable { case outline, plain }

/// The resolved colours of an empty state as seen; its words read at 5:1 (7:1 under increased contrast).
public struct OuroEmptyStatePalette: Sendable {
    public var title: Color.Resolved
    public var description: Color.Resolved
    public var icon: Color.Resolved
    public var iconWell: Color.Resolved
    public var border: Color.Resolved
    public var surface: Color.Resolved

    public init(style: OuroHXStyle) {
        let c = style.colors
        surface = OuroInk.r(c.background)
        title = OuroInk.readable(OuroInk.r(c.foreground), on: surface, style)
        description = OuroInk.readable(OuroInk.r(c.mutedForeground), on: surface, style)
        iconWell = OuroInk.r(c.muted)
        // The symbol is quiet, the secondary colour, with or without an action, as ContentUnavailableView draws it,
        // and drawn in one tone at the words' contrast.
        icon = OuroInk.readable(OuroInk.r(c.mutedForeground), on: surface, style)
        border = OuroColor.push(OuroInk.r(c.border), against: surface, to: OuroColor.increasedLineContrast)
    }
}

/// What a list, search or page shows when it has nothing in it: an icon, a title that says what is empty, a sentence
/// on what to do, and the action that does it. Web's `Empty`.
///
/// ```swift
/// OuroEmptyState("No recipes yet", systemImage: "book", description: "Start by creating your first recipe.") {
///     OuroButton("Create recipe") { create() }
/// }
/// ```
///
/// An app's own picture (a mascot, an illustration) takes the symbol's place through `media`, web's `EmptyMedia`:
///
/// ```swift
/// OuroEmptyState("No pals yet", media: Image("PalSleepy").resizable().scaledToFit().frame(height: 120),
///                description: "Share your link and your pals show up here.")
/// ```
///
/// The media keeps the size you give it and rises in first; it gets no bounce, which only a symbol has.
///
/// The title is a VoiceOver heading; the icon or media is decorative and hidden from VoiceOver. Everything wraps at large text
/// sizes, and at the accessibility sizes the action spans the width.
public struct OuroEmptyState<Action: View>: View {
    private let title: String
    private let systemImage: String?
    /// An app's own picture in the symbol's place. Type-erased so the slot adds no generic parameter to the type.
    private let media: AnyView?
    private let description: String?
    private let alignment: OuroEmptyStateAlignment
    private let variant: OuroEmptyStateVariant
    private let action: Action
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Off for still renders (``SwiftUICore/View/ouroArrivals(_:)``), which would otherwise draw the arrival's clear first frame.
    @Environment(\.ouroArrivals) private var arrivals
    /// The symbol's size, which grows with Dynamic Type like the title under it.
    @ScaledMetric(relativeTo: .largeTitle) private var scale: CGFloat = 1
    @State private var arrived = false
    /// False only for the frame before it cascades in, so a still render shows it settled.
    @State private var settled = true
    /// Off only in snapshot tests: `ImageRenderer` runs `onAppear` and draws the arrival's first frame, which is clear.
    var arrives = true

    public init(
        _ title: String,
        systemImage: String? = nil,
        description: String? = nil,
        alignment: OuroEmptyStateAlignment = .center,
        variant: OuroEmptyStateVariant = .plain,
        @ViewBuilder action: () -> Action
    ) {
        self.title = title
        self.systemImage = systemImage
        media = nil
        self.description = description
        self.alignment = alignment
        self.variant = variant
        self.action = action()
    }

    /// An empty state with the app's own picture where the symbol goes, such as a mascot or an illustration. The
    /// media is drawn at the size it gives itself and hidden from VoiceOver, like the symbol it replaces.
    public init(
        _ title: String,
        media: some View,
        description: String? = nil,
        alignment: OuroEmptyStateAlignment = .center,
        variant: OuroEmptyStateVariant = .plain,
        @ViewBuilder action: () -> Action
    ) {
        self.title = title
        systemImage = nil
        self.media = AnyView(media)
        self.description = description
        self.alignment = alignment
        self.variant = variant
        self.action = action()
    }

    /// Whether it draws the app's own media rather than a symbol.
    var hasMedia: Bool { media != nil }

    public var body: some View {
        let p = OuroEmptyStatePalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        let symbolSize = min(OuroEmptyStateMetrics.symbolSize(alignment: alignment) * scale, OuroEmptyStateMetrics.maximumSymbolSize)
        let horizontal: HorizontalAlignment = alignment == .center ? .center : .leading
        let text: TextAlignment = alignment == .center ? .center : .leading
        VStack(alignment: horizontal, spacing: 0) {
            if let media {
                media
                    .padding(.bottom, OuroEmptyStateMetrics.mediaSpacing)
                    .modifier(Rises(settled: settled, step: 0))
                    .accessibilityHidden(true)
            } else if let systemImage {
                // A large symbol on the page, no well or tile around it, as in Apple's own empty states. It gives
                // one small bounce as it arrives (not under Reduce Motion).
                Image(systemName: systemImage)
                    .font(.system(size: symbolSize, weight: OuroEmptyStateMetrics.symbolWeight))
                    // One tone for every symbol: hierarchical drew layered symbols (a magnifier over lines) two-tone,
                    // with the lighter layer sinking into a dark page (taste round 7).
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(Color(p.icon))
                    .symbolEffect(.bounce.down, options: .nonRepeating, value: arrived)
                    // A symbol's own side bearing sets it in from a leading edge; this lines its ink up with the title.
                    .padding(.leading, alignment == .leading ? -symbolSize * 0.08 : 0)
                    .padding(.bottom, OuroEmptyStateMetrics.symbolSpacing)
                    .modifier(Rises(settled: settled, step: 0))
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(.ouroHeading(.title2, weight: 700, in: theme))
                .foregroundStyle(Color(p.title))
                .multilineTextAlignment(text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .modifier(Rises(settled: settled, step: 1))
            if let description {
                Text(description)
                    .font(.callout)
                    .foregroundStyle(Color(p.description))
                    .multilineTextAlignment(text)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, OuroEmptyStateMetrics.descriptionSpacing)
                    .modifier(Rises(settled: settled, step: 2))
            }
            if Action.self != EmptyView.self {
                action
                    .environment(\.ouroButtonFillsWidth, typeSize.isAccessibilitySize)
                    .padding(.top, 20)
                    .modifier(Rises(settled: settled, step: 3))
            }
        }
        // A short measure keeps the sentence to two or three balanced lines, as Apple's empty states do.
        .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : OuroEmptyStateMetrics.maximumTextWidth, alignment: alignment == .center ? .center : .leading)
        .frame(maxWidth: .infinity, alignment: alignment == .center ? .center : .leading)
        .padding(.vertical, 32)
        // Centred it keeps clear of the edges; leading, it lines up with the page's own margin, like the text around it.
        // An outline keeps its inset either way, so the dashed edge never touches the words.
        .padding(.horizontal, alignment == .center || variant == .outline ? 24 : 0)
        // It cascades in as it arrives: the symbol bounces once, and each line rises into place a beat after the one
        // above (not under Reduce Motion).
        .onAppear {
            guard arrives, arrivals, !reduceMotion else { return }
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { settled = false }
            Task { @MainActor in
                settled = true
                arrived = true
            }
        }
        .overlay {
            if variant == .outline {
                RoundedRectangle(cornerRadius: theme.radius(.xl), style: .continuous)
                    .strokeBorder(Color(p.border), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

extension OuroEmptyState {
    /// Settled, with no arrival: for snapshot tests.
    func still() -> Self {
        var copy = self
        copy.arrives = false
        return copy
    }
}

extension OuroEmptyState where Action == EmptyView {
    /// An empty state with no action.
    public init(_ title: String, systemImage: String? = nil, description: String? = nil, alignment: OuroEmptyStateAlignment = .center, variant: OuroEmptyStateVariant = .plain) {
        self.init(title, systemImage: systemImage, description: description, alignment: alignment, variant: variant) { EmptyView() }
    }

    /// An empty state with the app's own media and no action.
    public init(_ title: String, media: some View, description: String? = nil, alignment: OuroEmptyStateAlignment = .center, variant: OuroEmptyStateVariant = .plain) {
        self.init(title, media: media, description: description, alignment: alignment, variant: variant) { EmptyView() }
    }
}

/// Metrics every ``OuroEmptyState`` shares, as data.
public enum OuroEmptyStateMetrics {
    /// The symbol's weight: heavy enough to hold its own under the bold title.
    public static let symbolWeight: Font.Weight = .semibold
    /// The widest its words run, below the accessibility text sizes: 340 points.
    public static let maximumTextWidth: CGFloat = 340
    /// The symbol's size at the default text size: a 60-point hero centred, 44 points inline beside leading text. It
    /// grows with Dynamic Type up to ``maximumSymbolSize``.
    public static func symbolSize(alignment: OuroEmptyStateAlignment) -> CGFloat { alignment == .center ? 60 : 44 }
    /// The largest the symbol grows, so at the accessibility sizes the words and action stay in view.
    public static let maximumSymbolSize: CGFloat = 80
    /// The gap from the title to the description.
    public static let descriptionSpacing: CGFloat = 8
    /// The gap from the symbol to the title, which ties the symbol to its words.
    public static let symbolSpacing: CGFloat = 6
    /// The gap from an app's own media to the title: wider than a symbol's, because a picture carries no side bearing
    /// or built-in margin of its own.
    public static let mediaSpacing: CGFloat = 16
    /// How far each line rises as it arrives.
    public static let arrivalRise: CGFloat = 8
    /// How long after the first line the `step`th one starts: 40 ms a step.
    public static func arrivalDelay(step: Int) -> Double { 0.04 * Double(step) }
}

/// One line of an arriving empty state: clear and lowered for the frame before, then rising in on its beat.
private struct Rises: ViewModifier {
    let settled: Bool
    let step: Int
    func body(content: Content) -> some View {
        content
            .opacity(settled ? 1 : 0)
            .offset(y: settled ? 0 : OuroEmptyStateMetrics.arrivalRise)
            .animation(settled ? OuroMotion.animation(.enter, reduceMotion: false)?.delay(OuroEmptyStateMetrics.arrivalDelay(step: step)) : nil, value: settled)
    }
}
