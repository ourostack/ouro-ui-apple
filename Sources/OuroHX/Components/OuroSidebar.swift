public import SwiftUI

/// One link or button of an ``OuroSidebar``, web's `SidebarItem`. It holds one level of nested items.
public struct OuroSidebarItem<ID: Hashable>: Identifiable {
    public let id: ID
    public let label: String
    public let systemImage: String?
    /// A count or word beside the label ("12"), which VoiceOver reads after it ("Inbox, 12").
    public let badge: String?
    public let disabled: Bool
    public let items: [OuroSidebarItem<ID>]

    public init(_ label: String, id: ID, systemImage: String? = nil, badge: String? = nil, disabled: Bool = false, items: [OuroSidebarItem<ID>] = []) {
        OuroAccessibleName.check(label, as: "OuroSidebarItem's label")
        self.id = id
        self.label = label
        self.systemImage = systemImage
        self.badge = badge
        self.disabled = disabled
        self.items = items
    }
}

/// A titled run of items in an ``OuroSidebar``; a section without a label has no heading.
public struct OuroSidebarSection<ID: Hashable>: Identifiable {
    public let label: String?
    public let items: [OuroSidebarItem<ID>]
    public var id: String { label ?? "" }

    public init(_ label: String? = nil, items: [OuroSidebarItem<ID>]) {
        if let label { OuroAccessibleName.check(label, as: "OuroSidebarSection's label") }
        self.label = label
        self.items = items
    }
}

/// The resolved colours of a sidebar as seen. Every label reads at 5:1 on what is behind it (7:1 under increased
/// contrast), core claim `contrast.text`, the current page's on its own fill; the current page's bar, the rule at the
/// sidebar's end and the focus ring are graphics, so each reads at 3:1 (WCAG 1.4.11).
public struct OuroSidebarPalette: Sendable {
    public var label: Color.Resolved
    public var muted: Color.Resolved
    public var heading: Color.Resolved
    public var currentLabel: Color.Resolved
    public var currentFill: Color.Resolved
    public var hoverFill: Color.Resolved
    public var bar: Color.Resolved
    public var badgeLabel: Color.Resolved
    public var badgeFill: Color.Resolved
    public var rule: Color.Resolved
    public var ring: Color.Resolved
    public var surface: Color.Resolved

    public init(style: OuroHXStyle) {
        let c = style.colors
        let page = OuroInk.r(c.background)
        let graphic = style.contrast == .increased ? OuroColor.increasedLineContrast : 3
        surface = page
        label = OuroInk.readable(OuroInk.r(c.foreground), on: page, style)
        muted = OuroInk.readable(OuroInk.r(c.mutedForeground), on: page, style)
        heading = muted
        currentFill = OuroColor.mix(page, OuroInk.r(c.accent), 1)
        hoverFill = OuroColor.mix(page, OuroInk.r(c.accent), 0.5)
        currentLabel = OuroInk.readable(OuroInk.r(c.accentForeground), on: currentFill, style)
        badgeFill = OuroInk.r(c.muted)
        badgeLabel = OuroInk.readable(OuroInk.r(c.mutedForeground), on: badgeFill, style)
        bar = OuroColor.push(OuroInk.r(c.primary), against: currentFill, to: graphic)
        rule = OuroColor.push(OuroInk.r(c.border), against: page, to: style.contrast == .increased ? graphic : 1.2)
        ring = OuroColor.push(OuroInk.r(c.ring), against: page, to: graphic)
    }
}

/// Metrics and wording every ``OuroSidebar`` shares, as data.
public enum OuroSidebarMetrics {
    /// The sidebar's width: web's 16rem.
    public static let width: CGFloat = 256
    /// Its width collapsed to a rail of icons.
    public static let railWidth: CGFloat = 64
    /// The bar at the start edge of the current page, distinct from a hover or press fill.
    public static let barWidth: CGFloat = 3
    /// A row's height: 44 points to touch (core claim `target.touch`), 36 with a pointer.
    public static func rowHeight(_ input: OuroInput) -> CGFloat { input == .touch ? 44 : 36 }
    /// How far a nested row steps in.
    public static let indent: CGFloat = 20
    public static let collapseLabel = "Collapse sidebar"
    public static let expandLabel = "Expand sidebar"
    public static let currentValue = "Current page"

    /// What VoiceOver reads for a row: the label, then its badge.
    public static func name(_ label: String, badge: String?) -> String {
        guard let badge, !badge.trimmingCharacters(in: .whitespaces).isEmpty else { return label }
        return "\(label), \(badge)"
    }

    /// Whether the sidebar is a rail: the person's choice, but never on a narrow phone where it is a full drawer.
    public static func isRail(collapsed: Bool, compactWidth: Bool) -> Bool { collapsed && !compactWidth }
}

/// Ouro HX's sidebar: the column of links down the side of an app, in sections, web's `Sidebar`.
///
/// ```swift
/// @State private var page: Page? = .recipes
/// OuroSidebar("Main", selection: $page, sections: [
///     OuroSidebarSection(items: [OuroSidebarItem("Recipes", id: Page.recipes, systemImage: "book")]),
///     OuroSidebarSection("Library", items: [OuroSidebarItem("Cookbooks", id: Page.cookbooks, systemImage: "books.vertical", badge: "3")]),
/// ])
/// ```
///
/// The current page has a fill and a bar at the start edge, distinct from the hover and press shades. Pass
/// `collapsed` to let the person fold it to a rail of icons, each still named for VoiceOver. A row is at least 44
/// points tall to touch; every row is a button, so Tab and full keyboard access reach it, and VoiceOver hears the
/// list by its label with the current page as "Current page". Use ``OuroTabs`` instead for views of one page.
public struct OuroSidebar<ID: Hashable, Header: View>: View {
    let label: String
    @Binding var selection: ID?
    let sections: [OuroSidebarSection<ID>]
    let collapsed: Binding<Bool>?
    let header: Header
    @State private var open: Set<ID> = []
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(
        _ label: String,
        selection: Binding<ID?>,
        sections: [OuroSidebarSection<ID>],
        collapsed: Binding<Bool>? = nil,
        @ViewBuilder header: () -> Header
    ) {
        OuroAccessibleName.check(label, as: "OuroSidebar's label")
        self.label = label
        self._selection = selection
        self.sections = sections
        self.collapsed = collapsed
        self.header = header()
    }

    private var rail: Bool { OuroSidebarMetrics.isRail(collapsed: collapsed?.wrappedValue ?? false, compactWidth: sizeClass == .compact) }

    public var body: some View {
        let palette = OuroSidebarPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        VStack(alignment: .leading, spacing: 0) {
            if !rail { header.padding(.horizontal, 12).padding(.bottom, 8) }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(sections) { section in
                        VStack(alignment: .leading, spacing: 2) {
                            if let title = section.label, !rail {
                                Text(title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color(palette.heading))
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.horizontal, 12)
                                    .padding(.bottom, 4)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            ForEach(section.items) { item in
                                row(item, depth: 0, palette)
                                if open.contains(item.id) && !rail {
                                    ForEach(item.items) { child in row(child, depth: 1, palette) }
                                }
                            }
                        }
                    }
                }
                .padding(8)
            }
            .scrollBounceBehavior(.basedOnSize)
            if let collapsed { collapseButton(collapsed, palette) }
        }
        .frame(width: rail ? OuroSidebarMetrics.railWidth : OuroSidebarMetrics.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(palette.surface))
        .overlay(alignment: .trailing) { Rectangle().fill(Color(palette.rule)).frame(width: 1) }
        .animation(OuroMotion.animation(.layout, reduceMotion: reduceMotion), value: rail)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(label))
    }

    private func row(_ item: OuroSidebarItem<ID>, depth: Int, _ palette: OuroSidebarPalette) -> some View {
        let current = selection == item.id
        let nested = !item.items.isEmpty
        let expanded = open.contains(item.id)
        let press = {
            if nested && !rail {
                withAnimation(OuroMotion.animation(.layout, reduceMotion: reduceMotion)) {
                    if expanded { open.remove(item.id) } else { open.insert(item.id) }
                }
            } else {
                selection = item.id
            }
        }
        return Button(action: press) {
            HStack(alignment: typeSize.isAccessibilitySize ? .top : .center, spacing: 10) {
                if let image = item.systemImage {
                    Image(systemName: image)
                        .frame(minWidth: 22)
                        .accessibilityHidden(true)
                }
                if !rail {
                    if typeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.label)
                                .font(.body)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            if let badge = item.badge {
                                sidebarBadge(badge, palette)
                            }
                        }
                        Spacer(minLength: 4)
                    } else {
                        Text(item.label)
                            .font(.body)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        if let badge = item.badge {
                            sidebarBadge(badge, palette)
                        }
                    }
                    if nested {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                            .accessibilityHidden(true)
                    }
                }
            }
            .foregroundStyle(Color(current ? palette.currentLabel : palette.label))
            .padding(.leading, 12 + CGFloat(depth) * OuroSidebarMetrics.indent)
            .padding(.trailing, 12)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: OuroSidebarMetrics.rowHeight(.current), alignment: rail ? .center : .leading)
            .background {
                RoundedRectangle(cornerRadius: theme.radius(.md), style: .continuous)
                    .fill(current ? Color(palette.currentFill) : Color.clear)
            }
            .overlay(alignment: .leading) {
                if current {
                    Capsule(style: .continuous)
                        .fill(Color(palette.bar))
                        .frame(width: OuroSidebarMetrics.barWidth)
                        .padding(.vertical, 8)
                }
            }
            .contentShape(Rectangle()) // not the outline (#606)
        }
        .buttonStyle(.ouroPress)
        .ouroKeyStop(.inside, press)
        .disabled(item.disabled)
        .opacity(item.disabled ? 0.5 : 1)
        .ouroHaptic(.selected, trigger: current) { _, now in now }
        .accessibilityLabel(Text(OuroSidebarMetrics.name(item.label, badge: item.badge)))
        .accessibilityValue(Text(current ? OuroSidebarMetrics.currentValue : nested ? (expanded ? "Expanded" : "Collapsed") : ""))
        .accessibilityAddTraits(current ? .isSelected : [])
        .help(rail ? item.label : "")
    }

    private func sidebarBadge(_ badge: String, _ palette: OuroSidebarPalette) -> some View {
        Text(badge)
            .font(.caption.weight(.medium).monospacedDigit())
            .foregroundStyle(Color(palette.badgeLabel))
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(Color(palette.badgeFill), in: Capsule(style: .continuous))
    }

    private func collapseButton(_ collapsed: Binding<Bool>, _ palette: OuroSidebarPalette) -> some View {
        Button {
            collapsed.wrappedValue.toggle()
        } label: {
            Image(systemName: rail ? "sidebar.right" : "sidebar.left")
                .foregroundStyle(Color(palette.muted))
                .frame(maxWidth: .infinity, minHeight: OuroSidebarMetrics.rowHeight(.current), alignment: rail ? .center : .leading)
                .padding(.horizontal, 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.ouroPress)
        .ouroKeyStop(.inside) { collapsed.wrappedValue.toggle() }
        .accessibilityLabel(Text(rail ? OuroSidebarMetrics.expandLabel : OuroSidebarMetrics.collapseLabel))
    }
}

extension OuroSidebar where Header == EmptyView {
    public init(_ label: String, selection: Binding<ID?>, sections: [OuroSidebarSection<ID>], collapsed: Binding<Bool>? = nil) {
        self.init(label, selection: selection, sections: sections, collapsed: collapsed) { EmptyView() }
    }
}
