import os
public import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Metrics and motion every Ouro dialog shares, as data.
public enum OuroDialogMetrics {
    /// The dialog's widest: web's `max-w-md`, 448 points, less on a narrow screen.
    public static let maxWidth: CGFloat = 448
    /// The space around the dialog's words.
    public static let padding: CGFloat = 24
    /// The gap between the dialog's parts.
    public static let spacing: CGFloat = 16
    /// The gap between the dialog and the screen's edge.
    public static let margin: CGFloat = 16
    /// How dark the scrim is behind the dialog.
    public static func scrimOpacity(scheme: ColorScheme) -> Double { scheme == .dark ? 0.6 : 0.4 }
    /// The scale the dialog grows from as it arrives.
    public static let arrivalScale: CGFloat = 0.96
    /// The close button's target, in points: 44 (core claim `target.touch`).
    public static let closeTarget: CGFloat = 44
    /// What VoiceOver calls the close button.
    public static let closeLabel = "Close"
    /// The words VoiceOver hears when a dialog opens: its title.
    public static func announcement(title: String) -> String { title }
    /// What VoiceOver on a Mac hears as a dialog opens: its title, then its description. On an iPhone or iPad VoiceOver
    /// moves to the title and reads it, so nothing is announced there.
    static func announcements(title: String, description: String?) -> [String] {
        [announcement(title: title), description ?? ""].filter { !$0.isEmpty }
    }

    /// Whether the actions stack, the main action at the bottom nearest the thumb: on a compact width (a phone) and at
    /// the accessibility text sizes, where two buttons no longer share a row.
    public static func stacksActions(compactWidth: Bool, typeSize: DynamicTypeSize) -> Bool { compactWidth || typeSize.isAccessibilitySize }

    /// How the dialog moves in and out: `ouro.duration.slow` for a dialog (a fade under Reduce Motion).
    public static func motion(reduceMotion: Bool) -> OuroMotion.Step {
        reduceMotion ? .curve(OuroMotion.cssEase, duration: OuroTokens.Duration.base) : .curve(OuroMotion.cssEase, duration: OuroTokens.Duration.slow)
    }

    /// The dialog's transition: a fade and a small grow, a fade alone under Reduce Motion.
    public static func transition(reduceMotion: Bool) -> AnyTransition {
        OuroMotion.transition(.opacity.combined(with: .scale(scale: arrivalScale)), reduceMotion: reduceMotion)
    }

    // MARK: The room a dialog has

    /// What scrolls when a dialog is taller than its room.
    enum Scrolling: Equatable { case nothing, content, everything }

    /// The least height the content scrolls in on its own: about a control and part of the next, so it shows there is more.
    static let leastContent: CGFloat = 60

    /// Everything scrolls at the accessibility text sizes, as a sheet does, and where the title and the actions leave
    /// the content no room; otherwise the content scrolls between them (core's `Dialog` content slot). The heights are
    /// the parts' own, and `room` is the most the panel can take, nil while it has no limit.
    static func scrolling(header: CGFloat, content: CGFloat, actions: CGFloat, room: CGFloat?, accessibilitySize: Bool) -> Scrolling {
        let natural = height(header: header, content: content, actions: actions)
        guard let room, natural > room + 0.5 else { return .nothing }
        return accessibilitySize || content <= 0 || natural - content + leastContent > room ? .everything : .content
    }

    /// The panel's own height. Content with nothing in it takes no gap.
    static func height(header: CGFloat, content: CGFloat, actions: CGFloat) -> CGFloat {
        header + (content > 0 ? content + spacing : 0) + spacing + actions + 2 * padding
    }

    /// What its room leaves the content, which a list, an editor or a drawing with no height of its own fills; nil until
    /// that is known.
    static func space(header: CGFloat, actions: CGFloat, room: CGFloat) -> CGFloat? {
        guard header > 0, room > 0 else { return nil }
        return max(leastContent, (room - height(header: header, content: 0, actions: actions) - spacing).rounded(.down))
    }

    /// The least height of the area a dialog is presented over for that area to limit it. One presented over something
    /// smaller, such as a row or a button, is centred there at its own height.
    static let leastArea: CGFloat = 300
    /// The same for an area that is all its sheet or window has, where nothing past it can be seen. On an iPhone or iPad
    /// a row can be a screen of its own to UIKit, so a very short one doesn't count; a Mac's window always does.
    #if os(macOS)
    static let leastWholeArea: CGFloat = 1
    #else
    static let leastWholeArea: CGFloat = 120
    #endif

    /// Whether the area is the most a panel can take there. `scrim` is the scrim's height, and `whole` that of the sheet,
    /// the screen or the window it is in, nil while that isn't known.
    static func limits(scrim: CGFloat, whole: CGFloat?) -> Bool {
        scrim >= leastArea || (scrim >= leastWholeArea && whole.map { scrim >= $0 - 1 } ?? false)
    }

    /// Where the panel's top goes in an area `area` tall, and the most it can take there: the middle, unless a toast
    /// reaches down to `toasts` and the panel would be under it, when it starts below the toast.
    static func placement(height: CGFloat, area: CGFloat, toasts: CGFloat?) -> (top: CGFloat, room: CGFloat) {
        let middle = (area - height) / 2
        guard let toasts, toasts > max(middle, margin) else { return (middle, max(0, area - 2 * margin)) }
        return (toasts, max(0, area - margin - toasts))
    }

    /// The least room a dialog keeps when toasts are up: enough for a title of two lines, or for Close and a button.
    static func leastRoom(accessibilitySize: Bool) -> CGFloat { accessibilitySize ? 200 : 130 }

    /// How far toasts that reach down to `toasts` move up, off the screen's top, to leave the dialog its least room: on
    /// a phone on its side at the largest text, or with the keyboard up.
    static func toastLift(toasts: CGFloat?, area: CGFloat, accessibilitySize: Bool) -> CGFloat {
        guard let toasts, area > 0 else { return 0 }
        return max(0, min(toasts, toasts + leastRoom(accessibilitySize: accessibilitySize) + margin - area))
    }
}

/// How a person closed a dialog: core's `close` reasons.
public enum OuroDialogCloseReason: String, Sendable, CaseIterable {
    /// Escape or Command-period, or VoiceOver's escape.
    case escape
    /// The dialog's close button.
    case closeButton = "close-button"
    /// A press outside the panel.
    case outsidePress = "outside-press"
}

/// An Ouro dialog's panel: its title, description, content and actions on the popover surface, web's `Dialog`.
///
/// Present one with ``SwiftUI/View/ouroDialog(_:isPresented:description:hideTitle:dismissOnOutsidePress:closeLabel:onClose:content:actions:)``;
/// draw it yourself only to place it in your own container. It is a modal to VoiceOver: the title heads it, and the
/// rest of the screen is out of reach while it is open. Its close button, drawn in the top corner, comes last in the
/// order VoiceOver reads, after the content and the actions, and Escape presses it (core's `focus.order` and
/// `keyboard.operable`), unless a dialog presented inside this one is open. `hideTitle` hides the title from view; it
/// still names the dialog. Presented, one too tall for its room scrolls; one you draw yourself is as tall as its parts.
public struct OuroDialog<Content: View, Actions: View>: View {
    let title: String
    let description: String?
    let onClose: (() -> Void)?
    let closeLabel: String
    let hideTitle: Bool
    let content: Content
    let actions: Actions
    /// What Escape does, when the presenter tells it apart from the close button; otherwise it presses that button.
    var onEscape: (() -> Void)?
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    #if os(macOS)
    @Environment(\.ouroFocusEdges) private var edges
    #endif
    /// Whether a dialog presented inside this one is open, which then takes Escape.
    @State private var innerOpen = false
    @Environment(\.ouroDialogFitsRoom) private var fitsRoom
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The most the panel can take, 0 until it is measured or while nothing limits it.
    @State private var room: CGFloat = 0
    @State private var headerHeight: CGFloat = 0
    @State private var actionsHeight: CGFloat = 0
    #if os(iOS) || os(visionOS)
    @State private var scrollHost = OuroDialogScrollHost()
    #endif

    public init(
        _ title: String,
        description: String? = nil,
        hideTitle: Bool = false,
        onClose: (() -> Void)? = nil,
        closeLabel: String = OuroDialogMetrics.closeLabel,
        @ViewBuilder content: () -> Content,
        @ViewBuilder actions: () -> Actions
    ) {
        OuroAccessibleName.check(title, as: "OuroDialog's title")
        if onClose != nil { OuroAccessibleName.check(closeLabel, as: "OuroDialog's closeLabel") }
        self.title = title
        self.description = description
        self.onClose = onClose
        self.closeLabel = closeLabel
        self.hideTitle = hideTitle
        self.content = content()
        self.actions = actions()
    }

    /// The panel with its title shown.
    public init(
        _ title: String,
        description: String? = nil,
        onClose: (() -> Void)? = nil,
        closeLabel: String = OuroDialogMetrics.closeLabel,
        @ViewBuilder content: () -> Content,
        @ViewBuilder actions: () -> Actions
    ) {
        self.init(title, description: description, hideTitle: false, onClose: onClose, closeLabel: closeLabel, content: content, actions: actions)
    }

    private var compact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    public var body: some View {
        let palette = OuroSheetPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        let shape = RoundedRectangle(cornerRadius: theme.radius(.xl), style: .continuous)
        Group {
            if fitsRoom { scrolling(palette) } else { standing(palette).frame(maxWidth: OuroDialogMetrics.maxWidth) }
        }
        .onPreferenceChange(OuroDialogOpenKey.self) { [innerOpen = $innerOpen] in innerOpen.wrappedValue = $0 }
        .background(shape.fill(Color(palette.surface)))
        .overlay { shape.strokeBorder(Color(palette.title).opacity(OuroSheetMetrics.rimOpacity(scheme: scheme) + 0.08), lineWidth: OuroSheetMetrics.rimWidth).allowsHitTesting(false) }
        .background {
            if let onEscape {
                // Takes Escape for the close button, so the app hears which of the two closed it.
                Button(action: onEscape) { Color.clear.frame(width: 1, height: 1) }
                    .buttonStyle(.plain)
                    .keyboardShortcut(innerOpen ? nil : .cancelAction)
                    .focusable(false)
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        #if os(macOS)
        .overlay(alignment: .top) { edge(.top) }
        .overlay(alignment: .bottom) { edge(.bottom) }
        .focusSection()
        #endif
        .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.2), radius: 24, y: 8)
        .accessibilityElement(children: .contain)
        #if os(macOS)
        .accessibilityLabel(Text(title))
        #endif
        .accessibilityAddTraits(.isModal)
    }

    /// The panel at the height of its parts.
    private func standing(_ palette: OuroSheetPalette) -> some View {
        VStack(alignment: .leading, spacing: OuroDialogMetrics.spacing) {
            header(palette)
            content
            actionRow
        }
        .multilineTextAlignment(.leading)
        .padding(OuroDialogMetrics.padding)
        .overlay(alignment: .topTrailing) { closeButton(palette) }
    }

    /// The panel as tall as its parts, up to its room; past that its content scrolls, or all of it does
    /// (``OuroDialogMetrics/scrolling(header:content:actions:room:accessibilitySize:)``). Both scroll views are always
    /// there, so a field keeps its focus as the keyboard takes the room.
    private func scrolling(_ palette: OuroSheetPalette) -> some View {
        OuroDialogCap(maxWidth: OuroDialogMetrics.maxWidth) {
            OuroDialogScroll {
                OuroDialogStack(room: room > 0 ? room : nil, accessibilitySize: typeSize.isAccessibilitySize) {
                    header(palette)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
                    if Content.self != EmptyView.self {
                        // Its edges reach past the words, so nothing at the content's own edge, such as a focus ring, is cut.
                        OuroDialogScroll {
                            OuroDialogFill(space: OuroDialogMetrics.space(header: headerHeight, actions: actionsHeight, room: room)) {
                                VStack(alignment: .leading, spacing: OuroDialogMetrics.spacing) { content }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                                .padding(.horizontal, OuroDialogMetrics.padding)
                                .padding(.vertical, OuroDialogMetrics.spacing / 2)
                        }
                        .padding(.horizontal, -OuroDialogMetrics.padding)
                        .padding(.vertical, -OuroDialogMetrics.spacing / 2)
                    }
                    actionRow
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { actionsHeight = $0 }
                }
                .multilineTextAlignment(.leading)
                .padding(OuroDialogMetrics.padding)
                .overlay(alignment: .topTrailing) { closeButton(palette) }
                #if os(iOS) || os(visionOS)
                .background { OuroDialogScrollProbe(host: scrollHost).accessibilityHidden(true) }
                #endif
            }
            Color.clear
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { roomChanged(to: $0) }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func roomChanged(to new: CGFloat) {
        guard abs(new - room) > 0.5 else { return }
        let shrank = new < room
        // The first is how the dialog opens; a later one is the keyboard, a turn of the device or a toast.
        withAnimation(room > 0 ? OuroMotion.animation(.layout, reduceMotion: reduceMotion) : nil) { room = new }
        #if os(iOS) || os(visionOS)
        if shrank { scrollHost.showFocusedField() }
        #endif
    }

    @ViewBuilder private func header(_ palette: OuroSheetPalette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if hideTitle {
                // As tall as the close button reaches below the padding, so the content starts under it.
                Color.clear
                    .frame(height: onClose == nil ? 1 : OuroDialogMetrics.closeTarget - OuroDialogMetrics.padding)
                    .accessibilityElement()
                    .accessibilityLabel(Text(title))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityHeading(.h1)
            } else {
                Text(title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color(palette.title))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityHeading(.h1)
            }
            if let description, !description.isEmpty {
                Text(description).font(.subheadline).foregroundStyle(Color(palette.description))
            }
        }
        .padding(.trailing, onClose == nil ? 0 : OuroDialogMetrics.closeTarget - 12)
        .fixedSize(horizontal: false, vertical: true)
        #if os(macOS)
        // Right above the content: level with the close button, as a short header's end is, the button would come next.
        .overlay(alignment: .bottom) { edge(.content).offset(y: OuroDialogMetrics.spacing - 1) }
        #endif
    }

    @ViewBuilder private var actionRow: some View {
        let layout = OuroDialogMetrics.stacksActions(compactWidth: compact, typeSize: typeSize)
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        layout { actions }
            .environment(\.ouroButtonFillsWidth, OuroDialogMetrics.stacksActions(compactWidth: compact, typeSize: typeSize))
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    @ViewBuilder private func closeButton(_ palette: OuroSheetPalette) -> some View {
        if let onClose {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(palette.closeMark))
                    .frame(width: OuroDialogMetrics.closeTarget, height: OuroDialogMetrics.closeTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.ouroPress)
            .ouroReturnPresses(onClose)
            .accessibilityLabel(Text(closeLabel))
            // Escape, or Command-period, closes it wherever focus is, or with none.
            .keyboardShortcut(innerOpen || onEscape != nil ? nil : .cancelAction)
            // Drawn in the corner, read last: after the content and the actions, as web's is.
            .accessibilitySortPriority(-1)
        }
    }

    #if os(macOS)
    @ViewBuilder private func edge(_ place: OuroFocusEdges.Place) -> some View {
        if let edges {
            OuroFocusEdge(place: place, edges: edges).frame(height: 1).accessibilityHidden(true)
        }
    }
    #endif
}

/// A dialog's scroll view: still, and cutting nothing off, until what is in it is taller than it is.
private struct OuroDialogScroll<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var scrolls = false
    @Environment(\.isScrollEnabled) private var contentScrolls

    var body: some View {
        // `scrollDisabled` reaches every scroll view inside as well: the content's own, and an editor in it.
        ScrollView { content.environment(\.isScrollEnabled, contentScrolls) }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDisabled(!scrolls)
            .scrollClipDisabled(!scrolls)
            // Shows there is more, as the dialog opens.
            .scrollIndicatorsFlash(trigger: scrolls)
            .onScrollGeometryChange(for: Bool.self) { $0.contentSize.height > $0.containerSize.height + 0.5 } action: { scrolls = $1 }
    }
}

/// As tall as the content in it, or as much of `space` as content with no height of its own, such as a `List`, takes: a
/// scroll view offers no height, and would leave that content almost none.
private struct OuroDialogFill: Layout {
    let space: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let own = subviews[0].sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        guard let space, own.height < space else { return own }
        return CGSize(width: own.width, height: max(own.height, subviews[0].sizeThatFits(ProposedViewSize(width: proposal.width, height: space)).height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let own = subviews[0].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
        // Words get no height to keep to, which a rounded one could cut short.
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height > own + 1 ? bounds.height : nil))
    }
}

/// As tall as the first view in it, up to the height it is offered, which the second view is given to measure. It keeps to
/// `maxWidth` itself: a `frame` around it would offer it its own height in place of the room.
private struct OuroDialogCap: Layout {
    let maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = min(proposal.width ?? maxWidth, maxWidth)
        let own = subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        return CGSize(width: width, height: min(own, proposal.height ?? .infinity))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        let offered = proposal.height ?? .infinity
        subviews[1].place(at: bounds.origin, proposal: ProposedViewSize(width: 1, height: offered.isFinite ? offered : 0))
    }
}

/// The header, the content if there is any, and the actions, with the content cut to what its room leaves it when it
/// scrolls on its own.
private struct OuroDialogStack: Layout {
    let room: CGFloat?
    let accessibilitySize: Bool

    private func heights(width: CGFloat?, _ subviews: Subviews) -> (header: CGFloat, content: CGFloat, actions: CGFloat, total: CGFloat) {
        let own = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        let header = own[0], actions = own[own.count - 1]
        var content = own.count > 2 ? own[1] : 0
        if let room, OuroDialogMetrics.scrolling(header: header, content: content, actions: actions, room: room, accessibilitySize: accessibilitySize) == .content {
            content -= OuroDialogMetrics.height(header: header, content: content, actions: actions) - room
        }
        return (header, content, actions, OuroDialogMetrics.height(header: header, content: content, actions: actions) - 2 * OuroDialogMetrics.padding)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = subviews.map { $0.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)).width }.max() ?? 0
        return CGSize(width: width, height: heights(width: proposal.width, subviews).total)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let own = heights(width: bounds.width, subviews)
        var y = bounds.minY
        func place(_ view: LayoutSubview, _ height: CGFloat) {
            view.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: height))
            y += height + OuroDialogMetrics.spacing
        }
        place(subviews[0], own.header)
        if subviews.count > 2 {
            if own.content > 0 { place(subviews[1], own.content) } else { subviews[1].place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: 0)) }
        }
        place(subviews[subviews.count - 1], own.actions)
    }
}

/// Fills the area a dialog is presented over and puts the panel in it (``OuroDialogMetrics/placement(height:area:toasts:)``).
private struct OuroDialogPlace: Layout {
    /// Whether the area is the most the panel can take.
    let limits: Bool
    let toasts: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let margin = OuroDialogMetrics.margin
        let width = max(0, bounds.width - 2 * margin)
        for panel in subviews {
            let most = limits ? max(0, bounds.height - 2 * margin) : .infinity
            let height = panel.sizeThatFits(ProposedViewSize(width: width, height: most)).height
            let place = OuroDialogMetrics.placement(height: height, area: bounds.height, toasts: limits ? toasts : nil)
            panel.place(at: CGPoint(x: bounds.midX, y: bounds.minY + place.top), anchor: .top, proposal: ProposedViewSize(width: width, height: limits ? place.room : .infinity))
        }
    }
}

extension EnvironmentValues {
    /// Whether the dialog's panel keeps to the room it is offered: set where one is presented.
    @Entry fileprivate var ouroDialogFitsRoom = false
    /// The dialog or the sheet around this view, which draws the dialogs presented inside it.
    @Entry fileprivate var ouroDialogLayers: OuroDialogLayers? = nil
}

/// The dialogs presented inside an open dialog or a sheet. It draws them over all of its own area, so one attached to a
/// button low in its content has the same room as any other, and no scroll view cuts it off or keeps taps from it.
@MainActor @Observable private final class OuroDialogLayers {
    /// Whether that area is all there is to see, a sheet's or that of a dialog that keeps to its own, so a dialog over it
    /// keeps to it too, however short it is.
    var limited: Bool
    init(limited: Bool = false) { self.limited = limited }
    /// Those it can draw, and whether each is open. A dialog in a system sheet opened from here isn't among them, since
    /// that sheet covers this dialog; it is drawn where it is attached.
    var reached: [UUID: Bool] = [:]
}

private struct OuroDialogReachKey: PreferenceKey {
    static let defaultValue: [UUID: Bool] = [:]
    static func reduce(value: inout [UUID: Bool], nextValue: () -> [UUID: Bool]) { value.merge(nextValue()) { $1 } }
}

private struct OuroDialogLayer: Identifiable {
    let id: UUID
    let view: AnyView
}

private struct OuroDialogLayersKey: PreferenceKey {
    static var defaultValue: [OuroDialogLayer] { [] }
    static func reduce(value: inout [OuroDialogLayer], nextValue: () -> [OuroDialogLayer]) { value += nextValue() }
}

/// Draws the dialogs presented inside this view over all of it.
private struct OuroDialogStage: ViewModifier {
    let layers: OuroDialogLayers
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(OuroDialogReachKey.self) { [layers] reached in MainActor.assumeIsolated { layers.reached = reached } }
            .overlayPreferenceValue(OuroDialogLayersKey.self) { inner in
                ZStack { ForEach(inner) { $0.view.transition(.opacity) } }
                    .animation(OuroDialogMetrics.motion(reduceMotion: reduceMotion).animation, value: inner.map(\.id))
            }
            // Drawn here, so a dialog or a sheet around this one doesn't draw them again.
            .transformPreference(OuroDialogReachKey.self) { $0 = [:] }
            .transformPreference(OuroDialogLayersKey.self) { $0 = [] }
    }
}

/// Draws the dialogs presented inside a sheet over all of the sheet: its body is a scroll view, which cut them off.
struct OuroDialogSheetStage: ViewModifier {
    @State private var layers = OuroDialogLayers(limited: true)

    func body(content: Content) -> some View {
        content
            .environment(\.ouroDialogLayers, layers)
            .accessibilityHidden(layers.reached.values.contains(true))
            .modifier(OuroDialogStage(layers: layers))
    }
}

/// Hands an open dialog to the dialog or the sheet around it, with the environment it was presented in.
private struct OuroDialogOffer: ViewModifier {
    let id: UUID
    let isPresented: Bool
    let layer: AnyView?
    @Environment(\.ouroDialogLayers) private var layers

    func body(content: Content) -> some View {
        if layers != nil { content.modifier(Offer(id: id, isPresented: isPresented, layer: layer)) } else { content }
    }

    private struct Offer: ViewModifier {
        let id: UUID
        let isPresented: Bool
        let layer: AnyView?
        @State private var around = OuroDialogSurroundings()

        func body(content: Content) -> some View {
            let offered = layer.map { [OuroDialogLayer(id: id, view: AnyView(OuroDialogSurrounded(around: around, layer: $0)))] } ?? []
            content
                // `@Environment(\.self)` isn't kept up to date (see `ouroKeepsSurroundings`).
                .transformEnvironment(\.self) { [around, open = layer != nil] now in
                    let now = now
                    around.now.withLockUnchecked { $0 = now }
                    if open { Task { @MainActor in around.changes &+= 1 } }
                }
                .transformPreference(OuroDialogReachKey.self) { [id, isPresented] in $0[id] = isPresented }
                .transformPreference(OuroDialogLayersKey.self) { $0 += offered }
        }
    }
}

/// What is around the view a dialog is attached to, as it is now.
@MainActor @Observable private final class OuroDialogSurroundings {
    @ObservationIgnored let now = OSAllocatedUnfairLock(uncheckedState: EnvironmentValues())
    var changes = 0
}

private struct OuroDialogSurrounded: View {
    let around: OuroDialogSurroundings
    let layer: AnyView
    /// Where the dialog is drawn: a sheet at the accessibility sizes stops its own body scrolling, not a dialog's content.
    @Environment(\.isScrollEnabled) private var scrolls

    var body: some View {
        let _ = around.changes
        layer
            .environment(\.isScrollEnabled, scrolls)
            .environment(\.self, around.now.withLockUnchecked { $0 })
    }
}

/// An Ouro confirmation's panel: a question, what happens if you say yes, and Cancel beside the action, web's
/// `ConfirmDialog`. Present one with ``SwiftUI/View/ouroConfirmDialog(_:isPresented:description:confirmLabel:cancelLabel:tone:onConfirm:)``.
///
/// The confirm button names the action ("Delete"), never "OK". `loading` shows its progress and disables it, while
/// Cancel stays enabled.
public struct OuroConfirmDialog: View {
    let title: String
    let description: String?
    let confirmLabel: String
    let cancelLabel: String
    let tone: OuroTone
    let loading: Bool
    let onCancel: () -> Void
    let onConfirm: () -> Void
    @FocusState private var cancelFocused: Bool

    public init(
        _ title: String,
        description: String? = nil,
        confirmLabel: String,
        cancelLabel: String = "Cancel",
        tone: OuroTone = .primary,
        loading: Bool = false,
        onCancel: @escaping () -> Void,
        onConfirm: @escaping () -> Void
    ) {
        OuroAccessibleName.check(title, as: "OuroConfirmDialog's title")
        OuroAccessibleName.check(confirmLabel, as: "OuroConfirmDialog's confirmLabel")
        OuroAccessibleName.check(cancelLabel, as: "OuroConfirmDialog's cancelLabel")
        self.title = title
        self.description = description
        self.confirmLabel = confirmLabel
        self.cancelLabel = cancelLabel
        self.tone = tone
        self.loading = loading
        self.onCancel = onCancel
        self.onConfirm = onConfirm
    }

    public var body: some View {
        OuroDialog(title, description: description) {
            EmptyView()
        } actions: {
            // Cancel first in reading order, the confirm last: at the bottom when they stack, nearest the thumb.
            OuroButton(cancelLabel, tone: .secondary, variant: .outline, action: onCancel)
                .focused($cancelFocused)
                // Escape, or Command-period, cancels wherever focus is, or with none.
                .keyboardShortcut(.cancelAction)
            OuroButton(confirmLabel, tone: tone, loading: loading, loadingLabel: "\(confirmLabel), in progress", action: onConfirm)
        }
        // Cancel has focus when the dialog opens, so Return never confirms by accident.
        .onAppear { cancelFocused = true }
    }
}

private struct OuroDialogPresenter<Dialog: View>: ViewModifier {
    @Binding var isPresented: Bool
    let dismissOnOutsidePress: Bool
    let haptic: OuroHapticMoment?
    /// What VoiceOver on a Mac hears as it opens.
    let announcements: [String]
    /// Hears that a person closed it, and how.
    let onClose: ((OuroDialogCloseReason) -> Void)?
    /// The panel, given what closes it and says how.
    let dialog: (@escaping (OuroDialogCloseReason) -> Void) -> Dialog
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var focusReturn = OuroFocusReturn()
    @State private var surface = OuroOpenSurface()
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.ouroToastModel) private var toastModel
    @Environment(\.ouroToastHost) private var toastHost
    @State private var id = UUID()
    /// The area the dialog is presented over, clear of the keyboard, and the height of its scrim, which goes under it.
    @State private var area = CGRect.zero
    @State private var scrimHeight: CGFloat = 0
    /// The height of the sheet, the screen or the window the scrim is in.
    @State private var wholeHeight: CGFloat?
    /// Which sheet, screen or window that is.
    @State private var place: ObjectIdentifier?
    /// The dialogs presented inside this one.
    @State private var layers = OuroDialogLayers()
    /// The dialog or the sheet around this one.
    @Environment(\.ouroDialogLayers) private var around
    /// Whether the dialog or the sheet around this one has had time to say it can draw this one.
    @State private var settled = false

    /// Whether the dialog or the sheet around this one draws it.
    private var lifts: Bool { around?.reached[id] != nil }
    private var limits: Bool { (lifts && around?.limited == true) || OuroDialogMetrics.limits(scrim: max(area.height, scrimHeight), whole: wholeHeight) }
    /// How far down the area the toasts over this dialog reach, before they move up for it.
    private var toasts: CGFloat? {
        // A system sheet or a full-screen cover hides the root's toasts.
        if toastHost == nil, let place, let root = toastModel?.rootPlace, place != root { return nil }
        return toastModel?.reach(of: toastHost).map { $0 - area.minY }
    }
    private var toastLift: CGFloat {
        isPresented && limits ? OuroDialogMetrics.toastLift(toasts: toasts, area: area.height, accessibilitySize: typeSize.isAccessibilitySize) : 0
    }

    /// Closes the dialog for a person. Escape closes the one on top, which can be another opened over this one.
    private func close(_ reason: OuroDialogCloseReason) {
        if reason == .escape { surface.escape() } else { finish(reason) }
    }

    private func finish(_ reason: OuroDialogCloseReason) {
        guard isPresented else { return }
        isPresented = false
        onClose?(reason)
    }

    func body(content: Content) -> some View {
        let _ = surface.close = { finish(.escape) }
        content
            .accessibilityHidden(isPresented)
            .overlay { if isPresented, !lifts, around == nil || settled { layer } }
            .task { settled = true }
            .modifier(OuroDialogOffer(id: id, isPresented: isPresented, layer: isPresented && lifts ? AnyView(layer) : nil))
            .onChange(of: isPresented) { _, open in
                // Here as well as when it appears: reopened while it was still leaving, it never appears again.
                if open { surface.open() } else { surface.closed() }
                if open { focusReturn.remember() }
                #if os(macOS)
                if !open { focusReturn.leave() }
                #endif
            }
            // Tells a sheet or a dialog around this view that a dialog is open, so it leaves Escape to the dialog.
            // Merged with any dialog presented deeper in this view's content.
            .transformPreference(OuroDialogOpenKey.self) { [isPresented] open in open = open || isPresented }
            .animation(OuroDialogMetrics.motion(reduceMotion: reduceMotion).animation, value: isPresented)
            .sensoryFeedback(trigger: isPresented) { old, new in new && !old ? haptic?.sensoryFeedback : nil }
    }

    /// The scrim, the panel, and any dialog presented inside it.
    private var layer: some View {
        ZStack {
            Color.black.opacity(OuroDialogMetrics.scrimOpacity(scheme: scheme))
                // Measured before it leaves the safe area: outside that, it reads as only the part the keyboard leaves.
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { scrimHeight = $0 }
                .background { OuroDialogWhole { wholeHeight = $0; place = $1 }.accessibilityHidden(true) }
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { if dismissOnOutsidePress { close(.outsidePress) } }
                .accessibilityHidden(true)
            OuroDialogPlace(limits: limits, toasts: toasts.map { $0 - toastLift }) {
                dialog(close)
                    .environment(\.ouroDialogLayers, layers)
                    .accessibilityHidden(layers.reached.values.contains(true))
                    #if os(macOS)
                    .environment(\.ouroFocusEdges, focusReturn.edges)
                    #endif
                    .ouroWindow(of: surface)
            }
            .environment(\.ouroDialogFitsRoom, true)
            .animation(OuroMotion.animation(.layout, reduceMotion: reduceMotion), value: toasts)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { area = $0 }
            .modifier(OuroDialogStage(layers: layers))
            .transition(OuroDialogMetrics.transition(reduceMotion: reduceMotion))
        }
        .transition(.opacity)
        .zIndex(1)
        .onKeyPress(.escape) { close(.escape); return .handled }
        .accessibilityAction(.escape) { close(.escape) }
        .onAppear { surface.open() }
        .onChange(of: limits, initial: true) { _, limits in layers.limited = limits }
        .onChange(of: toastLift, initial: true) { _, lift in toastModel?.setLift(lift, for: toastHost, by: id) }
        .onDisappear { toastModel?.setLift(0, for: toastHost, by: id) }
        #if os(macOS)
        .onAppear {
            focusReturn.enter()
            // High, so focus arriving in the panel doesn't cut the title off. The description waits for it.
            for (index, words) in announcements.enumerated() { OuroAnnounce.post(words, priority: .high, queued: index > 0) }
        }
        #endif
        // However it closed, focus goes back to what opened it, once it has gone.
        .onDisappear { focusReturn.restore() }
    }
}

extension View {
    /// Presents a dialog over this view: a scrim, the dialog centred on it, and Escape (the Mac's, a keyboard's and
    /// VoiceOver's two-finger scrub) closing it. While it is open, Tab stays inside it on a Mac. However it closes, VoiceOver goes back to
    /// the control that opened it, and on a Mac the keyboard's focus goes back to what had it when the dialog opened. `onClose` hears
    /// that the person closed it, and how; it doesn't run when your code sets `isPresented` to false. `hideTitle` hides the title
    /// from view; it still names the dialog. `content` is what the person has to do; `actions` are its buttons,
    /// which close the dialog themselves by setting `isPresented` to false. An outside press closes it too, unless
    /// `dismissOnOutsidePress` is false. Put it on your app's root view so the scrim covers the screen; one presented from inside
    /// another dialog covers that dialog's screen wherever you put it, and one from inside an Ouro sheet covers that sheet. A dialog taller than
    /// the screen, or than what the keyboard leaves of it, scrolls its content between the title and the actions, or all of
    /// itself at the accessibility text sizes. Content with no height of its own, such as a `List`, fills the room there is. It moves
    /// below any toast that would cover it. For a
    /// question that only needs yes or no, use ``ouroConfirmDialog(_:isPresented:description:confirmLabel:cancelLabel:tone:onConfirm:)``.
    public func ouroDialog<Content: View, Actions: View>(
        _ title: String,
        isPresented: Binding<Bool>,
        description: String? = nil,
        hideTitle: Bool = false,
        dismissOnOutsidePress: Bool = true,
        closeLabel: String = OuroDialogMetrics.closeLabel,
        onClose: ((OuroDialogCloseReason) -> Void)? = nil,
        @ViewBuilder content: () -> Content,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        let content = content(), actions = actions()
        return modifier(OuroDialogPresenter(
            isPresented: isPresented,
            dismissOnOutsidePress: dismissOnOutsidePress,
            haptic: nil,
            announcements: OuroDialogMetrics.announcements(title: title, description: description),
            onClose: onClose,
            dialog: { close in
                var panel = OuroDialog(title, description: description, hideTitle: hideTitle, onClose: { close(.closeButton) }, closeLabel: closeLabel, content: { content }, actions: { actions })
                panel.onEscape = { close(.escape) }
                return panel
            }
        ))
    }

    /// Presents a dialog with its title shown, for an app that doesn't need to hear how it closed.
    public func ouroDialog<Content: View, Actions: View>(
        _ title: String,
        isPresented: Binding<Bool>,
        description: String? = nil,
        dismissOnOutsidePress: Bool = true,
        closeLabel: String = OuroDialogMetrics.closeLabel,
        @ViewBuilder content: () -> Content,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        ouroDialog(
            title, isPresented: isPresented, description: description, hideTitle: false, dismissOnOutsidePress: dismissOnOutsidePress,
            closeLabel: closeLabel, onClose: nil, content: content, actions: actions)
    }

    /// Asks for a confirmation before an action: always centred, with Cancel focused first, and an outside press does
    /// not close it. A destructive `tone` warns with a haptic as it opens. `onConfirm` may be async: the confirm
    /// button shows progress until it finishes and the dialog then closes; if it throws, the dialog stays open to
    /// retry or cancel. Cancel and Escape close it even while the action runs, and its result is then ignored.
    public func ouroConfirmDialog(
        _ title: String,
        isPresented: Binding<Bool>,
        description: String? = nil,
        confirmLabel: String,
        cancelLabel: String = "Cancel",
        tone: OuroTone = .primary,
        onConfirm: @escaping () async throws -> Void
    ) -> some View {
        modifier(OuroConfirmPresenter(isPresented: isPresented, title: title, description: description, confirmLabel: confirmLabel, cancelLabel: cancelLabel, tone: tone, onConfirm: onConfirm))
    }
}

/// Says how tall the sheet, the screen or the window around it is, and which one, again each time it is laid out.
struct OuroDialogWhole {
    let changed: @MainActor (CGFloat, ObjectIdentifier) -> Void
}

#if canImport(UIKit)
extension OuroDialogWhole: UIViewRepresentable {
    final class Reader: UIView {
        var changed: (@MainActor (CGFloat, ObjectIdentifier) -> Void)?
        private var last: (height: CGFloat, place: ObjectIdentifier)?

        override func didMoveToWindow() { super.didMoveToWindow(); setNeedsLayout() }
        override func layoutSubviews() {
            super.layoutSubviews()
            guard window != nil else { return }
            var above = next
            while let found = above, !(found is UIViewController) { above = found.next }
            guard let nearest = above as? UIViewController, let height = nearest.viewIfLoaded?.bounds.height else { return }
            var presented = nearest
            while let parent = presented.parent { presented = parent }
            let place = ObjectIdentifier(presented)
            guard last.map({ $0 != (height, place) }) ?? true else { return }
            last = (height, place)
            // Not during the layout this is part of.
            Task { [weak self] in self?.changed?(height, place) }
        }
    }

    func makeUIView(context: Context) -> Reader {
        let view = Reader()
        view.isUserInteractionEnabled = false
        view.changed = changed
        return view
    }
    func updateUIView(_ view: Reader, context: Context) { view.changed = changed }
}
#elseif os(macOS)
extension OuroDialogWhole: NSViewRepresentable {
    final class Reader: NSView {
        var changed: (@MainActor (CGFloat, ObjectIdentifier) -> Void)?
        private var last: (height: CGFloat, place: ObjectIdentifier)?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); needsLayout = true }
        override func layout() {
            super.layout()
            guard let window, let height = window.contentView?.bounds.height else { return }
            let place = ObjectIdentifier(window)
            guard last.map({ $0 != (height, place) }) ?? true else { return }
            last = (height, place)
            Task { [weak self] in self?.changed?(height, place) }
        }
    }

    func makeNSView(context: Context) -> Reader {
        let view = Reader()
        view.changed = changed
        return view
    }
    func updateNSView(_ view: Reader, context: Context) { view.changed = changed }
}
#endif

private struct OuroConfirmPresenter: ViewModifier {
    @Binding var isPresented: Bool
    let title: String
    let description: String?
    let confirmLabel: String
    let cancelLabel: String
    let tone: OuroTone
    let onConfirm: () async throws -> Void
    @State private var running = false
    // Bumped on every close, so a result that lands after Cancel is ignored.
    @State private var generation = 0

    func body(content: Content) -> some View {
        content.modifier(OuroDialogPresenter(
            isPresented: Binding(get: { isPresented }, set: { close($0) }),
            dismissOnOutsidePress: false,
            haptic: tone == .destructive ? .warned : nil,
            announcements: OuroDialogMetrics.announcements(title: title, description: description),
            onClose: nil,
            // Cancel takes Escape too, so it closes as Escape does.
            dialog: { dismiss in OuroConfirmDialog(title, description: description, confirmLabel: confirmLabel, cancelLabel: cancelLabel, tone: tone, loading: running, onCancel: { dismiss(.escape) }, onConfirm: confirm) }
        ))
    }

    private func close(_ open: Bool) {
        isPresented = open
        if !open { generation += 1; running = false }
    }

    private func confirm() {
        guard !running else { return }
        running = true
        let mine = generation
        Task { @MainActor in
            do {
                try await onConfirm()
                if generation == mine { close(false) }
            } catch {
                if generation == mine { running = false }
            }
        }
    }
}

#if os(iOS) || os(visionOS)
/// Keeps the field being typed in in sight as the dialog's room shrinks around it.
@MainActor
private final class OuroDialogScrollHost {
    weak var probe: UIView?

    func showFocusedField() {
        // Once the panel has its new height.
        DispatchQueue.main.async { [weak self] in
            guard let self, let whole = Self.scroll(around: self.probe), let field = whole.ouroFirstResponder else { return }
            whole.layoutIfNeeded()
            var next = Self.scroll(around: field)
            while let scroll = next {
                if scroll.isScrollEnabled, !(scroll is UITextView) {
                    scroll.scrollRectToVisible(field.convert(Self.typed(in: field, fitting: scroll.bounds.height), to: scroll), animated: true)
                }
                next = scroll === whole ? nil : Self.scroll(around: scroll)
            }
        }
    }

    /// The field with a little room around it, or the line being typed when the field is taller than its room.
    private static func typed(in field: UIView, fitting height: CGFloat) -> CGRect {
        let all = field.bounds.insetBy(dx: 0, dy: -8)
        guard all.height > height, let input = field as? any UITextInput, let end = input.selectedTextRange?.end else { return all }
        let caret = input.caretRect(for: end)
        return caret.isNull || caret.isInfinite || caret.height <= 0 ? all : caret.insetBy(dx: 0, dy: -8)
    }

    private static func scroll(around view: UIView?) -> UIScrollView? {
        var above = view?.superview
        while let found = above, !(found is UIScrollView) { above = found.superview }
        return above as? UIScrollView
    }
}

/// An unseen view in a dialog's scrolling panel, through which its host finds the scroll view.
private struct OuroDialogScrollProbe: UIViewRepresentable {
    let host: OuroDialogScrollHost
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        host.probe = view
        return view
    }
    func updateUIView(_ view: UIView, context: Context) { host.probe = view }
}
#endif
