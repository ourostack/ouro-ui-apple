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
    public var jumpFill: Color.Resolved
    public var jumpLabel: Color.Resolved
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
        jumpFill = userFill
        jumpLabel = userLabel
    }
}

/// Metrics every ``OuroMessage`` and ``OuroMessageList`` share, as data.
public enum OuroMessageMetrics {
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

    /// Whether a list at this scroll position is at its end, so it follows what arrives.
    public static func isAtEnd(offset: CGFloat, container: CGFloat, content: CGFloat) -> Bool {
        offset + container >= content - followSlack
    }

    /// What VoiceOver reads before a message's words: who and when.
    public static func byline(name: String?, time: String?) -> String? {
        let parts = [name, time].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}

private struct OuroMessageRowLayout: Layout {
    var role: OuroMessageRole
    var layoutDirection: LayoutDirection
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
        let x = role != .system && OuroMessageMetrics.sitsAtRight(role, leftToRight: layoutDirection == .leftToRight)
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
/// OuroMessage(role: .assistant, name: "Ouro", streaming: !reply.done) { Text(reply.text) } footer: {
///     OuroReactionBar(reactions: reply.reactions) { toggle($0) }
/// }
/// ```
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
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var scale
    @Environment(\.layoutDirection) private var direction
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
        OuroMessageRowLayout(role: role, layoutDirection: direction, scale: scale) {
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
/// messages and streaming text; once they scroll up, nothing moves their view and a "Jump to latest" button appears.
/// `announcement` is read to VoiceOver once, politely, when it changes to a new message from someone else (set it when
/// a streamed reply finishes, never for history). Under Reduce Motion the jump does not animate.
public struct OuroMessageList<Content: View>: View {
    let label: String
    let announcement: String?
    let jumpLabel: String
    let content: Content
    @State private var atEnd = true
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ label: String, announcement: String? = nil, jumpLabel: String = OuroMessageMetrics.jumpLabel, @ViewBuilder content: () -> Content) {
        OuroAccessibleName.check(label, as: "OuroMessageList's label")
        OuroAccessibleName.check(jumpLabel, as: "OuroMessageList's jumpLabel")
        self.label = label
        self.announcement = announcement
        self.jumpLabel = jumpLabel
        self.content = content()
    }

    public var body: some View {
        let palette = OuroMessagePalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) { content }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                Color.clear.frame(height: 1).id("ouro.message-list.end")
            }
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                OuroMessageMetrics.isAtEnd(offset: geometry.contentOffset.y, container: geometry.containerSize.height, content: geometry.contentSize.height)
            } action: { _, now in
                atEnd = now
            }
            .overlay(alignment: .bottom) {
                if !atEnd {
                    Button {
                        withAnimation(OuroMotion.animation(.layout, reduceMotion: reduceMotion)) { proxy.scrollTo("ouro.message-list.end", anchor: .bottom) }
                    } label: {
                        Label(jumpLabel, systemImage: "arrow.down")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color(palette.jumpLabel))
                            .padding(.horizontal, 14)
                            .frame(minHeight: OuroSidebarMetrics.rowHeight(.current))
                            .background(Color(palette.jumpFill), in: Capsule(style: .continuous))
                    }
                    .buttonStyle(.ouroPress)
                    .padding(.bottom, 12)
                    .transition(OuroMotion.transition(.opacity.combined(with: .move(edge: .bottom)), reduceMotion: reduceMotion))
                }
            }
            .animation(OuroMotion.animation(.base, reduceMotion: reduceMotion), value: atEnd)
        }
        .onChange(of: announcement) { _, text in
            if let text { OuroAnnounce.post(text, priority: .default) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(label))
    }
}
