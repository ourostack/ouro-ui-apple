public import SwiftUI

/// One conversation in an ``OuroConversationList``, web's `ConversationListItem`.
public struct OuroConversation<ID: Hashable>: Identifiable {
    public let id: ID
    public let title: String
    /// A line of the latest message.
    public let preview: String?
    /// When the latest message arrived, as the app words it ("9:41 AM", "Yesterday").
    public let time: String?
    public let imageURL: URL?
    public let unread: Bool
    /// How many unread messages, which VoiceOver reads ("3 unread"); a count above zero marks the row unread.
    public let unreadCount: Int?
    /// Words the person has started to write, shown in place of the preview after "Draft:".
    public let draft: String?
    /// The ``OuroConversationSection/id`` it sits under; none puts it above the sections.
    public let section: String?
    public let presence: OuroAvatarPresence?

    public init(
        _ title: String,
        id: ID,
        preview: String? = nil,
        time: String? = nil,
        imageURL: URL? = nil,
        unread: Bool = false,
        unreadCount: Int? = nil,
        draft: String? = nil,
        section: String? = nil,
        presence: OuroAvatarPresence? = nil
    ) {
        OuroAccessibleName.check(title, as: "OuroConversation's title")
        self.id = id
        self.title = title
        self.preview = preview
        self.time = time
        self.imageURL = imageURL
        self.unread = unread || (unreadCount ?? 0) > 0
        self.unreadCount = unreadCount
        self.draft = draft
        self.section = section
        self.presence = presence
    }
}

/// A heading that groups conversations in an ``OuroConversationList``; pressing it opens and closes the group.
public struct OuroConversationSection: Identifiable, Sendable {
    public let id: String
    public let title: String

    public init(id: String, title: String) {
        OuroAccessibleName.check(title, as: "OuroConversationSection's title")
        self.id = id
        self.title = title
    }
}

/// How much a conversation row shows: `compact` drops the preview line and uses a smaller avatar.
public enum OuroConversationDensity: String, CaseIterable, Sendable { case comfortable, compact }

/// The resolved colours of a conversation list as seen. Titles, times and previews read at 5:1 (7:1 under increased
/// contrast), core claim `contrast.text`, on the page and on the open row's fill; the unread dot, the open row's bar
/// and the focus ring are graphics, so each reads at 3:1 (WCAG 1.4.11).
public struct OuroConversationListPalette: Sendable {
    public var title: Color.Resolved
    public var secondary: Color.Resolved
    public var heading: Color.Resolved
    public var draft: Color.Resolved
    public var currentFill: Color.Resolved
    public var hoverFill: Color.Resolved
    public var dot: Color.Resolved
    public var bar: Color.Resolved
    public var ring: Color.Resolved
    public var surface: Color.Resolved

    public init(style: OuroHXStyle) {
        let c = style.colors
        let page = OuroInk.r(c.background)
        let graphic = style.contrast == .increased ? OuroColor.increasedLineContrast : 3
        let target = OuroInk.target(style)
        surface = page
        currentFill = OuroColor.mix(page, OuroInk.r(c.accent), 1)
        hoverFill = OuroColor.mix(page, OuroInk.r(c.accent), 0.5)
        title = OuroColor.push(OuroInk.r(c.foreground), against: page, to: target, alsoAgainst: currentFill)
        secondary = OuroColor.push(OuroInk.r(c.mutedForeground), against: page, to: target, alsoAgainst: currentFill)
        heading = OuroInk.readable(OuroInk.r(c.mutedForeground), on: page, style)
        draft = OuroColor.push(OuroInk.r(c.destructive), against: page, to: target, alsoAgainst: currentFill)
        dot = OuroColor.push(OuroInk.r(c.primary), against: page, to: graphic, alsoAgainst: currentFill)
        bar = OuroColor.push(OuroInk.r(c.primary), against: currentFill, to: graphic)
        ring = OuroColor.push(OuroInk.r(c.ring), against: page, to: graphic)
    }
}

/// Metrics, grouping and keyboard rules every ``OuroConversationList`` shares, as data.
public enum OuroConversationListMetrics {
    public static let defaultDraftLabel = "Draft:"
    public static let unreadWord = "unread"
    /// The dot that marks an unread row.
    public static let dotSide: CGFloat = 8
    public static let barWidth: CGFloat = 3

    /// A row's least height: 44 points to touch (core claim `target.touch`), more when it shows its preview.
    public static func rowHeight(_ density: OuroConversationDensity, input: OuroInput) -> CGFloat {
        switch (density, input) {
        case (.compact, .touch): 44
        case (.compact, .pointer): 36
        case (.comfortable, .touch): 64
        case (.comfortable, .pointer): 56
        }
    }

    public static func avatarSize(_ density: OuroConversationDensity) -> OuroAvatarSize { density == .compact ? .sm : .md }

    /// What VoiceOver reads for a row: the title, "unread", the time, the unread count, then the draft or preview.
    public static func name(title: String, unread: Bool, unreadCount: Int?, time: String?, preview: String?, draft: String?, draftLabel: String) -> String {
        var parts = [title]
        if unread { parts.append(unreadCount.map { "\($0) unread" } ?? unreadWord) }
        if let time, !time.isEmpty { parts.append(time) }
        if let draft, !draft.isEmpty { parts.append("\(draftLabel) \(draft)") } else if let preview, !preview.isEmpty { parts.append(preview) }
        return parts.joined(separator: ", ")
    }

    public struct Group<ID: Hashable> {
        public let section: OuroConversationSection?
        public let items: [OuroConversation<ID>]
    }

    /// The rows above the sections, then each section with its rows, in the order given. A row naming a section that
    /// does not exist stays above them, so no conversation is lost.
    public static func groups<ID: Hashable>(_ items: [OuroConversation<ID>], sections: [OuroConversationSection]) -> [Group<ID>] {
        let known = Set(sections.map(\.id))
        var result: [Group<ID>] = []
        let loose = items.filter { $0.section.map { !known.contains($0) } ?? true }
        if !loose.isEmpty { result.append(Group(section: nil, items: loose)) }
        for section in sections {
            let rows = items.filter { $0.section == section.id }
            if !rows.isEmpty { result.append(Group(section: section, items: rows)) }
        }
        return result
    }

    public enum Move: Sendable { case previous, next, first, last }

    /// The row an arrow key, Home or End moves to; stops at the ends, as web's list does.
    public static func target(from current: Int?, count: Int, _ move: Move) -> Int? {
        guard count > 0 else { return nil }
        switch move {
        case .first: return 0
        case .last: return count - 1
        case .next: return min((current ?? -1) + 1, count - 1)
        case .previous: return max((current ?? count) - 1, 0)
        }
    }
}

/// Ouro HX's list of conversations to choose from, web's `ConversationList`.
///
/// ```swift
/// @State private var open: Chat.ID? = "ana"
/// OuroConversationList("Conversations", items: chats, selection: $open)
/// OuroConversationList("Chats", items: chats, sections: [OuroConversationSection(id: "pinned", title: "Pinned")], selection: $open)
/// ```
///
/// Each row shows the avatar, the title, when the latest message arrived and a line of it, and marks an unread
/// conversation with a bold title and a dot. The open row has a fill and a bar at the start edge, distinct from the
/// hover shade. Up and Down move between rows, Home and End jump to the first and last, and Return, Space or a press
/// selects. Rows can group under sections whose headings open and close them. Rows are built as they scroll in, so a
/// long list costs about what a screenful does. VoiceOver finds the list by its label and hears each row as
/// "Ana Lind, unread, 9:41 AM, Lunch?", the open one selected. Use ``OuroItem`` instead for a static list with
/// nothing open, and ``OuroTabs`` for a handful of views that switch in place.
public struct OuroConversationList<ID: Hashable>: View {
    let label: String
    let items: [OuroConversation<ID>]
    let sections: [OuroConversationSection]
    @Binding var selection: ID?
    let density: OuroConversationDensity
    let draftLabel: String
    @State private var closed: Set<String> = []
    @FocusState private var focused: ID?
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(
        _ label: String,
        items: [OuroConversation<ID>],
        sections: [OuroConversationSection] = [],
        selection: Binding<ID?>,
        density: OuroConversationDensity = .comfortable,
        draftLabel: String = OuroConversationListMetrics.defaultDraftLabel
    ) {
        OuroAccessibleName.check(label, as: "OuroConversationList's label")
        self.label = label
        self.items = items
        self.sections = sections
        self._selection = selection
        self.density = density
        self.draftLabel = draftLabel
    }

    private var groups: [OuroConversationListMetrics.Group<ID>] { OuroConversationListMetrics.groups(items, sections: sections) }

    private var visible: [OuroConversation<ID>] {
        groups.flatMap { group in group.section.map { closed.contains($0.id) } ?? false ? [] : group.items }
    }

    public var body: some View {
        let palette = OuroConversationListPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                        if let section = group.section {
                            heading(section, palette)
                        }
                        if !(group.section.map { closed.contains($0.id) } ?? false) {
                            ForEach(group.items) { item in row(item, palette) }
                        }
                    }
                }
                .padding(8)
            }
            .onKeyPress(.upArrow) { move(.previous) }
            .onKeyPress(.downArrow) { move(.next) }
            .onKeyPress(.home) { move(.first) }
            .onKeyPress(.end) { move(.last) }
            .onChange(of: focused) { _, id in
                if let id { withAnimation(OuroMotion.animation(.layout, reduceMotion: reduceMotion)) { proxy.scrollTo(id) } }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(label))
    }

    private func move(_ move: OuroConversationListMetrics.Move) -> KeyPress.Result {
        let rows = visible
        let current = focused.flatMap { id in rows.firstIndex { $0.id == id } } ?? selection.flatMap { id in rows.firstIndex { $0.id == id } }
        guard let next = OuroConversationListMetrics.target(from: current, count: rows.count, move) else { return .ignored }
        focused = rows[next].id
        return .handled
    }

    private func heading(_ section: OuroConversationSection, _ palette: OuroConversationListPalette) -> some View {
        let isClosed = closed.contains(section.id)
        let press = {
            withAnimation(OuroMotion.animation(.layout, reduceMotion: reduceMotion)) {
                if isClosed { closed.remove(section.id) } else { closed.insert(section.id) }
            }
        }
        return Button(action: press) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .rotationEffect(.degrees(isClosed ? 0 : 90))
                    .accessibilityHidden(true)
                Text(section.title)
                    .font(.caption.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color(palette.heading))
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: OuroSidebarMetrics.rowHeight(.current), alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.ouroPress)
        .ouroKeyStop(.inside, press)
        .accessibilityLabel(Text(section.title))
        .accessibilityValue(Text(isClosed ? "Collapsed" : "Expanded"))
        .accessibilityAddTraits(.isHeader)
    }

    private func row(_ item: OuroConversation<ID>, _ palette: OuroConversationListPalette) -> some View {
        let current = selection == item.id
        let compact = density == .compact
        let corner = theme.radius(.md)
        return Button {
            selection = item.id
        } label: {
            HStack(alignment: typeSize.isAccessibilitySize ? .top : .center, spacing: 12) {
                OuroAvatar(name: item.title, url: item.imageURL, alt: "", size: OuroConversationListMetrics.avatarSize(density), presence: item.presence)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    if typeSize.isAccessibilitySize {
                        Text(item.title)
                            .font(.body.weight(item.unread ? .bold : .medium))
                            .foregroundStyle(Color(palette.title))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        if item.time != nil || item.unread {
                            HStack(spacing: 8) {
                                if let time = item.time {
                                    Text(time)
                                        .font(.caption)
                                        .foregroundStyle(Color(palette.secondary))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                if item.unread {
                                    Circle().fill(Color(palette.dot)).frame(width: OuroConversationListMetrics.dotSide, height: OuroConversationListMetrics.dotSide)
                                }
                            }
                        }
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(item.title)
                                .font(.body.weight(item.unread ? .bold : .medium))
                                .foregroundStyle(Color(palette.title))
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                            if let time = item.time {
                                Text(time)
                                    .font(.caption)
                                    .foregroundStyle(Color(palette.secondary))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if item.unread {
                                Circle().fill(Color(palette.dot)).frame(width: OuroConversationListMetrics.dotSide, height: OuroConversationListMetrics.dotSide)
                            }
                        }
                    }
                    if !compact { previewLine(item, palette) }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: OuroConversationListMetrics.rowHeight(density, input: .current), alignment: .leading)
            .background(current ? Color(palette.currentFill) : Color.clear, in: RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(alignment: .leading) {
                if current {
                    Capsule(style: .continuous).fill(Color(palette.bar)).frame(width: OuroConversationListMetrics.barWidth).padding(.vertical, 10)
                }
            }
            .contentShape(Rectangle()) // not the outline (#606)
        }
        .buttonStyle(.ouroPress)
        .ouroKeyStop(.inside) { selection = item.id }
        .focused($focused, equals: item.id)
        .id(item.id)
        .accessibilityLabel(Text(OuroConversationListMetrics.name(
            title: item.title, unread: item.unread, unreadCount: item.unreadCount, time: item.time,
            preview: compact ? nil : item.preview, draft: compact ? nil : item.draft, draftLabel: draftLabel
        )))
        .accessibilityAddTraits(current ? .isSelected : [])
    }

    @ViewBuilder
    private func previewLine(_ item: OuroConversation<ID>, _ palette: OuroConversationListPalette) -> some View {
        if let draft = item.draft, !draft.isEmpty {
            (Text(draftLabel + " ").foregroundStyle(Color(palette.draft)) + Text(draft).foregroundStyle(Color(palette.secondary)))
                .font(.subheadline)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        } else if let preview = item.preview, !preview.isEmpty {
            Text(preview)
                .font(.subheadline)
                .foregroundStyle(Color(palette.secondary))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
