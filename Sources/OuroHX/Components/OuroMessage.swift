import os
public import SwiftUI

/// Who a message is from, which places and colours it, as web's `Message` `role`.
public enum OuroMessageRole: String, CaseIterable, Sendable {
    /// The person's own message, at the end in the primary colour.
    case user
    /// A reply, at the start, on the page with no box around it.
    case assistant
    /// A note from the app, centred and quiet.
    case system
}

/// The resolved colours of a message as seen. The user's words read at 5:1 on the primary fill (7:1 under increased
/// contrast), core claim `contrast.text`, and everything else at 5:1 on the page; the typing dots and the "Jump to
/// latest" outline are graphics, so each reads at 3:1 (WCAG 1.4.11).
public struct OuroMessagePalette: Sendable {
    public var userFill: Color.Resolved
    public var userLabel: Color.Resolved
    public var body: Color.Resolved
    public var name: Color.Resolved
    public var meta: Color.Resolved
    public var system: Color.Resolved
    public var dots: Color.Resolved
    /// "Not sent" and Delete, and Retry, on the page.
    public var failed: Color.Resolved
    public var retry: Color.Resolved
    public var jumpFill: Color.Resolved
    public var jumpLabel: Color.Resolved
    /// Around the list while the keyboard focus is at its end.
    public var ring: Color.Resolved
    public var surface: Color.Resolved

    public init(style: OuroHXStyle) {
        let c = style.colors
        let page = OuroInk.r(c.background)
        let graphic = style.contrast == .increased ? OuroColor.increasedLineContrast : 3
        surface = page
        let solid = OuroButtonPalette(tone: .primary, variant: .solid, style: style)
        userFill = solid.fill ?? solid.surface
        userLabel = solid.label
        body = OuroInk.readable(OuroInk.r(c.foreground), on: page, style)
        name = body
        meta = OuroInk.readable(OuroInk.r(c.mutedForeground), on: page, style)
        system = meta
        dots = OuroColor.push(OuroInk.r(c.mutedForeground), against: page, to: graphic)
        failed = OuroInk.readable(OuroInk.r(c.destructive), on: page, style)
        retry = OuroInk.readable(OuroInk.r(c.primary), on: page, style)
        jumpFill = userFill
        jumpLabel = userLabel
        ring = OuroColor.push(OuroInk.r(c.ring), against: page, to: graphic)
    }
}

/// The words of a message on its way, for other languages, as web's `pendingLabel` and its neighbours.
public struct OuroMessageLabels: Sendable {
    public var pending: String
    public var sent: String
    public var failed: String
    public var unconfirmed: String
    public var retry: String
    public var edit: String
    public var delete: String

    public init(pending: String = "Sending", sent: String = "Sent", failed: String = "Not sent", unconfirmed: String = "May not have been sent", retry: String = "Retry", edit: String = "Edit", delete: String = "Delete") {
        self.pending = pending
        self.sent = sent
        self.failed = failed
        self.unconfirmed = unconfirmed
        self.retry = retry
        self.edit = edit
        self.delete = delete
    }
}

/// Where a message is on its way. When an app says more than one, the later here is drawn.
enum OuroMessageDelivery: Int, Sendable {
    case none, pending, unconfirmed, failed

    /// What the sender hears when it changes: the outcome, never the message's own words. A send that is on its way
    /// is said by the clock, once it shows.
    func announcement(from old: Self, labels: OuroMessageLabels) -> String? {
        switch (old, self) {
        case (.pending, .none), (.unconfirmed, .none): labels.sent
        case (.failed, .failed), (.unconfirmed, .unconfirmed): nil
        case (_, .failed): labels.failed
        case (_, .unconfirmed): labels.unconfirmed
        default: nil
        }
    }
}

/// Metrics every ``OuroMessage`` and ``OuroMessageList`` share, as data.
public enum OuroMessageMetrics {
    /// Where the keyboard focus goes when "Jump to latest" had it and goes, for UI tests.
    public static let endIdentifier = "ouro.message-list.end"
    /// The widest a bubble or reply grows, as a share of the list's width.
    public static let widthFraction: CGFloat = 0.85
    /// The widest a line of a message grows, in points, so a wide window still reads in a comfortable measure.
    public static let maxWidth: CGFloat = 640
    /// The gap between one message and the next, and (closer) between messages of one run.
    public static let spacing: CGFloat = 16
    public static let continuedSpacing: CGFloat = 4
    /// The avatar beside an assistant's reply.
    public static let avatarSize = OuroAvatarSize.sm
    public static let typingLabel = "Writing"
    public static let jumpLabel = "Jump to latest"
    /// How long a send takes before its clock shows, so a quick one never flashes.
    public static let pendingDelay: Duration = .seconds(1)
    /// What is left of ``pendingDelay`` for a send that started at `since`, drawn before as `before`. One that starts
    /// sending while it is on screen, as on Retry, is a new try, even when the app still says when the first began.
    static func pendingWait(since: Date?, before: OuroMessageDelivery?, now: Date) -> Duration {
        guard let since, before == nil || before == .pending else { return pendingDelay }
        return max(.zero, pendingDelay - .seconds(max(0, now.timeIntervalSince(since))))
    }

    /// The distance from the end within which the list counts as at the end and follows new messages.
    public static let followSlack: CGFloat = 24

    /// `value` on the nearest whole pixel of a screen at `scale`, so text and edges never straddle two.
    public static func snap(_ value: CGFloat, scale: CGFloat) -> CGFloat {
        guard scale > 0 else { return value }
        return (value * scale).rounded() / scale
    }

    /// `value` up to the next whole pixel.
    public static func snapUp(_ value: CGFloat, scale: CGFloat) -> CGFloat {
        guard scale > 0 else { return value }
        return (value * scale).rounded(.up) / scale
    }

    /// The width a message may take in a row of `available` points, on whole pixels.
    public static func limit(available: CGFloat, scale: CGFloat) -> CGFloat {
        snap(min(available * widthFraction, maxWidth), scale: scale)
    }

    /// Whether a message sits against the right edge: the person's own at the end, a reply at the start, so each flips
    /// in a right-to-left language.
    public static func sitsAtRight(_ role: OuroMessageRole, leftToRight: Bool) -> Bool {
        role != .system && (role == .user) == leftToRight
    }

    /// Whether a list at this scroll position is at its end, so it follows what arrives. `container` is what the bars
    /// around it leave free, and the offset counts from under the top one, so give that bar's height as `topInset`.
    public static func isAtEnd(offset: CGFloat, container: CGFloat, content: CGFloat, topInset: CGFloat = 0) -> Bool {
        offset + topInset + container >= content - followSlack
    }

    /// Whether a chat longer than its room has gone past its last message, onto blank space.
    static func isPastEnd(offset: CGFloat, container: CGFloat, content: CGFloat, topInset: CGFloat = 0) -> Bool {
        content > container && offset + topInset + container > content + 1
    }

    /// What VoiceOver reads before a message's words: who and when.
    public static func byline(name: String?, time: String?) -> String? {
        let parts = [name, time].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}

private struct OuroMessageRowLayout: Layout {
    var role: OuroMessageRole
    var scale: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        let available = proposal.width ?? OuroMessageMetrics.maxWidth
        let limit = OuroMessageMetrics.limit(available: available, scale: scale)
        let size = subview.sizeThatFits(ProposedViewSize(width: role == .system ? available : limit, height: nil))
        return CGSize(width: available, height: OuroMessageMetrics.snapUp(size.height, scale: scale))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let subview = subviews.first else { return }
        let limit = OuroMessageMetrics.limit(available: bounds.width, scale: scale)
        let size = subview.sizeThatFits(ProposedViewSize(width: role == .system ? bounds.width : limit, height: nil))
        let width = OuroMessageMetrics.snapUp(role == .system ? bounds.width : min(size.width, limit), scale: scale)
        // SwiftUI mirrors a layout in a right-to-left language by itself, so this places it left to right.
        let x = OuroMessageMetrics.sitsAtRight(role, leftToRight: true)
            ? bounds.maxX - width
            : bounds.minX
        subview.place(
            at: CGPoint(x: OuroMessageMetrics.snap(x, scale: scale), y: OuroMessageMetrics.snap(bounds.minY, scale: scale)),
            proposal: ProposedViewSize(width: width, height: nil)
        )
    }
}

/// Ouro HX's message: one message in a chat, web's `Message`.
///
/// ```swift
/// OuroMessage(role: .user, name: "Ari", time: "9:41 AM") { Text("How long do I rest the dough?") }
/// OuroMessage(role: .assistant, name: "Ouro", streaming: !reply.done) { OuroMarkdown(reply.text) } footer: {
///     OuroReactionBar(reactions: reply.reactions) { toggle($0) }
/// }
/// ```
///
/// A message on its way, one that may or may not have gone, and one that didn't. `pending` and `failed` are web's:
///
/// ```swift
/// OuroMessage(role: .user) { Text(sent.text) }
///     .pending(sent.isSending, since: sent.triedAt)
///     .unconfirmed(sent.lostTheAnswer)
///     .failed(sent.failed, onRetry: { resend(sent) }, onDelete: { drop(sent) })
/// ```
///
/// Give a message its ID before the first try, save it with the words, and send the same ID on every retry. That makes
/// Retry safe only if the service ignores an ID it already has. Say `failed` only when the message can't still arrive:
/// the service refused it, or agreed to refuse it from now on. After anything less certain (a dropped connection, a
/// timeout, a server error, or the app closing while it sent) it is `unconfirmed`, also when the app opens again. A check
/// that finds nothing leaves it unconfirmed, because the message may still be on its way.
///
/// The person's own message sits at the end in a primary bubble, a reply at the start on the page with its avatar
/// and no box around it, and a `system` note is centred. `streaming` shows that the reply is still being written:
/// three dots that pulse, or a still ellipsis under Reduce Motion. Text and edges land on whole pixels. VoiceOver
/// hears one element: who, when, the words, then "Writing" while it streams. Put it in ``OuroMessageList``, which
/// keeps the newest message in view.
public struct OuroMessage<Content: View, Footer: View>: View {
    let role: OuroMessageRole
    let name: String?
    let time: String?
    let imageURL: URL?
    let streaming: Bool
    let continued: Bool
    let content: Content
    let footer: Footer
    private var isPending = false
    private var isUnconfirmed = false
    private var isFailed = false
    private var pendingSince: Date?
    private var onRetry: (() -> Void)?
    private var onEdit: (() -> Void)?
    private var onDelete: (() -> Void)?
    private var unconfirmedAction: (label: String, run: () -> Void)?
    private var labels = OuroMessageLabels()
    var delivery: OuroMessageDelivery { isFailed ? .failed : isUnconfirmed ? .unconfirmed : isPending ? .pending : .none }
    @State private var clockShown = false
    @State private var drawn: OuroMessageDelivery?
    /// Which message this is to the list around it.
    @Namespace private var row
    @AccessibilityFocusState private var focused: Bool
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var scale
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(
        role: OuroMessageRole = .assistant,
        name: String? = nil,
        time: String? = nil,
        imageURL: URL? = nil,
        streaming: Bool = false,
        continued: Bool = false,
        @ViewBuilder content: () -> Content,
        @ViewBuilder footer: () -> Footer
    ) {
        self.role = role
        self.name = name
        self.time = time
        self.imageURL = imageURL
        self.streaming = streaming
        self.continued = continued
        self.content = content()
        self.footer = footer()
    }

    public var body: some View {
        let palette = OuroMessagePalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        OuroMessageRowLayout(role: role, scale: scale) {
            switch role {
            case .system:
                content
                    .font(.footnote)
                    .foregroundStyle(Color(palette.system))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
            case .user:
                column(palette, alignment: .trailing) {
                    content
                        .font(.body)
                        .foregroundStyle(Color(palette.userLabel))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color(palette.userFill), in: RoundedRectangle(cornerRadius: theme.radius(.xl), style: .continuous))
                        .modifier(OuroRetryFocus(focused: $focused, on: onRetry != nil))
                        .overlay(alignment: .leading) {
                            if delivery == .pending, clockShown {
                                clock(palette)
                                    .padding(.trailing, 6)
                                    .fixedSize()
                                    .frame(width: 0, alignment: .trailing) // beside the bubble, before it in reading order
                                    .transition(.opacity)
                            }
                        }
                    if delivery == .failed || delivery == .unconfirmed { outcome(palette).padding(.top, -8) }
                }
            case .assistant:
                HStack(alignment: .top, spacing: 10) {
                    if continued {
                        Color.clear.frame(width: OuroAvatarMetrics.side(OuroMessageMetrics.avatarSize))
                    } else {
                        OuroAvatar(name: name, url: imageURL, alt: "", shape: name == nil ? .agent : .circle, size: OuroMessageMetrics.avatarSize)
                            .accessibilityHidden(true)
                    }
                    column(palette, alignment: .leading) {
                        content
                            .font(.body)
                            .foregroundStyle(Color(palette.body))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(.top, continued ? OuroMessageMetrics.continuedSpacing : OuroMessageMetrics.spacing)
        .anchorPreference(key: OuroRows.self, value: .bounds) { [OuroRow(kind: role == .system ? .other : .message, id: row, bounds: $0)] }
        .task(id: delivery) {
            clockShown = false
            let before = drawn
            drawn = delivery
            guard delivery == .pending else { return }
            let wait = OuroMessageMetrics.pendingWait(since: pendingSince, before: before, now: .now)
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled else { return }
            withAnimation(OuroMotion.animation(.base, reduceMotion: reduceMotion)) { clockShown = true }
            // One drawn again after its wait, as a long list does, was already heard.
            if wait > .zero { OuroAnnounce.post(labels.pending, priority: .default) }
        }
        .onChange(of: delivery) { old, new in
            if let words = new.announcement(from: old, labels: labels) { OuroAnnounce.post(words, priority: .default) }
        }
    }

    /// The person sent it and the app has not heard back yet. A send that takes longer than a second shows a small
    /// clock beside the bubble, which takes no room, and VoiceOver hears "Sending" once. Pass when its latest
    /// try started as `since`, so a list that draws the message again neither waits nor says it again. `failed` takes its place.
    public func pending(_ isPending: Bool, since: Date? = nil, labels: OuroMessageLabels? = nil) -> Self {
        var copy = self
        copy.isPending = isPending
        copy.pendingSince = since
        if let labels { copy.labels = labels }
        return copy
    }

    /// It may or may not have gone. A line under it says so, with no Retry, until the message turns up or the app knows
    /// it can't arrive. Offer the person a way on with `actionLabel` and `action`, such as "Remove from this phone",
    /// which doesn't unsend it: show the message again if it arrives. It takes the place of `pending`, and `failed` takes
    /// its place.
    public func unconfirmed(_ isUnconfirmed: Bool, actionLabel: String? = nil, action: (() -> Void)? = nil, labels: OuroMessageLabels? = nil) -> Self {
        var copy = self
        if let labels { copy.labels = labels }
        copy.isUnconfirmed = isUnconfirmed
        copy.unconfirmedAction = nil
        if let actionLabel, let action {
            OuroAccessibleName.check(actionLabel, as: "OuroMessage's action label")
            copy.unconfirmedAction = (actionLabel, action)
        }
        return copy
    }

    /// It did not send: a line under it says "Not sent" beside Retry, and Edit and Delete when the app offers them, until
    /// the app sends it again or drops it. On Edit, move its words to the composer and drop the message, so they are
    /// never in both places. VoiceOver hears "Not sent" once.
    public func failed(_ isFailed: Bool, onRetry: @escaping () -> Void, onEdit: (() -> Void)? = nil, onDelete: (() -> Void)? = nil, labels: OuroMessageLabels? = nil) -> Self {
        var copy = self
        if let labels { copy.labels = labels }
        if isFailed {
            OuroAccessibleName.check(copy.labels.retry, as: "OuroMessage's retry label")
            if onEdit != nil { OuroAccessibleName.check(copy.labels.edit, as: "OuroMessage's edit label") }
            if onDelete != nil { OuroAccessibleName.check(copy.labels.delete, as: "OuroMessage's delete label") }
        }
        copy.isFailed = isFailed
        copy.onRetry = onRetry
        copy.onEdit = onEdit
        copy.onDelete = onDelete
        return copy
    }

    private func clock(_ palette: OuroMessagePalette) -> some View {
        Image(systemName: "clock")
            .font(.footnote)
            .foregroundStyle(Color(palette.meta))
            .accessibilityLabel(Text(labels.pending))
    }

    /// What became of it and what to do next: on one line, or under each other when the words are too large for it.
    private func outcome(_ palette: OuroMessagePalette) -> some View {
        let stacked = VStack(alignment: .trailing, spacing: 0) { outcomeParts(palette) }
        return Group {
            if typeSize.isAccessibilitySize {
                stacked
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 4) { outcomeParts(palette) }
                    stacked
                }
            }
        }
        .font(.footnote)
        .multilineTextAlignment(.trailing)
    }

    @ViewBuilder private func outcomeParts(_ palette: OuroMessagePalette) -> some View {
        if delivery == .failed {
            Label(labels.failed, systemImage: "exclamationmark.circle")
                .foregroundStyle(Color(palette.failed))
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 44) // as tall as a button, with or without one beside it
            if let onRetry {
                word(labels.retry, palette.retry) {
                    focused = true // the button goes when the app sends again, so VoiceOver stays on the message
                    onRetry()
                }
            }
            if let onEdit { word(labels.edit, palette.retry, action: onEdit) }
            if let onDelete { word(labels.delete, palette.failed, role: .destructive, action: onDelete) }
        } else {
            Label(labels.unconfirmed, systemImage: "questionmark.circle")
                .foregroundStyle(Color(palette.meta))
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 44)
            if let unconfirmedAction { word(unconfirmedAction.label, palette.retry, action: unconfirmedAction.run) }
        }
    }

    private func word(_ text: String, _ color: Color.Resolved, role: ButtonRole? = nil, action: @escaping () -> Void) -> some View {
        Button(role: role, action: action) {
            Text(text)
                .fontWeight(.semibold)
                .foregroundStyle(Color(color))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 6)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func column(_ palette: OuroMessagePalette, alignment: HorizontalAlignment, @ViewBuilder body: () -> some View) -> some View {
        VStack(alignment: alignment, spacing: 4) {
            if !continued, let byline = OuroMessageMetrics.byline(name: name, time: time) {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: alignment, spacing: 2))
                    : AnyLayout(HStackLayout(spacing: 6))
                layout {
                    if let name, !name.isEmpty {
                        Text(name)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color(palette.name))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let time, !time.isEmpty {
                        Text(time)
                            .font(.caption)
                            .foregroundStyle(Color(palette.meta))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(byline))
                .accessibilityAddTraits(.isStaticText)
            }
            body()
            if streaming { typing(palette) }
            footer
        }
    }

    private func typing(_ palette: OuroMessagePalette) -> some View {
        Image(systemName: "ellipsis")
            .font(.body.weight(.bold))
            .foregroundStyle(Color(palette.dots))
            .symbolEffect(.pulse, isActive: !reduceMotion)
            .accessibilityLabel(Text(OuroMessageMetrics.typingLabel))
    }
}

extension OuroMessage where Footer == EmptyView {
    public init(
        role: OuroMessageRole = .assistant,
        name: String? = nil,
        time: String? = nil,
        imageURL: URL? = nil,
        streaming: Bool = false,
        continued: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.init(role: role, name: name, time: time, imageURL: imageURL, streaming: streaming, continued: continued, content: content) { EmptyView() }
    }
}

/// Ouro HX's conversation: ``OuroMessage``s in a scrolling, labelled region that opens at the newest one, web's
/// `MessageList`.
///
/// ```swift
/// OuroMessageList("Conversation with Ouro", announcement: latestReplyText) {
///     ForEach(messages) { OuroMessage(role: $0.role, name: $0.author) { Text($0.text) } }
/// }
/// ```
///
/// A short conversation sits at the bottom, by the composer under it. While the reader is at the bottom it follows new
/// messages and streaming text; once they scroll up, nothing moves their view, and the row at the top of it stays put as older
/// messages load above, in the list itself or in a container such as one for each day. A "Jump to latest" button appears in
/// a row under the messages, never over one. Scrolling puts the keyboard away. Give it the window's whole width: it runs to
/// both sides, under the bar's whole blur, keeps its words out of the safe area, and holds the navigation title in place.
/// It lays out every message it is given, so its end is never a guess: give it the part of a long history worth reading.
/// When "Jump to latest" goes while it has the keyboard focus, the focus moves to the end of the messages, and Tab goes on
/// from there.
/// Give `sent` the ID of the person's latest message, and sending one shows it wherever they were. Make it nil once the
/// message is taken, however late, and a list still at its end stays there; one they have scrolled up stays put.
/// `announcement` is read to VoiceOver once, politely, when it changes to a new message from someone else (set it when
/// a streamed reply finishes, never for history). Under Reduce Motion the jump does not animate.
public struct OuroMessageList<Content: View>: View {
    let label: String
    let announcement: String?
    let jumpLabel: String
    let sent: AnyHashable?
    let content: Content
    @State private var sides = EdgeInsets()
    @State private var atEnd = true
    @State private var still = true
    @State private var arriving = false
    @State private var spot = ScrollPosition(edge: .bottom)
    @State private var past = false
    @State private var short = false
    @State private var top: CGFloat = 0
    @State private var way = OuroWayToEnd()
    @State private var before: CGFloat?
    @State private var place = OuroReadersPlace()
    private enum Stop { case jump, end }
    @FocusState private var focus: Stop?
    /// The end of the messages can take the keyboard focus. Only once "Jump to latest" had it and goes, so it's no Tab stop.
    @State private var catches = false
    /// "Jump to latest" stays until the focus has moved on from it.
    @State private var handing = false
    private struct Place: Equatable { var atEnd: Bool, past: Bool, room: CGFloat, top: CGFloat, inset: CGFloat }
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.displayScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ label: String, announcement: String? = nil, sent: AnyHashable? = nil, jumpLabel: String = OuroMessageMetrics.jumpLabel, @ViewBuilder content: () -> Content) {
        OuroAccessibleName.check(label, as: "OuroMessageList's label")
        OuroAccessibleName.check(jumpLabel, as: "OuroMessageList's jumpLabel")
        self.label = label
        self.announcement = announcement
        self.jumpLabel = jumpLabel
        self.sent = sent
        self.content = content()
    }

    public var body: some View {
        let palette = OuroMessagePalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        VStack(spacing: 0) {
            ScrollView {
                // Not lazy: a lazy stack guesses the height of rows it hasn't drawn, and the end of a guess is blank.
                VStack(spacing: 0) {
                    Group(subviews: content) { rows in
                        ForEach(rows) { row in
                            row.transformAnchorPreference(key: OuroRows.self, value: .bounds) { rows, bounds in
                                rows.insert(OuroRow(kind: rows.isEmpty ? .other : .group, id: row.id, bounds: bounds), at: 0)
                            }
                        }
                    }
                }
                    .backgroundPreferenceValue(OuroRows.self) { rows in
                        Color.clear.accessibilityHidden(true)
                            .onGeometryChange(for: Int.self) { [place, scale] geometry in
                                place.laid(rows.map { row in
                                    let frame = geometry[row.bounds]
                                    return .init(kind: row.kind, id: row.id, top: frame.minY, bottom: frame.maxY)
                                }, width: geometry.size.width, pixel: 1 / scale)
                            } action: { _ in
                                if let to = place.follow() { spot.scrollTo(y: to) }
                            }
                    }
                    .padding(.leading, 16 + sides.leading)
                    .padding(.trailing, 16 + sides.trailing)
                    .padding(.bottom, 16)
                    .overlay(alignment: .bottom) {
                        if catches {
                            Color.clear.frame(height: 16)
                                .contentShape(Rectangle())
                                .focusable()
                                .focusEffectDisabled()
                                .focused($focus, equals: .end)
                                // No accessibilityElement() here: it makes an element that never says it has the focus.
                                .accessibilityLabel(Text(label))
                                .accessibilityIdentifier(OuroMessageMetrics.endIdentifier)
                        }
                    }
            }
            .ignoresSafeArea(.container, edges: .horizontal)
            .defaultScrollAnchor(.bottom)
            .scrollPosition($spot)
            .scrollDismissesKeyboard(.immediately)
            .onChange(of: atEnd || arriving, initial: true) { _, following in place.hold(!following) }
            .onScrollPhaseChange { _, now in
                still = now == .idle
                if arriving, now == .tracking || now == .interacting { arriving = false; reachEnd(!short) }
            }
            .onScrollGeometryChange(for: Place.self) { geometry in
                Place(atEnd: OuroMessageMetrics.isAtEnd(offset: geometry.contentOffset.y, container: geometry.containerSize.height, content: geometry.contentSize.height, topInset: geometry.contentInsets.top),
                      past: OuroMessageMetrics.isPastEnd(offset: geometry.contentOffset.y, container: geometry.containerSize.height, content: geometry.contentSize.height, topInset: geometry.contentInsets.top), room: geometry.containerSize.height, top: geometry.contentOffset.y, inset: geometry.contentInsets.top)
            } action: { was, now in
                past = now.past
                short = !now.atEnd
                top = now.top
                place.saw(top: now.top, inset: now.inset, room: now.room)
                if atEnd, still, now.room < was.room { roomShrank(from: was.top) }
                // The keyboard took the room or a message grew, not a finger or a jump, which move it: stay at the end.
                if atEnd, !now.atEnd, arriving || still && (now.room != was.room || now.top == was.top || now.top == before) {
                    if still { spot.scrollTo(edge: .bottom) }
                } else {
                    reachEnd(now.atEnd)
                }
            }
            // The end moves while a scroll is on its way there: the message box grows as it sends, and the answer comes.
            // SwiftUI then stops at the old end, or puts back the place the list had before the send, sometimes with no scroll
            // phase to say so (iOS 27.3). So go again until it has rested at its end for a second, or a finger takes it.
            .task(id: arriving) {
                while arriving, (try? await Task.sleep(for: .seconds(0.1))) != nil {
                    switch way.look(short: short, top: top, at: .now) {
                    case .wait: break
                    case .again: scrollToEnd()
                    case .there: arriving = false
                    case .givenUp: arriving = false; atEnd = false
                    }
                }
            }
            // A scroll that set out before the row below folded away lands past the end, on blank space, and stays there.
            // One reading as messages arrive says so too, and SwiftUI is still on its way to the end: moving the list then
            // left it a screen short on macOS 26. So wait.
            .task(id: past && still) {
                guard past, still, (try? await Task.sleep(for: .seconds(0.2))) != nil else { return }
                spot.scrollTo(edge: .bottom)
            }
            .overlay {
                if focus == .end {
                    Rectangle().strokeBorder(Color(palette.ring), lineWidth: OuroChoiceMetrics.focusRingWidth).allowsHitTesting(false)
                }
            }
            // A row of its own: floating, it covered the message being read.
            if !atEnd || handing {
                Button { toEnd() } label: {
                    Label(jumpLabel, systemImage: "arrow.down")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color(palette.jumpLabel))
                        .padding(.horizontal, 14)
                        .frame(minHeight: OuroSidebarMetrics.rowHeight(.current))
                        .background(Color(palette.jumpFill), in: Capsule(style: .continuous))
                }
                .buttonStyle(.ouroPress)
                .focused($focus, equals: .jump)
                .padding(.vertical, 4)
                .transition(.opacity)
            }
        }
        .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { sides = $0 }
        .modifier(OuroTitleStays())
        .animation(OuroMotion.animation(.base, reduceMotion: reduceMotion), value: !atEnd || handing)
        .task(id: handing) {
            // An app that moves the focus as it sends a message goes first: its move takes a moment to show here.
            guard handing, (try? await Task.sleep(for: .seconds(0.03))) != nil, focus == .jump else { return }
            focus = .end
            // If the focus never moves, let the button go all the same.
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            handing = false
            if focus != .end { catches = false }
        }
        .onChange(of: focus) { _, now in
            if now != .jump { handing = false }
            if now == nil { catches = false }
        }
        .onChange(of: sent) { _, now in
            if now != nil { toEnd() } else if atEnd, arriving || still { watchTheEnd() }
        }
        .onChange(of: announcement) { _, text in
            if let text { OuroAnnounce.post(text, priority: .default) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(label))
    }

    /// In a card of set height, SwiftUI keeps the end in view as the keyboard takes the room, then puts back the place the
    /// list had before (iOS 27.1, an open iPhone Duo). On the Mac it can stop short and still say it is at the end. So know
    /// that place when it comes back, and go to the end once more, unless a finger or a jump has moved the list since.
    private func roomShrank(from top: CGFloat) {
        guard before == nil else { return }
        before = top
        Task {
            try? await Task.sleep(for: .seconds(0.05))
            if atEnd, still { spot.scrollTo(edge: .bottom) }
            try? await Task.sleep(for: .seconds(0.45))
            before = nil
        }
    }

    /// "Jump to latest" goes at the end. If it has the keyboard focus, hand that to the end of the messages first.
    private func reachEnd(_ reached: Bool) {
        if reached, !atEnd, focus == .jump { catches = true; handing = true }
        atEnd = reached
    }

    private func toEnd() {
        watchTheEnd()
        reachEnd(true)
        scrollToEnd()
    }

    private func watchTheEnd() {
        arriving = true
        way = OuroWayToEnd()
    }

    private func scrollToEnd() {
        withAnimation(OuroMotion.animation(.layout, reduceMotion: reduceMotion)) { spot.scrollTo(edge: .bottom) }
    }
}

/// Where someone reading further up is in an ``OuroMessageList``. SwiftUI keeps the scroll's distance from the top, so older
/// messages that load above would push theirs down by their whole height. The list goes with what is at the top of the view,
/// and leaves what changes under it alone. ``move(from:to:line:room:pixel:)`` says what that is.
///
/// SwiftUI can measure off the main thread, so everything here is behind a lock.
final class OuroReadersPlace: Sendable {
    enum Kind {
        case message
        /// Not something anyone said: a system note, or a card, a heading or a "Load earlier" button directly in the list.
        case other
        /// Directly in the list with messages in it. What else is in it, the list can't see.
        case group
    }
    struct Row {
        var kind = Kind.message
        let id: AnyHashable
        var top: CGFloat
        var bottom: CGFloat
    }
    private struct State {
        /// Off while the list follows its end.
        var held = false
        var top: CGFloat = 0
        var inset: CGFloat = 0
        var room: CGFloat = 0
        var width: CGFloat = 0
        var rows: [Row] = []
        /// How far the reader's row has moved since the list last followed it.
        var owed: CGFloat = 0
        var turns = 0
    }
    private let state = OSAllocatedUnfairLock(uncheckedState: State())

    func hold(_ held: Bool) { state.withLockUnchecked { $0.held = held } }

    func saw(top: CGFloat, inset: CGFloat, room: CGFloat) { state.withLockUnchecked { ($0.top, $0.inset, $0.room) = (top, inset, room) } }

    /// The rows as they are now laid out. Returns how many times the list has had to follow the reader's row.
    func laid(_ rows: [Row], width: CGFloat, pixel: CGFloat) -> Int {
        state.withLockUnchecked { state in
            // A new width lays every message out again, and SwiftUI keeps the place through that itself.
            if state.held, state.width == width {
                let moved = Self.move(from: state.rows, to: rows, line: state.top + state.inset + state.owed, room: state.room, pixel: pixel)
                // Less is a rounding error, which a scroll makes over and over.
                if abs(moved) > 0.01 { state.owed += moved; state.turns += 1 }
            }
            (state.rows, state.width) = (rows, width)
            return state.turns
        }
    }

    /// Where the list has to scroll to, if it has to.
    func follow() -> CGFloat? {
        state.withLockUnchecked { state in
            defer { state.owed = 0 }
            guard state.held, state.owed != 0 else { return nil }
            state.top += state.owed
            return state.top
        }
    }

    /// How far to scroll so that what someone reads stays where it is, with `line` the top of the view and `room` its height.
    ///
    /// - What is at the top of the view stays: the first row that shows a pixel, or what the app put in a container above it,
    ///   which the list knows only as the gap after a message.
    /// - Older messages load under whatever comes before the first message, such as a heading or a "Load earlier" button. When
    ///   they do, what is under them stays instead.
    /// - When what is at the top goes, the next row in view stays. With none in view, the reader stays as far into whatever is
    ///   there instead, or what came after it comes to the top.
    static func move(from old: [Row], to new: [Row], line: CGFloat, room: CGFloat, pixel: CGFloat) -> CGFloat {
        let was = old.filter { $0.kind != .group }, now = new.filter { $0.kind != .group }
        guard let start = old.map(\.top).min(), let end = old.map(\.bottom).max(), let head = new.map(\.top).min(), let foot = new.map(\.bottom).max() else { return 0 }
        // A row's place is a sum of heights, so two that are the same can differ by a hair.
        let hair = pixel * 0.99, line = max(line, start), edge = line + room
        let known = Set(was.map(\.id))
        let next = Dictionary(new.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func moved(_ row: Row) -> CGFloat { (next[row.id]?.top ?? row.top) - row.top }
        /// Never past either end of what is left.
        func within(_ move: CGFloat) -> CGFloat { max(min(move, foot - edge), head - line) }

        let first = was.firstIndex { $0.bottom - line > hair } ?? was.count
        let opening = was.firstIndex { $0.kind == .message } ?? was.count
        let read = first < was.count && was[first].top - line <= hair ? was[first] : nil
        let after = was[first...].filter { next[$0.id] != nil }
        let seen = after.first { $0.top < edge - hair }
        /// The last thing in view that new rows came in over, down to the first message.
        func under(_ place: CGFloat) -> CGFloat? {
            // With no message yet, the first one to come isn't an older one.
            guard first <= opening, opening < was.count else { return nil }
            var place = place, found: CGFloat?
            for row in old where row.id != read?.id && row.top - line > -hair && row.top < edge - hair {
                guard let there = next[row.id]?.top else { continue }
                if now.contains(where: { !known.contains($0.id) && $0.top > place - hair && $0.top < there - hair }) { found = moved(row) }
                if row.kind == .message { break }
                place = max(place, there)
            }
            return found
        }

        if let read, let stays = next[read.id] {
            return first < opening ? under(stays.top) ?? moved(read) : moved(read)
        }

        // What is being read went, or the list can't see it. The last thing over it that is still there says where it was.
        let kept = was[..<first].lastIndex { next[$0.id] != nil }
        var over = (was: start, now: head)
        if let kept, let there = next[was[kept].id] { over = (was[kept].bottom, there.bottom) }
        if let group = old.last(where: { $0.kind == .group && $0.top - line <= hair && $0.bottom - line > hair && next[$0.id] != nil }),
           let there = next[group.id], group.top >= over.was { over = (group.top, there.top) }
        // Where the rows that went from there on began, and where that is now.
        let went = was[(kept.map { $0 + 1 } ?? 0)...].prefix { next[$0.id] == nil }.filter { $0.top > over.was - hair }
        let begin = went.first.map { min($0.top, read?.top ?? $0.top) } ?? over.was
        let top = over.now + begin - over.was
        if read == nil || first < opening, let moved = under(over.now) { return moved }

        let below = after.first
        let last = below.flatMap { next[$0.id]?.top } ?? foot
        let came = now.filter { !known.contains($0.id) && $0.top > over.now - hair && $0.top < last - hair }
        /// As far into what is there now as they were, or its end when it is too short for that.
        func into(_ height: CGFloat, _ bottom: CGFloat) -> CGFloat {
            let stays = over.now - over.was
            return bottom - top > height - 1 ? stays : min(stays, max(top, bottom - room) - line)
        }

        guard read != nil else {
            // It is still there if the app has room for it after a row.
            let from = first > 0 ? max(was[first - 1].bottom, over.was) : over.was
            for (start, end) in zip([top] + came.map(\.bottom), came.map(\.top) + [last]) where end - start - (line - from) > hair { return start - from }
            if let seen { return moved(seen) }
            return came.isEmpty ? within(last - line) : into((below?.top ?? end) - over.was, last)
        }
        if let seen { return moved(seen) }
        // What else the app has after what went.
        let gone = went.last?.bottom ?? line, rest = (below?.top ?? end) - gone
        if !came.isEmpty || last - top - rest > hair { return into(gone - begin, last - rest) }
        // Nothing took its place. What the app has after it stays if it was in view, and comes to the top if not.
        return within(gone < edge - hair ? top - gone : top - line)
    }
}

/// A row of an ``OuroMessageList``: a message, however deep the app puts it, or anything else directly in the list.
private struct OuroRow: @unchecked Sendable {
    let kind: OuroReadersPlace.Kind, id: AnyHashable, bounds: Anchor<CGRect>
}

private struct OuroRows: PreferenceKey {
    static var defaultValue: [OuroRow] { [] }
    static func reduce(value: inout [OuroRow], nextValue: () -> [OuroRow]) { value += nextValue() }
}

/// A list on its way to its end, looked at every tenth of a second: it is there once it has rested for ten looks. It rests when
/// it is where it was at the last look, since SwiftUI doesn't always say that a scroll stopped. After three seconds away from its
/// end, moving or not, it gives up, and "Jump to latest" comes back.
struct OuroWayToEnd {
    enum Step { case wait, again, there, givenUp }
    var away = ContinuousClock.now
    var rested = 0
    var last: CGFloat?

    mutating func look(short: Bool, top: CGFloat, at now: ContinuousClock.Instant) -> Step {
        let still = top == last
        last = top
        rested = short || !still ? 0 : rested + 1
        guard short else {
            away = now
            return rested < 10 ? .wait : .there
        }
        return now - away >= .seconds(3) ? .givenUp : still ? .again : .wait
    }
}

/// iOS 27 hides the title on a small screen as a list scrolls. A chat scrolls itself at each message, so its title came
/// and went (Housesitter, 2026-12-24).
private struct OuroTitleStays: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS) && canImport(SwiftUICore, _version: 8.0.85)
        if #available(iOS 27, *) { content.toolbarMinimizationBehavior(.never, for: .navigationBar) } else { content }
        #else
        content
        #endif
    }
}

/// Keeps VoiceOver on a message whose Retry button goes when it is pressed. Only a message that can be retried has it:
/// `ImageRenderer` draws nothing inside a view with `accessibilityFocused`.
private struct OuroRetryFocus: ViewModifier {
    let focused: AccessibilityFocusState<Bool>.Binding
    let on: Bool

    func body(content: Content) -> some View {
        if on { content.accessibilityFocused(focused) } else { content }
    }
}
