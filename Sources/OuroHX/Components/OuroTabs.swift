public import SwiftUI

/// One tab of an ``OuroTabs``.
public struct OuroTab<Value: Hashable>: Identifiable {
    public let value: Value
    public let label: String
    public let disabled: Bool
    public var id: Value { value }

    public init(_ label: String, value: Value, disabled: Bool = false) {
        OuroAccessibleName.check(label, as: "OuroTab's label")
        self.value = value
        self.label = label
        self.disabled = disabled
    }
}

/// The resolved colours of a tab list as seen: a tab's words read at 5:1 on the page (7:1 under increased contrast),
/// core claim `contrast.text`, the selected one in the foreground; the line under the selected tab and the rule under
/// the list are graphics, so each reads at 3:1 (WCAG 1.4.11).
public struct OuroTabsPalette: Sendable {
    public var selected: Color.Resolved
    public var unselected: Color.Resolved
    public var line: Color.Resolved
    public var rule: Color.Resolved
    public var ring: Color.Resolved
    public var surface: Color.Resolved

    public init(style: OuroHXStyle) {
        let c = style.colors
        let page = OuroInk.r(c.background)
        let graphic = style.contrast == .increased ? OuroColor.increasedLineContrast : 3
        surface = page
        selected = OuroInk.readable(OuroInk.r(c.foreground), on: page, style)
        unselected = OuroInk.readable(OuroInk.r(c.mutedForeground), on: page, style)
        line = OuroColor.push(OuroInk.r(c.primary), against: page, to: graphic)
        rule = OuroColor.push(OuroInk.r(c.border), against: page, to: style.contrast == .increased ? graphic : 1.2)
        ring = OuroColor.push(OuroInk.r(c.ring), against: page, to: graphic)
    }
}

/// Metrics and keyboard rules every ``OuroTabs`` shares, as data.
public enum OuroTabsMetrics {
    /// A tab's height: 44 points to touch (core claim `target.touch`), 36 with a pointer.
    public static func tabHeight(_ input: OuroInput) -> CGFloat { input == .touch ? 44 : 36 }
    /// The selected tab's line.
    public static let lineWidth: CGFloat = 2
    /// The rule under the whole list.
    public static let ruleWidth: CGFloat = 1
    /// A tab's side padding.
    public static let tabPadding: CGFloat = 12

    /// What VoiceOver reads as a tab's value: where it stands, "2 of 3", so a person knows the list's size.
    public static func position(index: Int, count: Int) -> String { "Tab \(index + 1) of \(count)" }

    /// The tab an arrow key moves to from `current`, skipping disabled tabs and wrapping at the ends, or nil when no
    /// other tab is enabled. `forward` follows reading order; in a right-to-left layout the caller flips it.
    public static func neighbor(of current: Int, count: Int, forward: Bool, isDisabled: (Int) -> Bool) -> Int? {
        guard count > 1, current >= 0, current < count else { return nil }
        for step in 1..<count {
            let next = ((current + (forward ? step : -step)) % count + count) % count
            if !isDisabled(next) { return next }
        }
        return nil
    }

    /// The first and last enabled tabs, for Home and End.
    public static func edge(count: Int, last: Bool, isDisabled: (Int) -> Bool) -> Int? {
        let indices = last ? Array((0..<count).reversed()) : Array(0..<count)
        return indices.first { !isDisabled($0) }
    }
}

/// Ouro HX's tabs: a row of tabs that switch the panel beneath it in place, with a line that slides to the selected
/// one, web's `Tabs`.
///
/// ```swift
/// @State private var tab = Section.ingredients
/// OuroTabs("Recipe", selection: $tab, tabs: [
///     OuroTab("Ingredients", value: Section.ingredients),
///     OuroTab("Method", value: Section.method),
/// ]) { section in
///     switch section { case .ingredients: IngredientList(); case .method: Steps() }
/// }
/// ```
///
/// Use ``OuroSegmentedControl`` instead when the choice changes how one view looks rather than which content shows.
/// Each tab is at least 44 points tall to touch. The line slides on the layout motion (it jumps under Reduce Motion,
/// where the panel crossfades), with a selection tick to feel. VoiceOver finds the list by its label as a tab bar and
/// each tab as a selectable button that says its place ("Tab 2 of 3"). On a keyboard the left and right arrows move to
/// the next enabled tab and select it, Home and End go to the first and last. A row wider than its space scrolls.
public struct OuroTabs<Value: Hashable, Panel: View>: View {
    let label: String
    @Binding var selection: Value
    let tabs: [OuroTab<Value>]
    let panel: (Value) -> Panel
    @Namespace private var lineSpace
    #if os(macOS)
    @State private var focused = false
    #else
    @FocusState private var focused: Bool
    #endif
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var direction
    @Environment(\.isEnabled) private var isEnabled

    public init(_ label: String, selection: Binding<Value>, tabs: [OuroTab<Value>], @ViewBuilder panel: @escaping (Value) -> Panel) {
        OuroAccessibleName.check(label, as: "OuroTabs' label")
        self.label = label
        self._selection = selection
        self.tabs = tabs
        self.panel = panel
    }

    public var body: some View {
        let palette = OuroTabsPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        VStack(alignment: .leading, spacing: 16) {
            list(palette)
            panel(selection)
                .id(selection)
                .transition(.opacity)
                .animation(OuroMotion.animation(.base, reduceMotion: reduceMotion), value: selection)
        }
        .ouroHaptic(.selected, trigger: selection)
    }

    private var selectedIndex: Int { tabs.firstIndex { $0.value == selection } ?? 0 }
    /// The one the keyboard is on: the one chosen, or the first that can be when none is.
    private var focusedIndex: Int? { tabs.firstIndex { $0.value == selection } ?? tabs.firstIndex { !$0.disabled } }

    private func select(_ index: Int?) {
        guard let index, tabs.indices.contains(index), tabs[index].value != selection else { return }
        withAnimation(OuroMotion.animation(.layout, reduceMotion: reduceMotion)) { selection = tabs[index].value }
    }

    private func list(_ palette: OuroTabsPalette) -> some View {
        strip(palette)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color(palette.rule)).frame(height: OuroTabsMetrics.ruleWidth)
        }
        #if os(macOS)
        .ouroChoiceStop(focused: $focused, isOn: tabs.contains { !$0.disabled }) { key in
            if key == .space { select(focusedIndex); return true }
            return take(key)
        }
        #else
        .focusable(isEnabled)
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow, .home, .end]) { take($0.key) ? .handled : .ignored }
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(label))
        .accessibilityAddTraits(.isTabBar)
    }

    private func strip(_ palette: OuroTabsPalette) -> some View {
        let row = ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                    tabButton(tab, index: index, palette)
                }
            }
        }
        #if os(macOS)
        // A key can choose a tab that is out of sight, and Tab can come to one.
        return ScrollViewReader { scroll in
            row
                .onChange(of: selection) { show(selectedIndex, scroll) }
                .onChange(of: focused) { if focused, let focusedIndex { show(focusedIndex, scroll) } }
        }
        #else
        return row
        #endif
    }

    #if os(macOS)
    private func show(_ index: Int, _ scroll: ScrollViewProxy) {
        guard tabs.indices.contains(index) else { return }
        withAnimation(OuroMotion.animation(.layout, reduceMotion: reduceMotion)) { scroll.scrollTo(tabs[index].id) }
    }
    #endif

    private func take(_ key: KeyEquivalent) -> Bool {
        let next: Int?
        switch key {
        case .leftArrow, .rightArrow:
            next = OuroTabsMetrics.neighbor(of: selectedIndex, count: tabs.count, forward: (key == .rightArrow) == (direction == .leftToRight), isDisabled: { tabs[$0].disabled })
            if next == nil { return false }
        case .home, .end: next = OuroTabsMetrics.edge(count: tabs.count, last: key == .end) { tabs[$0].disabled }
        default: return false
        }
        select(next)
        return true
    }

    private func tabButton(_ tab: OuroTab<Value>, index: Int, _ palette: OuroTabsPalette) -> some View {
        let on = tab.value == selection
        return Button {
            guard !on else { return }
            select(index)
        } label: {
            Text(tab.label)
                .font(OuroInput.current == .touch ? .body.weight(.medium) : .subheadline.weight(.medium))
                .foregroundStyle(Color(on ? palette.selected : palette.unselected))
                .lineLimit(1)
                .padding(.horizontal, OuroTabsMetrics.tabPadding)
                .frame(minHeight: OuroTabsMetrics.tabHeight(.current))
                .overlay(alignment: .bottom) {
                    if on {
                        Rectangle()
                            .fill(Color(palette.line))
                            .frame(height: OuroTabsMetrics.lineWidth)
                            .matchedGeometryEffect(id: "line", in: lineSpace)
                    }
                }
                .overlay {
                    if index == focusedIndex && ouroShowsRing(focused: focused) {
                        RoundedRectangle(cornerRadius: theme.radius(.sm), style: .continuous)
                            .strokeBorder(Color(palette.ring), lineWidth: 2)
                            .padding(2)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(OuroTabPressStyle())
        #if os(macOS)
        // The list is the one Tab stop, as on the web; its arrows choose.
        .focusable(false)
        #endif
        .disabled(tab.disabled)
        .opacity(tab.disabled ? 0.5 : 1)
        .accessibilityLabel(Text(tab.label))
        .accessibilityValue(Text(OuroTabsMetrics.position(index: index, count: tabs.count)))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct OuroTabPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(OuroMotion.pressScale(isPressed: configuration.isPressed, reduceMotion: reduceMotion))
            .animation(OuroMotion.animation(configuration.isPressed ? .pressIn : .pressOut, reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}
