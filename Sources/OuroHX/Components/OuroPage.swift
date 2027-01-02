#if os(iOS)
import GameController
#endif
public import SwiftUI
import Synchronization
#if canImport(UIKit)
import UIKit
#endif

/// How what a page holds sits in it, web's `Page` `layout`.
public enum OuroPageLayout: String, CaseIterable, Sendable {
    /// Margins around it, and a gap between its children.
    case inset
    /// Neither, for rows that run from side to side.
    case edge
}

/// Core's page metrics (`standard/hx/components/page.spec.json`), in points.
public enum OuroPageMetrics {
    public static let barHeight: CGFloat = 44
    public static let margin: CGFloat = 16
    public static let gap: CGFloat = 16
    public static let refreshTarget: CGFloat = 44
    /// The widest a footer's column gets.
    public static let footerWidth: CGFloat = 560
    /// Between a footer's parts, and above and below them.
    public static let footerGap: CGFloat = 8
    /// How much of the height the keyboard leaves has to be free of the bar and the footer for the footer to stay.
    public static let footerLeastFree: CGFloat = 0.5
    public static let defaultLayout = OuroPageLayout.inset
    public static let refreshLabel = "Refresh"
    public static let refreshingLabel = "Refreshing"
    /// The refresh button as it is drawn, inside its target.
    static let refreshDrawn: CGFloat = 32

    /// Whether the title can be the bar's one line, with the same room kept on both sides of it.
    static func titleFits(_ title: CGSize, width: CGFloat, hasButton: Bool) -> Bool {
        title.width <= width - 2 * (margin + (hasButton ? refreshTarget : 0)) && title.height <= barHeight
    }
}

/// A page's colours. A bar with a fill has black or white words, whichever core's `fillColors` says reads better, and no line.
public struct OuroPagePalette: Sendable {
    public var page: Color.Resolved
    public var bar: Color.Resolved
    public var title: Color.Resolved
    /// The line under the bar; nil on a fill.
    public var line: Color.Resolved?
    /// The focus ring of the refresh button, which is on the bar.
    public var ring: Color.Resolved
    /// Whether the clock and the other status symbols are white; nil leaves them to the colour scheme.
    public var hasWhiteWords: Bool?

    /// A `fill` that isn't `#` and six hex digits is left out.
    public init(style: OuroHXStyle, fill: String? = nil) {
        let c = style.colors
        page = OuroInk.r(c.background)
        if let fill = fill.flatMap({ OuroFillColors($0, moreContrast: style.contrast == .increased) }) {
            bar = OuroInk.r(OuroFillColors.color(fill.fill))
            title = OuroInk.r(OuroFillColors.color(fill.words))
            line = nil
            ring = title
            hasWhiteWords = fill.words == "#ffffff"
        } else {
            bar = page
            title = OuroInk.readable(OuroInk.r(c.foreground), on: page, style)
            line = OuroInk.r(c.border)
            ring = OuroInk.r(c.ring)
            hasWhiteWords = nil
        }
    }
}

/// Ouro HX's whole page: a bar with its title, and under it what it holds, which scrolls and can be refreshed. Web's `Page`.
///
/// ```swift
/// OuroPage("The Toilet", fill: "#6b3f1d", layout: .edge, isRefreshing: model.isLoading) {
///     await model.load()
/// } content: {
///     ForEach(model.visits) { VisitRow($0) }
/// }
/// ```
///
/// It is the window's own page, or a tab's: it brings the bar, so give it no `NavigationStack`, scroll view or margin of your
/// own around it. Its title is the one level 1 heading.
///
/// On a `fill` the clock is black or white like the title. That needs an app with its own light and dark setting to use
/// ``SwiftUICore/View/ouroColorScheme(_:)``: under `preferredColorScheme` SwiftUI colours the clock by the scheme alone.
///
/// With `onRefresh`, a person can pull the page down, press Command-R, or use the action a screen reader offers. On a Mac, and on
/// an iPhone or iPad with a pointer, the bar has a button too. They ask once: until `onRefresh` has returned and `isRefreshing`
/// is false, a spinner turns and asking again does nothing. Set `isRefreshing` when something else started it.
///
/// A `footer` holds the page's main button, and a short line if it needs one. It stays at the bottom while the rest scrolls, and on
/// top of the keyboard, each button as wide as its column. When it would leave less than half the height for the rest, as the
/// largest text or the keyboard on an iPhone on its side can, it comes after the rest and scrolls with it.
///
/// ```swift
/// OuroPage("Flavour of the week") {
///     ForEach(flavours) { FlavourRow($0) }
/// } footer: {
///     OuroButton("Order") { order() }
/// }
/// ```
///
/// With `hideTitle` there is no bar, as in an app's first run. The title still names the page for a screen reader, and isn't a
/// heading, so give the page one of its own, at level 1.
///
/// Rows that come in over what someone reads don't move it: the row at the top of their view stays there, found by its id. Someone
/// at the very top stays at the top, and sees the new ones. Its rows are the page's own children, and what is marked with
/// ``SwiftUICore/View/ouroScrollMark(_:)``. It lays all of them out, so give it the part of a long list worth reading.
public struct OuroPage<Content: View>: View {
    let title: String
    let hideTitle: Bool
    let fill: String?
    let layout: OuroPageLayout
    let isRefreshing: Bool
    let refreshLabel: String
    let refreshingLabel: String
    let onRefresh: (@MainActor () async -> Void)?
    let content: Content
    let footer: AnyView?
    @State private var refresh = OuroPageRefresh()
    @State private var place = OuroPagePlace()
    @State private var spot = ScrollPosition()
    @State private var focus = OuroPageFocus()
    @State private var width: CGFloat?
    @State private var titleSize: CGSize?
    @State private var room = OuroPageRoom()
    @State private var footerHeight: CGFloat = 0
    @State private var hasPointer = OuroPagePointer.isHere
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var textSize

    /// - Parameters:
    ///   - fill: A colour of the app's own for the bar, as `#rrggbb`, the same in light and dark.
    ///   - isRefreshing: What's new is on its way, whoever asked.
    ///   - refreshLabel: The name of the button and the action that refresh.
    ///   - refreshingLabel: What VoiceOver says while it refreshes.
    ///   - onRefresh: A person asked for what's new. Return once the page has it. Left out, the page can't be refreshed.
    public init(_ title: String, fill: String? = nil, layout: OuroPageLayout = OuroPageMetrics.defaultLayout, isRefreshing: Bool = false,
                refreshLabel: String = OuroPageMetrics.refreshLabel, refreshingLabel: String = OuroPageMetrics.refreshingLabel,
                onRefresh: (@MainActor () async -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.init(title, hides: false, fill: fill, layout: layout, isRefreshing: isRefreshing, refreshLabel: refreshLabel, refreshingLabel: refreshingLabel,
                  onRefresh: onRefresh, content: content(), footer: nil)
    }

    /// The same with a footer, which stays at the bottom while the rest scrolls.
    ///
    /// - Parameter footer: Buttons and short lines, from the top down, such as the page's main button.
    public init<Footer: View>(_ title: String, fill: String? = nil, layout: OuroPageLayout = OuroPageMetrics.defaultLayout, isRefreshing: Bool = false,
                              refreshLabel: String = OuroPageMetrics.refreshLabel, refreshingLabel: String = OuroPageMetrics.refreshingLabel,
                              onRefresh: (@MainActor () async -> Void)? = nil, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.init(title, hides: false, fill: fill, layout: layout, isRefreshing: isRefreshing, refreshLabel: refreshLabel, refreshingLabel: refreshingLabel,
                  onRefresh: onRefresh, content: content(), footer: AnyView(footer()))
    }

    /// A page with no bar, as in an app's first run, when `hideTitle` is true. It can't be refreshed and has no fill, because both
    /// need the bar.
    ///
    /// - Parameter hideTitle: Leave out the bar. The title still names the page for a screen reader.
    public init(_ title: String, hideTitle: Bool, layout: OuroPageLayout = OuroPageMetrics.defaultLayout, @ViewBuilder content: () -> Content) {
        self.init(title, hides: hideTitle, fill: nil, layout: layout, content: content(), footer: nil)
    }

    /// The same with a footer, which stays at the bottom while the rest scrolls.
    public init<Footer: View>(_ title: String, hideTitle: Bool, layout: OuroPageLayout = OuroPageMetrics.defaultLayout,
                              @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.init(title, hides: hideTitle, fill: nil, layout: layout, content: content(), footer: AnyView(footer()))
    }

    /// Every one of the above. A page that has a fill or can be refreshed keeps its bar.
    package init(_ title: String, hides: Bool, fill: String?, layout: OuroPageLayout, isRefreshing: Bool = false,
                 refreshLabel: String = OuroPageMetrics.refreshLabel, refreshingLabel: String = OuroPageMetrics.refreshingLabel,
                 onRefresh: (@MainActor () async -> Void)? = nil, content: Content, footer: AnyView?) {
        OuroAccessibleName.check(title, as: "OuroPage's title")
        OuroAccessibleName.check(refreshLabel, as: "OuroPage's refreshLabel")
        OuroAccessibleName.check(refreshingLabel, as: "OuroPage's refreshingLabel")
        assert(fill.map(OuroFillColors.isColor) ?? true, "OuroPage's fill is # and six hex digits, such as #6b3f1d.")
        self.title = title
        hideTitle = hides && fill == nil && onRefresh == nil
        self.fill = fill
        self.layout = layout
        self.isRefreshing = isRefreshing
        self.refreshLabel = refreshLabel
        self.refreshingLabel = refreshingLabel
        self.onRefresh = onRefresh
        self.content = content
        self.footer = footer
    }

    private var isBusy: Bool { isRefreshing || refresh.isAsking }
    private var hasButton: Bool { onRefresh != nil && hasPointer }
    private var footerStays: Bool { room.stays(footer: footerHeight) }
    /// Whether the title goes in the bar, or nowhere. Otherwise it is the first thing in the page.
    private var titleFits: Bool {
        if hideTitle { return true }
        #if os(macOS)
        return true
        #else
        guard let width, let titleSize else { return true }
        return OuroPageMetrics.titleFits(titleSize, width: width, hasButton: hasButton)
        #endif
    }

    public var body: some View {
        let style = OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast)
        let palette = OuroPagePalette(style: style, fill: fill)
        framed(palette)
            .ouroPageHeight { (room.page, room.below) = ($0, $1) }
            .background(Color(palette.page), ignoresSafeAreaEdges: .all)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text(title))
            .onChange(of: isBusy) { _, busy in if busy { OuroAnnounce.post(refreshingLabel, priority: .default) } }
            // By how often too: an answer that comes at once leaves nothing else changed.
            .onChange(of: OuroPageRefresh.Turn(asked: refresh.asked, isBusy: isBusy)) { _, now in if !now.isBusy { refresh.end() } }
            .onDisappear { refresh.end() }
            .modifier(OuroPagePointer(isHere: $hasPointer))
    }

    private func ask() {
        guard !isRefreshing, let onRefresh else { return }
        refresh.ask(onRefresh)
    }

    // MARK: The bar

    #if os(macOS)
    /// The page draws its own bar on a Mac. The window's toolbar isn't the page's to take, and Tab reaches what is in it last,
    /// where the refresh button is the first stop.
    private func framed(_ palette: OuroPagePalette) -> some View {
        VStack(spacing: 0) {
            if !hideTitle {
                heading(palette)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, OuroPageMetrics.margin + (hasButton ? OuroPageMetrics.refreshTarget : 0))
                    .frame(minHeight: OuroPageMetrics.barHeight)
                    .overlay(alignment: .trailing) { if hasButton { button(palette).padding(.trailing, 6) } }
                    .background(Color(palette.bar), ignoresSafeAreaEdges: [.top, .horizontal])
                    .overlay(alignment: .bottom) { line(palette) }
            }
            scroll(palette)
        }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .toolbarColorScheme(palette.hasWhiteWords.map { $0 ? .dark : .light }, for: .windowToolbar)
    }
    #else
    private func framed(_ palette: OuroPagePalette) -> some View {
        NavigationStack {
            scroll(palette)
                .overlay(alignment: .top) { if !hideTitle { line(palette) } }
                .background(alignment: .topLeading) { measured }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .background(Color(palette.page), ignoresSafeAreaEdges: .all)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbarVisibility(hideTitle ? .hidden : .automatic, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        // The bar would put the title back in an empty place.
                        if hideTitle { EmptyView() } else if titleFits { heading(palette).lineLimit(1).fixedSize().dynamicTypeSize(textSize) } else { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
                    }
                    if hasButton { OuroPageBarItem { button(palette) } }
                }
                .toolbarBackground(Color(palette.bar), for: .navigationBar)
                .toolbarBackgroundVisibility(.visible, for: .navigationBar)
                .toolbarColorScheme(palette.hasWhiteWords.map { $0 ? .dark : .light }, for: .navigationBar)
                .modifier(OuroTitleStays())
        }
    }

    /// The title as the bar would draw it, to see whether it fits there.
    private var measured: some View {
        Text(title).font(.headline).lineLimit(1).fixedSize().hidden().accessibilityHidden(true)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { titleSize = $0 }
    }
    #endif

    private func heading(_ palette: OuroPagePalette) -> some View {
        Text(title).font(.headline).multilineTextAlignment(.center).foregroundStyle(Color(palette.title))
            .accessibilityAddTraits(.isHeader)
            .accessibilityHeading(.h1)
            .modifier(action)
    }

    @ViewBuilder private func line(_ palette: OuroPagePalette) -> some View {
        if let line = palette.line { Color(line).frame(height: 1).ignoresSafeArea(edges: .horizontal).allowsHitTesting(false).accessibilityHidden(true) }
    }

    private func button(_ palette: OuroPagePalette) -> some View {
        OuroPageRefreshButton(name: refreshLabel, value: isBusy ? refreshingLabel : nil, symbol: Color(palette.title), ring: Color(palette.ring), isBusy: isBusy, action: ask)
    }

    private var action: OuroPageAction { OuroPageAction(name: onRefresh == nil ? nil : refreshLabel, perform: ask) }

    // MARK: What it holds

    private func scroll(_ palette: OuroPagePalette) -> some View {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                held
                if let footer {
                    OuroPageFooter(parts: footer, stays: footerStays, height: footerHeight, covered: room.covered, page: Color(palette.page), line: Color(footerLine), focus: focus) { footerHeight = $0 }
                }
            }
            .background { if footer != nil { OuroPageFocusMark(focus: focus).accessibilityHidden(true) } }
            .accessibilityElement(children: .contain)
            .modifier(action)
        }
        .safeAreaPadding(.bottom, footer != nil && footerStays ? footerHeight : 0)
        .scrollPosition($spot)
        .scrollBounceBehavior(onRefresh == nil ? .automatic : .always)
        .onScrollGeometryChange(for: OuroPagePlace.View.self) { .init(top: $0.contentOffset.y, inset: $0.contentInsets.top) } action: { _, now in place.saw(now) }
        // The page scrolls equally far either way, but for a moment in between it is shorter by the footer.
        .onChange(of: footerStays) { keepPlace() }
        .modifier(OuroPagePull(pull: onRefresh == nil ? nil : pull))
        .onGeometryChange(for: OuroPageRoom.self) { .init(clear: $0.size.height, covered: $0.safeAreaInsets) } action: { (room.clear, room.covered) = ($0.clear, $0.covered) }
        .overlay(alignment: .top) {
            // Nothing shows through behind the clock when there is no bar to cover it.
            if hideTitle { Color(palette.page).frame(height: room.covered.top).ignoresSafeArea(edges: .horizontal).offset(y: -room.covered.top).accessibilityHidden(true) }
        }
        .background { if onRefresh != nil, !hasButton { keys } }
    }

    private func keepPlace() {
        if let y = place.line { spot.scrollTo(y: y) }
        Task {
            // Once it is laid out: what has the focus can have gone behind the footer, or below the page's end with it.
            try? await Task.sleep(for: .milliseconds(20))
            // A footer that stays is in view wherever the page is.
            if !(footerStays && focus.isInFooter), let by = focus.outOfView() { spot.scrollTo(y: (place.line ?? 0) + by) }
        }
    }

    private var footerLine: Color.Resolved { OuroInk.r(OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast).colors.border) }

    private var held: some View {
        VStack(spacing: 0) {
            if isBusy, !hasButton, !refresh.isPulled {
                OuroSpinner(label: refreshingLabel, size: .lg, tone: .primary).padding(.vertical, OuroPageMetrics.margin)
            }
            // Not lazy: a lazy stack guesses the height of rows it hasn't drawn, and the reader's row would move by the error.
            VStack(alignment: .leading, spacing: layout == .inset ? OuroPageMetrics.gap : 0) {
                if !titleFits {
                    Text(title).font(.headline).foregroundStyle(Color(OuroPagePalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast)).title))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityHeading(.h1)
                        .modifier(action)
                        .padding(layout == .inset ? 0 : OuroPageMetrics.margin)
                }
                Group(subviews: content) { rows in
                    ForEach(rows) { row in row.modifier(OuroPageRow(id: AnyHashable(row.id), isOwn: false)) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(layout == .inset ? OuroPageMetrics.margin : 0)
        }
        .environment(\.ouroIsOnEdgePage, layout == .edge)
        .backgroundPreferenceValue(OuroPageRows.self) { rows in
            Color.clear.accessibilityHidden(true)
                .onGeometryChange(for: Int.self) { [place] geometry in
                    place.laid(rows.map { row in
                        let frame = geometry[row.bounds]
                        return .init(id: row.id, top: frame.minY, bottom: frame.maxY)
                    }, width: geometry.size.width)
                } action: { _ in
                    // In the same frame as the new rows, so nobody sees them move.
                    if let to = place.follow() { spot.scrollTo(y: to) }
                }
        }
        #if os(iOS)
        .background { OuroPagePullTint(color: Color(OuroLoadingPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast)).fill(.primary, style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast)))) }
        #endif
    }

    private func pull() async {
        refresh.isPulled = true
        ask()
        await refresh.ended()
        refresh.isPulled = false
    }

    /// Command-R where the bar has no button to take it. `hidden()` keeps it from screen readers; `opacity(0)` with
    /// `accessibilityHidden` didn't.
    private var keys: some View {
        Button(refreshLabel, action: ask).keyboardShortcut("r", modifiers: .command).hidden()
    }
}

// MARK: - Refreshing

/// One refresh at a time: from the moment a person asks until the app has answered.
@MainActor @Observable final class OuroPageRefresh {
    struct Turn: Equatable { var asked: Int, isBusy: Bool }

    private(set) var isAsking = false
    private(set) var asked = 0
    /// The system's own spinner shows, under the bar.
    var isPulled = false
    @ObservationIgnored private var waiting: [AsyncStream<Never>.Continuation] = []

    func ask(_ work: @escaping @MainActor () async -> Void) {
        guard !isAsking else { return }
        isAsking = true
        asked += 1
        // Its own task: SwiftUI can cancel the one a pull runs in.
        Task {
            await work()
            isAsking = false
        }
    }

    /// Waits until the page isn't busy any more, or has gone.
    func ended() async {
        let (stream, end) = AsyncStream.makeStream(of: Never.self)
        waiting.append(end)
        for await _ in stream {}
    }

    func end() {
        waiting.forEach { $0.finish() }
        waiting = []
    }
}

private struct OuroPagePull: ViewModifier {
    let pull: (@MainActor () async -> Void)?

    func body(content: Content) -> some View {
        #if os(macOS)
        content
        #else
        if let pull { content.refreshable { await pull() } } else { content }
        #endif
    }
}

private struct OuroPageAction: ViewModifier {
    let name: String?
    let perform: @MainActor () -> Void

    func body(content: Content) -> some View {
        // The condition is inside, so the page keeps its place when an app starts or stops offering a refresh.
        content.accessibilityActions { if let name { Button(name, action: perform) } }
    }
}

private struct OuroPageRefreshButton: View {
    let name: String
    let value: String?
    let symbol: Color
    let ring: Color
    let isBusy: Bool
    let action: @MainActor () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.clockwise")
                .opacity(isBusy ? 0 : 1)
                .overlay { if isBusy { OuroBusySpinner() } }
                .font(.body.weight(.semibold))
                // The bar is as tall as its target and no taller, at every text size.
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                .foregroundStyle(symbol)
                .frame(width: OuroPageMetrics.refreshDrawn, height: OuroPageMetrics.refreshDrawn)
                .overlay {
                    if isFocused {
                        Circle().stroke(ring, lineWidth: OuroChoiceMetrics.focusRingWidth)
                            .padding(-OuroChoiceMetrics.focusRingOffset - OuroChoiceMetrics.focusRingWidth / 2)
                    }
                }
                .frame(width: OuroPageMetrics.refreshTarget, height: OuroPageMetrics.refreshTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.ouroPress)
        .focused($isFocused)
        .focusEffectDisabled()
        .keyboardShortcut("r", modifiers: .command)
        .accessibilityLabel(Text(name))
        // While it refreshes it says so, keeps the focus, and does nothing.
        .accessibilityValue(Text(value ?? ""))
    }
}

#if os(iOS)
/// The refresh button on no surface: on iOS 26 a bar gives its items glass.
private struct OuroPageBarItem<Button: View>: ToolbarContent {
    @ViewBuilder let button: Button

    var body: some ToolbarContent {
        #if canImport(SwiftUICore, _version: 7.0)
        if #available(iOS 26, *) {
            ToolbarItem(placement: .primaryAction) { button }.sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .primaryAction) { button }
        }
        #else
        ToolbarItem(placement: .primaryAction) { button }
        #endif
    }
}

/// Gives the system's pull spinner the theme's primary. SwiftUI has no way to: a `tint` doesn't reach it.
private struct OuroPagePullTint: UIViewRepresentable {
    let color: Color

    final class Finder: UIView {
        var color: UIColor? { didSet { paint() } }
        override func didMoveToWindow() { super.didMoveToWindow(); paint() }
        override func layoutSubviews() { super.layoutSubviews(); paint() }

        private func paint() {
            guard window != nil else { return }
            // SwiftUI can add the control after this view.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let scroll = sequence(first: superview) { $0?.superview }.lazy.compactMap { $0 as? UIScrollView }.first
                scroll?.refreshControl?.tintColor = color
            }
        }
    }

    func makeUIView(context: Context) -> Finder {
        let view = Finder()
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ view: Finder, context: Context) { view.color = UIColor(color) }
}
#endif

/// Whether a person has a pointer: always on a Mac, and on an iPhone or iPad with a mouse or trackpad.
private struct OuroPagePointer: ViewModifier {
    @Binding var isHere: Bool

    @MainActor static var isHere: Bool {
        #if os(iOS)
        !GCMouse.mice().isEmpty
        #else
        OuroInput.current == .pointer
        #endif
    }

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .onReceive(NotificationCenter.default.publisher(for: .GCMouseDidConnect)) { _ in isHere = Self.isHere }
            .onReceive(NotificationCenter.default.publisher(for: .GCMouseDidDisconnect)) { _ in isHere = Self.isHere }
        #else
        content
        #endif
    }
}

extension EnvironmentValues {
    /// Rows run from side to side here, so a row's colour goes on past the safe area at its sides.
    @Entry var ouroIsOnEdgePage = false
}

// MARK: - The reader's place

/// Where someone further down a page is. SwiftUI keeps the scroll's distance from the top, so rows that come in above would push
/// theirs down by their whole height; the page goes with their row instead.
///
/// SwiftUI can measure off the main thread, so everything here is behind a lock.
final class OuroPagePlace: Sendable {
    struct View: Equatable { var top: CGFloat = 0, inset: CGFloat = 0 }
    struct Row {
        nonisolated(unsafe) let id: AnyHashable
        var top: CGFloat
        var bottom: CGFloat
    }
    private struct State: Sendable {
        var view = View()
        var width: CGFloat = 0
        var rows: [Row] = []
        /// How far the reader's row has moved since the page last followed it.
        var owed: CGFloat = 0
        var turns = 0
    }
    private let state = Mutex(State())

    func saw(_ view: View) { state.withLock { $0.view = view } }

    /// How far down someone is; nil at the very top.
    var line: CGFloat? {
        let view = state.withLock { $0.view }
        return view.top + view.inset > 0.5 ? view.top + view.inset : nil
    }

    /// The rows as they are now laid out. Returns how many times the page has had to follow the reader's row.
    func laid(_ rows: [Row], width: CGFloat) -> Int {
        state.withLock { state in
            // A new width lays every row out again, and SwiftUI keeps the place through that itself.
            if state.width == width {
                let moved = Self.move(from: state.rows, to: rows, line: state.view.top + state.view.inset + state.owed)
                // Less is a rounding error, which a scroll makes over and over.
                if abs(moved) > 0.01 {
                    state.owed += moved
                    state.turns += 1
                }
            }
            (state.rows, state.width) = (rows, width)
            return state.turns
        }
    }

    /// Where the page has to scroll to, if it has to. `scrollTo(y:)` counts from the content's top, which shows under the bar, and
    /// a scroll view's offset from behind it.
    func follow() -> CGFloat? {
        state.withLock { state in
            defer { state.owed = 0 }
            guard state.owed != 0 else { return nil }
            state.view.top += state.owed
            return state.view.top + state.view.inset
        }
    }

    /// How far to scroll so that the row at `line`, the top of what shows, stays where it is. Nothing at the very top, where new
    /// rows are what the person wants to see. When that row has gone, the next one that is still there stays, and with none the
    /// last one before it.
    static func move(from was: [Row], to now: [Row], line: CGFloat) -> CGFloat {
        guard line > 0.5 else { return 0 }
        let next = Dictionary(now.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let first = was.firstIndex { $0.bottom - line > 0.5 } ?? was.count
        if let row = was[first...].first(where: { next[$0.id] != nil }), let there = next[row.id] { return max(there.top - row.top, -line) }
        if let row = was[..<first].last(where: { next[$0.id] != nil }), let there = next[row.id] { return max(there.bottom - row.bottom, -line) }
        return 0
    }
}

private struct OuroPageRowBounds: @unchecked Sendable {
    let id: AnyHashable, bounds: Anchor<CGRect>
}

private struct OuroPageRows: PreferenceKey {
    static var defaultValue: [OuroPageRowBounds] { [] }
    static func reduce(value: inout [OuroPageRowBounds], nextValue: () -> [OuroPageRowBounds]) { value += nextValue() }
}

/// One of the rows an ``OuroPage`` keeps a reader's place by. With `isOwn` false it counts only when nothing in it does.
package struct OuroPageRow: ViewModifier {
    let id: AnyHashable
    let isOwn: Bool

    package init(id: AnyHashable, isOwn: Bool = true) {
        self.id = id
        self.isOwn = isOwn
    }

    package func body(content: Content) -> some View {
        content.transformAnchorPreference(key: OuroPageRows.self, value: .bounds) { rows, bounds in
            if isOwn || rows.isEmpty { rows = [OuroPageRowBounds(id: id, bounds: bounds)] }
        }
    }
}
