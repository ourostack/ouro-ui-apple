public import SwiftUI

/// A row's frame, as on web: `plain` has none, for rows in an ``OuroItemGroup``; `outline` is a bordered box for a row
/// on its own.
public enum OuroItemVariant: String, CaseIterable, Sendable { case plain, outline }

/// A row's height, as on web: `md` has 12 points above and below its words, `sm` 8, for dense lists.
public enum OuroItemSize: String, CaseIterable, Sendable { case md, sm }

/// The size of a row's leading media, as on web: `icon` is a 40-point tile with a symbol in it, `sm` a 40-point
/// picture, `md` 64 and `lg` 112.
public enum OuroItemMediaSize: String, CaseIterable, Sendable { case icon, sm, md, lg }

/// A group's frame, as on web: `divided` draws a line between rows, `outline` frames them in a bordered box, and
/// `plain` has neither.
public enum OuroItemGroupVariant: String, CaseIterable, Sendable { case divided, outline, plain }

/// The resolved colours of a row as seen: its title and description read at 5:1 on the page (7:1 under increased
/// contrast), and so does an icon tile's symbol on its tile; core claim `contrast.text`.
public struct OuroItemPalette: Sendable {
    public var title: Color.Resolved
    public var description: Color.Resolved
    /// The `icon` media tile and the symbol on it.
    public var iconFill: Color.Resolved
    public var icon: Color.Resolved
    /// The edge of an `outline` row or group, and the line between a group's rows: 3:1 under increased contrast.
    public var line: Color.Resolved
    /// What the words sit on: the page.
    public var surface: Color.Resolved
    /// A pressable row's fill under a pointer, core's `hover` token (`accent`), and held down, a step nearer the words.
    public var hoverFill: Color.Resolved
    public var pressedFill: Color.Resolved
    /// The words on each fill, as readable there as on the page.
    public var hoverTitle: Color.Resolved
    public var hoverDescription: Color.Resolved
    public var pressedTitle: Color.Resolved
    public var pressedDescription: Color.Resolved

    public init(style: OuroHXStyle) { self.init(style: style, fill: nil) }

    /// A row's colours on a `fill` of the app's own, such as `#4eac63`, which is the same in light and dark: its words are
    /// black or white, whichever core's `fillColors` says reads better, and its icon tile swaps the two. A `fill` that isn't
    /// `#` and six hex digits is left out.
    public init(style: OuroHXStyle, fill: String?) {
        if let fill = fill.flatMap({ OuroFillColors($0, moreContrast: style.contrast == .increased) }) {
            self = Self(pair: fill.pair(on: style.theme))
            hoverFill = OuroInk.r(OuroFillColors.color(fill.hover))
            pressedFill = OuroInk.r(OuroFillColors.color(fill.pressed))
            return
        }
        if let pair = style.onFill {
            self = Self(pair: pair)
            return
        }
        let c = style.colors
        let page = OuroInk.r(c.background)
        surface = page
        title = OuroInk.readable(OuroInk.r(c.foreground), on: page, style)
        description = OuroInk.readable(OuroInk.r(c.mutedForeground), on: page, style)
        let tile = OuroInk.r(c.muted)
        iconFill = tile
        icon = OuroInk.readable(OuroInk.r(c.mutedForeground), on: tile, style)
        line = OuroColor.push(OuroInk.r(c.border), against: page, to: style.contrast == .increased ? OuroColor.increasedLineContrast : 1)
        hoverFill = OuroInk.r(c.accent)
        pressedFill = OuroColor.mix(hoverFill, OuroInk.r(c.foreground), OuroItemMetrics.pressedStep)
        hoverTitle = OuroInk.readable(OuroInk.r(c.foreground), on: hoverFill, style)
        hoverDescription = OuroInk.readable(OuroInk.r(c.mutedForeground), on: hoverFill, style)
        pressedTitle = OuroInk.readable(OuroInk.r(c.foreground), on: pressedFill, style)
        pressedDescription = OuroInk.readable(OuroInk.r(c.mutedForeground), on: pressedFill, style)
    }
}

extension OuroItemPalette {
    /// A row in two colours, the same in every state.
    fileprivate init(pair: OuroOnFill) {
        (surface, hoverFill, pressedFill) = (pair.surface, pair.surface, pair.surface)
        (title, hoverTitle, pressedTitle) = (pair.words, pair.words, pair.words)
        (description, hoverDescription, pressedDescription) = (pair.words, pair.words, pair.words)
        (iconFill, icon, line) = (pair.words, pair.surface, pair.words)
    }
}

/// Metrics every ``OuroItem`` and ``OuroItemGroup`` share, as data.
public enum OuroItemMetrics {
    public static let defaultVariant = OuroItemVariant.plain
    public static let defaultSize = OuroItemSize.md
    public static let defaultMediaSize = OuroItemMediaSize.sm
    public static let defaultGroupVariant = OuroItemGroupVariant.divided

    /// What VoiceOver adds to a row of an `ordered` group, as web's `<ol>` gives its position: "2 of 5".
    public static func position(_ index: Int, of count: Int) -> String { "\(index + 1) of \(count)" }
    /// No line limit on the title or the description at any size (core claim `text.reflows`).
    public static let titleLineLimit: Int? = nil
    public static let descriptionLineLimit: Int? = nil
    /// A row someone presses is at least 44 points tall, web's `pointer-coarse:min-h-11` (core claim `target.size`).
    public static let pressableMinimumHeight: CGFloat = 44
    /// Web's `rounded-xl` for an `outline` row or group.
    public static let radius = OuroRadius.xl
    /// Web's `px-4` inside an `outline` row or group.
    public static let outlineInset: CGFloat = 16
    /// The room at each side of a plain row someone can press, web's `px-3`: its words stay clear of the edge of its fill.
    public static let pressableInset: CGFloat = 12
    /// The room at each side of a row with a `fill` of the app's own, `plain` or `outline`: core's `fillInset`.
    public static let fillInset: CGFloat = 16
    /// How far a held row's fill goes from the hover fill toward the words' colour: core's "a step stronger", the step
    /// Ouro HX for Windows takes.
    public static let pressedStep = 0.08
    /// Web's `rounded-ouro-lg` for a plain pressable row's fill; an `outline` row's fills its box.
    public static func fillRadius(_ variant: OuroItemVariant) -> OuroRadius { variant == .outline ? radius : .lg }
    /// The room at each side of a row's content.
    public static func horizontalInset(_ variant: OuroItemVariant, pressable: Bool) -> CGFloat {
        variant == .outline ? outlineInset : pressable ? pressableInset : 0
    }

    /// Web's `gap-x-4` between the media, the words and the actions.
    public static let spacing: CGFloat = 16

    /// Between what is stacked in a row: its words, its content and actions under them.
    static let stackSpacing: CGFloat = 8
    /// How much lower than the top of the words a 40-point icon or picture starts, web's `mt-[3px]`: level with a title and
    /// one line under it.
    static func mediaDrop(_ size: OuroItemMediaSize) -> CGFloat { size == .icon || size == .sm ? 3 : 0 }

    /// Web's `py-3` and `py-2`.
    public static func verticalPadding(_ size: OuroItemSize) -> CGFloat { size == .md ? 12 : 8 }

    /// Web's `size-10`, `size-16` and `size-28`.
    public static func mediaSide(_ size: OuroItemMediaSize) -> CGFloat {
        switch size {
        case .icon, .sm: 40
        case .md: 64
        case .lg: 112
        }
    }

    /// Web's `rounded-lg` for an icon tile and the larger pictures, `rounded-md` for a small one.
    public static func mediaRadius(_ size: OuroItemMediaSize) -> OuroRadius { size == .sm ? .md : .lg }

    /// Whether the actions go under the words rather than after them: at the accessibility sizes, as web's
    /// `stackBelow`, so the title has the width and wraps less.
    public static func stacksActions(at size: DynamicTypeSize) -> Bool { size.isAccessibilitySize }
    /// The narrowest the words get beside the actions, about eight characters of body text. Narrower, the actions go
    /// under the words, so a long control never squeezes the title into a word a line.
    public static let minimumWordsWidth: CGFloat = 88

    /// Whether the media goes above the words: a picture does at the accessibility sizes, as web's `mediaAbove`; an
    /// icon tile stays beside them.
    public static func liftsMedia(_ media: OuroItemMediaSize, at size: DynamicTypeSize) -> Bool {
        media != .icon && size.isAccessibilitySize
    }
}

/// Ouro HX's row: a title, a description, leading media, trailing actions and content under the words, web's `Item`. Put
/// rows in an ``OuroItemGroup``, which makes them a list.
///
/// ```swift
/// OuroItemGroup("Recipes") {
///     OuroItem("Braised short ribs", description: "3 hours, serves six", systemImage: "flame") {
///         OuroBadge("New", tone: .primary, variant: .soft)
///     }
///     OuroItem("Lemon orzo", description: "25 minutes") { open(orzo) }
///     OuroItem("Lentil soup", description: "30 minutes", systemImage: "leaf") {
///         OuroBadge("Vegan")
///     } actions: {
///         OuroButton("Cook", size: .sm) { cook(soup) }
///     }
/// }
/// ```
///
/// A row with an `onPress` closure is one button for VoiceOver, named by its title with its description as its value, and at
/// least 44 points tall; controls in its content and its actions stay their own, and it reads the row, then its content, then
/// its actions. The media is decorative when it is an icon.
/// A tap on the media presses the row too, and so does one in the content or the actions on an ``OuroBadge``, or on an
/// ``OuroCard`` or a row that has no press of its own. So a pressable row's media can't hold a control. That holds for one
/// inside a control of yours too, such as a `Button` or a `NavigationLink` with a badge or a card as its label, which then gets
/// no taps: use an ``OuroButton`` at size `.sm` there, or give the card an `onPress`. Give
/// other words or pictures in the content or the actions `.allowsHitTesting(false)`, or they keep the tap from the row.
/// It fills under a pointer and, a step stronger, while it is held down, and its content starts 12 points in, so the
/// words stay clear of the fill's edge.
///
/// `fill` draws the row in a colour of the app's own, the same in light and dark:
///
/// ```swift
/// OuroItem("Maya", description: "Today · 3 wipes", fill: "#4eac63", onPress: { open(maya) }) {
///     OuroAvatar("Maya")
/// } actions: {
///     OuroButton("Like", systemImage: "heart", size: .sm) { like(maya) }
/// }
/// ```
///
/// The row's words are then black or white, whichever reads better on it, and every badge, button, card and symbol in the row
/// uses only those two colours, whatever its tone. Pictures and emoji keep their own. What opens over the page from the row, such
/// as an `.ouroSheet`, has the theme's colours. With Increase Contrast on, the colour can be a shade darker or lighter, so the
/// words still read. Your own views in the row get the two colours in `ouroTheme`, `ouroColors`, the tint and the foreground style.
/// A filled `plain` row reaches both sides of where it is, with square corners and its content 16 points in, and an `outline` one
/// fills its box and has no border.
public struct OuroItem<Media: View, Actions: View>: View {
    let title: String
    let description: String?
    let fill: String?
    let variant: OuroItemVariant
    let size: OuroItemSize
    let mediaSize: OuroItemMediaSize
    let onPress: (() -> Void)?
    let hasMedia: Bool
    let hasActions: Bool
    let media: Media
    let content: AnyView?
    let actions: Actions
    let host: OuroItemHost?
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.ouroOnFill) private var onFill
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.ouroItemHeldState) private var heldState
    @Environment(\.ouroIsOnEdgePage) private var isOnEdgePage
    @Environment(\.ouroLetsTapsThrough) private var isInPressableRow
    @Environment(\.ouroRowFill) private var fillAround
    @State private var hovering = false
    /// The words' button, and the press area behind the rest of the row, each say when they are held.
    @State private var wordsHeld = false
    @State private var areaHeld = false
    /// Whether the keyboard's focus is on the words' button, for the ring a row on a fill draws itself.
    @State private var wordsFocused = false

    public init(
        _ title: String,
        description: String? = nil,
        variant: OuroItemVariant = OuroItemMetrics.defaultVariant,
        size: OuroItemSize = OuroItemMetrics.defaultSize,
        mediaSize: OuroItemMediaSize = OuroItemMetrics.defaultMediaSize,
        onPress: (() -> Void)? = nil,
        @ViewBuilder media: () -> Media,
        @ViewBuilder actions: () -> Actions
    ) {
        self.init(title, description: description, variant: variant, size: size, mediaSize: mediaSize, onPress: onPress,
                  hasMedia: Media.self != EmptyView.self, hasActions: Actions.self != EmptyView.self, media: media(), content: nil, actions: actions())
    }

    /// A row with content under its words, such as badges, a quote or reactions. It lines up with the words, and gets the
    /// whole row at the accessibility sizes. Give `EmptyView()` for media or actions the row doesn't have.
    public init<Content: View>(
        _ title: String,
        description: String? = nil,
        variant: OuroItemVariant = OuroItemMetrics.defaultVariant,
        size: OuroItemSize = OuroItemMetrics.defaultSize,
        mediaSize: OuroItemMediaSize = OuroItemMetrics.defaultMediaSize,
        onPress: (() -> Void)? = nil,
        @ViewBuilder media: () -> Media,
        @ViewBuilder content: () -> Content,
        @ViewBuilder actions: () -> Actions
    ) {
        self.init(title, description: description, variant: variant, size: size, mediaSize: mediaSize, onPress: onPress,
                  hasMedia: Media.self != EmptyView.self, hasActions: Actions.self != EmptyView.self, media: media(),
                  content: Content.self == EmptyView.self ? nil : AnyView(content()), actions: actions())
    }

    /// A row in a colour of the app's own, `fill`, as `#rrggbb`, the same in light and dark; nil draws the theme's row.
    public init(
        _ title: String,
        description: String? = nil,
        fill: String?,
        variant: OuroItemVariant = OuroItemMetrics.defaultVariant,
        size: OuroItemSize = OuroItemMetrics.defaultSize,
        mediaSize: OuroItemMediaSize = OuroItemMetrics.defaultMediaSize,
        onPress: (() -> Void)? = nil,
        @ViewBuilder media: () -> Media,
        @ViewBuilder actions: () -> Actions
    ) {
        self.init(title, description: description, fill: fill, variant: variant, size: size, mediaSize: mediaSize, onPress: onPress,
                  hasMedia: Media.self != EmptyView.self, hasActions: Actions.self != EmptyView.self, media: media(), content: nil, actions: actions())
    }

    /// A row in a colour of the app's own, with content under its words, `fill`, as `#rrggbb`, the same in light and dark; nil draws the theme's row.
    public init<Content: View>(
        _ title: String,
        description: String? = nil,
        fill: String?,
        variant: OuroItemVariant = OuroItemMetrics.defaultVariant,
        size: OuroItemSize = OuroItemMetrics.defaultSize,
        mediaSize: OuroItemMediaSize = OuroItemMetrics.defaultMediaSize,
        onPress: (() -> Void)? = nil,
        @ViewBuilder media: () -> Media,
        @ViewBuilder content: () -> Content,
        @ViewBuilder actions: () -> Actions
    ) {
        self.init(title, description: description, fill: fill, variant: variant, size: size, mediaSize: mediaSize, onPress: onPress,
                  hasMedia: Media.self != EmptyView.self, hasActions: Actions.self != EmptyView.self, media: media(),
                  content: Content.self == EmptyView.self ? nil : AnyView(content()), actions: actions())
    }

    /// For a row whose parts are known only when it is drawn, as an app's own screen's are.
    package init(
        _ title: String,
        description: String?,
        fill: String? = nil,
        variant: OuroItemVariant,
        size: OuroItemSize,
        mediaSize: OuroItemMediaSize,
        onPress: (() -> Void)?,
        hasMedia: Bool,
        hasActions: Bool,
        media: Media,
        content: AnyView?,
        actions: Actions,
        host: OuroItemHost? = nil
    ) {
        if onPress != nil { OuroAccessibleName.check(host?.spokenTitle ?? title, as: "OuroItem's title") }
        self.title = title
        self.description = description
        assert(fill.map(OuroFillColors.isColor) ?? true, "OuroItem's fill is # and six hex digits, such as #4eac63.")
        self.fill = fill.flatMap { OuroFillColors.isColor($0) ? $0 : nil }
        self.variant = variant
        self.size = size
        self.mediaSize = mediaSize
        self.onPress = onPress
        self.hasMedia = hasMedia
        self.hasActions = hasActions
        self.media = media
        self.content = content
        self.actions = actions
        self.host = host
    }

    private var inset: CGFloat { fill != nil ? OuroItemMetrics.fillInset : OuroItemMetrics.horizontalInset(variant, pressable: onPress != nil) }

    /// What only shows something in this row gives its tap to this row, or to the pressable row this one is in.
    private var letsTapsThrough: Bool { onPress != nil || isInPressableRow }

    /// Only the row's own fill and words fade: a caller's media and actions keep their own motion.
    private var fade: Animation? { OuroMotion.pressShadeStep(reduceMotion: reduceMotion).animation }

    /// What the row's content and actions are drawn on, when that is a fill.
    private var filled: OuroOnFill? {
        fill.flatMap { OuroFillColors($0, moreContrast: contrast == .increased) }?.pair(on: onFill?.page ?? theme) ?? onFill
    }

    private var state: OuroItemState {
        guard onPress != nil, isEnabled else { return .rest }
        return heldState ?? (wordsHeld || areaHeld ? .pressed : hovering ? .hover : .rest)
    }

    public var body: some View {
        let style = OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast, onFill: onFill)
        let palette = OuroItemPalette(style: style, fill: fill)
        let filled = self.filled
        let isFilled = fill != nil
        let shape = RoundedRectangle(cornerRadius: theme.radius(OuroItemMetrics.radius), style: .continuous)
        let lifted = hasMedia && OuroItemMetrics.liftsMedia(mediaSize, at: typeSize)
        let stacked = OuroItemMetrics.stacksActions(at: typeSize)
        // The media starts with the words when they are more than a title.
        let top = description != nil || content != nil
        let state = self.state
        // The words' button reaches the row's edges where nothing else is beside it, so VoiceOver outlines the row.
        let reach = EdgeInsets(top: 0, leading: hasMedia && !lifted ? 0 : inset, bottom: 0, trailing: hasActions && !stacked ? 0 : inset)
        VStack(alignment: .leading, spacing: OuroItemMetrics.stackSpacing) {
            if lifted { mediaView(palette, lifted: true).allowsHitTesting(!letsTapsThrough) }
            HStack(alignment: top ? .top : .center, spacing: OuroItemMetrics.spacing) {
                if hasMedia && !lifted {
                    mediaView(palette, lifted: false).padding(.top, top ? OuroItemMetrics.mediaDrop(mediaSize) : 0)
                        .allowsHitTesting(!letsTapsThrough)
                }
                if stacked {
                    VStack(alignment: .leading, spacing: OuroItemMetrics.stackSpacing) {
                        pressable(words(palette, state), reach: reach)
                        if hasActions, content == nil { actionsView }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    OuroItemWordsAndActions {
                        OuroItemWordsAndContent {
                            pressable(words(palette, state), reach: reach)
                            if let content { contentView(content) }
                        }
                        #if os(macOS)
                        // Tab goes by where things are, so without this it would reach the actions before the content.
                        .focusSection()
                        #endif
                        if hasActions { actionsView }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if stacked, let content {
                contentView(content)
                if hasActions { actionsView }
            }
        }
        .padding(.vertical, OuroItemMetrics.verticalPadding(size))
        .padding(.horizontal, inset)
        .frame(minHeight: onPress == nil ? nil : OuroItemMetrics.pressableMinimumHeight)
        .overlay {
            if variant == .outline, !isFilled {
                shape.strokeBorder(Color(palette.line), lineWidth: OuroButtonMetrics.outlineWidth(contrast: contrast)).allowsHitTesting(false)
            }
            // A row that is itself on a fill has no other colour to take under a pointer.
            if filled != nil, onPress != nil, wordsFocused || (!isFilled && state == .hover) {
                shape.strokeBorder(Color(palette.title), lineWidth: OuroChoiceMetrics.focusRingWidth).allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .background {
            if onPress != nil || isFilled {
                RoundedRectangle(cornerRadius: isFilled && variant == .plain ? 0 : theme.radius(OuroItemMetrics.fillRadius(variant)), style: .continuous)
                    .fill(Color(isFilled && state == .rest ? palette.surface : state == .pressed ? palette.pressedFill : palette.hoverFill))
                    .opacity(isFilled || (state != .rest && onFill == nil) ? 1 : 0)
                    .animation(fade, value: state)
                    .allowsHitTesting(false)
                    .ignoresSafeArea(edges: isOnEdgePage && variant == .plain ? .horizontal : [])
            }
            if let onPress {
                OuroItemPressArea(isHeld: $areaHeld, onPress: onPress)
                    .ignoresSafeArea(edges: isOnEdgePage && variant == .plain ? .horizontal : [])
            }
        }
        .onHover { hovering = $0 }
        .accessibilityElement(children: .contain)
        .containerValue(\.ouroItemIsPressable, variant == .plain ? onPress != nil : nil)
        .containerValue(\.ouroItemIsFilled, isFilled)
    }

    private func words(_ palette: OuroItemPalette, _ state: OuroItemState) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.body.weight(.medium))
                .foregroundStyle(Color(state == .rest ? palette.title : state == .hover ? palette.hoverTitle : palette.pressedTitle))
                .lineLimit(OuroItemMetrics.titleLineLimit)
                .fixedSize(horizontal: false, vertical: true)
            if let description {
                Text(description)
                    .font(.subheadline)
                    .foregroundStyle(Color(state == .rest ? palette.description : state == .hover ? palette.hoverDescription : palette.pressedDescription))
                    .lineLimit(OuroItemMetrics.descriptionLineLimit)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .animation(fade, value: state)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The words are the row's one button when it has an `onPress`, as web's stretched link: its name is the title, as on
    /// web, and VoiceOver reads the description after it, as its value. The actions stay their own controls.
    @ViewBuilder private func pressable(_ words: some View, reach: EdgeInsets) -> some View {
        if let onPress {
            Button(action: onPress) {
                words
                    .frame(minHeight: OuroItemMetrics.pressableMinimumHeight)
                    .padding(reach)
                    .contentShape(Rectangle())
            }
                .buttonStyle(OuroItemPressStyle(isHeld: $wordsHeld, isFocused: $wordsFocused))
                .focusEffectDisabled(filled != nil)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(host?.spokenTitle ?? title)
                .accessibilityValue(description ?? "")
                .accessibilityAddTraits(.isButton)
                .modifier(OuroItemHostModifier(host: host, isPressable: true))
                // After the element, so its frame is the button's, out to the row's edge.
                .padding(EdgeInsets(top: 0, leading: -reach.leading, bottom: 0, trailing: -reach.trailing))
        } else {
            words
                .allowsHitTesting(!letsTapsThrough)
                .accessibilityElement(children: .combine)
                .modifier(OuroItemSpokenTitle(title: host?.spokenTitle, description: description))
                .modifier(OuroItemHostModifier(host: host, isPressable: false))
        }
    }

    @ViewBuilder private func mediaView(_ palette: OuroItemPalette, lifted: Bool) -> some View {
        let side = OuroItemMetrics.mediaSide(mediaSize)
        let shape = RoundedRectangle(cornerRadius: theme.radius(OuroItemMetrics.mediaRadius(mediaSize)), style: .continuous)
        if mediaSize == .icon {
            media
                .ouroOnFill(filled?.swapped)
                .font(.title3)
                .foregroundStyle(Color(palette.icon))
                // The tile keeps its 40 points at every text size, and past this what is in it would leave it.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: side, height: side)
                .background(shape.fill(Color(palette.iconFill)))
                .accessibilityHidden(true)
        } else if lifted {
            media
                .ouroOnFill(filled)
                .frame(maxWidth: .infinity)
                .aspectRatio(4 / 3, contentMode: .fit)
                .clipShape(shape)
        } else {
            media
                .ouroOnFill(filled)
                .frame(width: side, height: side)
                .clipShape(shape)
        }
    }

    /// The fill behind the content and the actions. At rest it is the one this row is on, or nil on the page.
    private var rowFill: Color.Resolved? {
        guard filled == nil else { return nil }
        let palette = OuroItemPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast, onFill: onFill))
        return switch state {
        case .rest: fillAround
        case .hover: palette.hoverFill
        case .pressed: palette.pressedFill
        }
    }

    @ViewBuilder private var actionsView: some View {
        if content == nil {
            actionsRow
        } else {
            // VoiceOver goes by where things are, so without an order it would reach the actions before the content. Only the
            // actions get one: on the media it would make an element of a hidden icon, or of a picture with no words.
            actionsRow.accessibilityElement(children: .contain).accessibilitySortPriority(-1)
        }
    }

    private var actionsRow: some View {
        HStack(spacing: 8) { actions }
            .ouroOnFill(filled)
            .environment(\.ouroLetsTapsThrough, letsTapsThrough)
            .environment(\.ouroRowFill, rowFill)
    }

    private func contentView(_ content: AnyView) -> some View {
        VStack(alignment: .leading, spacing: OuroItemMetrics.stackSpacing) { content }
            .ouroOnFill(filled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.ouroLetsTapsThrough, letsTapsThrough)
            .environment(\.ouroRowFill, rowFill)
    }
}

/// What an app's own screen adds to a row's one element: the words it speaks when they aren't its title, a press by assistive
/// technology told apart from a finger's, and focus by id.
package struct OuroItemHost {
    let spokenTitle: String?
    let onAssistivePress: () -> Void
    let id: [UInt8]
    let focus: FocusState<[UInt8]?>.Binding
    let spoken: AccessibilityFocusState<[UInt8]?>.Binding

    package init(spokenTitle: String?, id: [UInt8], focus: FocusState<[UInt8]?>.Binding, spoken: AccessibilityFocusState<[UInt8]?>.Binding, onAssistivePress: @escaping () -> Void) {
        self.spokenTitle = spokenTitle
        self.onAssistivePress = onAssistivePress
        self.id = id
        self.focus = focus
        self.spoken = spoken
    }
}

private struct OuroItemHostModifier: ViewModifier {
    let host: OuroItemHost?
    let isPressable: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if let host {
            if isPressable {
                content
                    .accessibilityAction { host.onAssistivePress() }
                    .focused(host.focus, equals: host.id)
                    .accessibilityFocused(host.spoken, equals: host.id)
            } else {
                content.accessibilityFocused(host.spoken, equals: host.id)
            }
        } else {
            content
        }
    }
}

/// A row nobody presses reads its words as they stand unless a screen gives it others for its title.
private struct OuroItemSpokenTitle: ViewModifier {
    let title: String?
    let description: String?

    @ViewBuilder func body(content: Content) -> some View {
        if let title {
            content.accessibilityLabel(description.map { "\(title), \($0)" } ?? title)
        } else {
            content
        }
    }
}

/// How a pressable row is drawn: at rest, under a pointer or held down (core's item states).
enum OuroItemState: Sendable { case rest, hover, pressed }

extension EnvironmentValues {
    /// Draws every pressable row here in one state whatever the pointer does, so a test can see its fill.
    @Entry var ouroItemHeldState: OuroItemState?
    /// The fill a pressable row draws behind its actions, so a button or a badge with no fill of its own reads on it.
    @Entry var ouroRowFill: Color.Resolved?
}

extension ContainerValues {
    /// Whether a plain row can be pressed, for the group it is in; nil for an `outline` row and for anything else.
    @Entry var ouroItemIsPressable: Bool?
    /// Whether a row has a fill of the app's own, for the group it is in.
    @Entry var ouroItemIsFilled = false
}

/// Says when its button is held, and leaves the drawing to the row, whose fill is behind all of it.
private struct OuroItemPressStyle: ButtonStyle {
    @Binding var isHeld: Bool
    @Binding var isFocused: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(OuroTellsFocus(isFocused: $isFocused))
            .opacity(isEnabled ? 1 : 0.5)
            .onChange(of: configuration.isPressed) { _, held in isHeld = held }
            // A press can take its own button away (an `onPress` that becomes nil), and then nothing says it let go.
            .onDisappear { isHeld = false }
    }
}

/// Says when the button its label is in has the keyboard's focus.
private struct OuroTellsFocus: ViewModifier {
    @Binding var isFocused: Bool
    @Environment(\.isFocused) private var focused

    func body(content: Content) -> some View {
        content
            .onChange(of: focused, initial: true) { _, now in if isFocused != now { isFocused = now } }
            .onDisappear { isFocused = false }
    }
}

/// Takes a tap on the part of a pressable row its button doesn't cover: the space around the words, the media, a badge.
/// It lies behind the row's content, so an Ouro button or a menu in the actions keeps its own tap (a gesture around the
/// row would also fire on a `Menu`); the media and a badge let the tap through to it, even a badge that is a button's
/// label. It is a button, so a drag that starts on it
/// scrolls the page and a finger that slides off lets go. It is hidden from VoiceOver and takes no keyboard focus,
/// since both have the row's one button.
private struct OuroItemPressArea: View {
    @Binding var isHeld: Bool
    let onPress: () -> Void

    var body: some View {
        Button(action: onPress) {
            Color.clear.contentShape(Rectangle())
        }
            .buttonStyle(OuroItemPressStyle(isHeld: $isHeld, isFocused: .constant(false)))
            .focusable(false)
            .accessibilityHidden(true)
    }
}

extension OuroItem where Media == EmptyView, Actions == EmptyView {
    /// A row with a title and a description.
    public init(
        _ title: String,
        description: String? = nil,
        variant: OuroItemVariant = OuroItemMetrics.defaultVariant,
        size: OuroItemSize = OuroItemMetrics.defaultSize,
        onPress: (() -> Void)? = nil
    ) {
        self.init(title, description: description, variant: variant, size: size, onPress: onPress, media: { EmptyView() }, actions: { EmptyView() })
    }

    /// A row with a title and a description, in a colour of the app's own, `fill`, as `#rrggbb`; nil draws the theme's row.
    public init(
        _ title: String,
        description: String? = nil,
        fill: String?,
        variant: OuroItemVariant = OuroItemMetrics.defaultVariant,
        size: OuroItemSize = OuroItemMetrics.defaultSize,
        onPress: (() -> Void)? = nil
    ) {
        self.init(title, description: description, fill: fill, variant: variant, size: size, onPress: onPress, media: { EmptyView() }, actions: { EmptyView() })
    }
}

extension OuroItem where Media == EmptyView {
    /// A row with trailing actions and no media.
    public init(
        _ title: String,
        description: String? = nil,
        variant: OuroItemVariant = OuroItemMetrics.defaultVariant,
        size: OuroItemSize = OuroItemMetrics.defaultSize,
        onPress: (() -> Void)? = nil,
        @ViewBuilder actions: () -> Actions
    ) {
        self.init(title, description: description, variant: variant, size: size, onPress: onPress, media: { EmptyView() }, actions: actions)
    }

    /// A row with trailing actions and no media, in a colour of the app's own, `fill`, as `#rrggbb`; nil draws the theme's row.
    public init(
        _ title: String,
        description: String? = nil,
        fill: String?,
        variant: OuroItemVariant = OuroItemMetrics.defaultVariant,
        size: OuroItemSize = OuroItemMetrics.defaultSize,
        onPress: (() -> Void)? = nil,
        @ViewBuilder actions: () -> Actions
    ) {
        self.init(title, description: description, fill: fill, variant: variant, size: size, onPress: onPress, media: { EmptyView() }, actions: actions)
    }
}

extension OuroItem where Media == Image {
    /// A row led by an SF Symbol in an icon tile.
    public init(
        _ title: String,
        description: String? = nil,
        systemImage: String,
        variant: OuroItemVariant = OuroItemMetrics.defaultVariant,
        size: OuroItemSize = OuroItemMetrics.defaultSize,
        onPress: (() -> Void)? = nil,
        @ViewBuilder actions: () -> Actions
    ) {
        self.init(title, description: description, variant: variant, size: size, mediaSize: .icon, onPress: onPress, media: { Image(systemName: systemImage) }, actions: actions)
    }

    /// A row led by an SF Symbol in an icon tile, in a colour of the app's own, `fill`, as `#rrggbb`; nil draws the theme's row.
    public init(
        _ title: String,
        description: String? = nil,
        systemImage: String,
        fill: String?,
        variant: OuroItemVariant = OuroItemMetrics.defaultVariant,
        size: OuroItemSize = OuroItemMetrics.defaultSize,
        onPress: (() -> Void)? = nil,
        @ViewBuilder actions: () -> Actions
    ) {
        self.init(title, description: description, fill: fill, variant: variant, size: size, mediaSize: .icon, onPress: onPress, media: { Image(systemName: systemImage) }, actions: actions)
    }
}

extension OuroItem where Media == Image {
    /// A row led by an SF Symbol in an icon tile, with content under its words.
    public init<Content: View>(
        _ title: String,
        description: String? = nil,
        systemImage: String,
        variant: OuroItemVariant = OuroItemMetrics.defaultVariant,
        size: OuroItemSize = OuroItemMetrics.defaultSize,
        onPress: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content,
        @ViewBuilder actions: () -> Actions
    ) {
        self.init(title, description: description, variant: variant, size: size, mediaSize: .icon, onPress: onPress, media: { Image(systemName: systemImage) }, content: content, actions: actions)
    }

    /// A row led by an SF Symbol in an icon tile, with content under its words, in a colour of the app's own, `fill`, as `#rrggbb`; nil draws the theme's row.
    public init<Content: View>(
        _ title: String,
        description: String? = nil,
        systemImage: String,
        fill: String?,
        variant: OuroItemVariant = OuroItemMetrics.defaultVariant,
        size: OuroItemSize = OuroItemMetrics.defaultSize,
        onPress: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content,
        @ViewBuilder actions: () -> Actions
    ) {
        self.init(title, description: description, fill: fill, variant: variant, size: size, mediaSize: .icon, onPress: onPress, media: { Image(systemName: systemImage) }, content: content, actions: actions)
    }
}

extension OuroItem where Media == Image, Actions == EmptyView {
    /// A row led by an SF Symbol in an icon tile, with no actions.
    public init(
        _ title: String,
        description: String? = nil,
        systemImage: String,
        variant: OuroItemVariant = OuroItemMetrics.defaultVariant,
        size: OuroItemSize = OuroItemMetrics.defaultSize,
        onPress: (() -> Void)? = nil
    ) {
        self.init(title, description: description, variant: variant, size: size, mediaSize: .icon, onPress: onPress, media: { Image(systemName: systemImage) }, actions: { EmptyView() })
    }

    /// A row led by an SF Symbol in an icon tile, with no actions, in a colour of the app's own, `fill`, as `#rrggbb`; nil draws the theme's row.
    public init(
        _ title: String,
        description: String? = nil,
        systemImage: String,
        fill: String?,
        variant: OuroItemVariant = OuroItemMetrics.defaultVariant,
        size: OuroItemSize = OuroItemMetrics.defaultSize,
        onPress: (() -> Void)? = nil
    ) {
        self.init(title, description: description, fill: fill, variant: variant, size: size, mediaSize: .icon, onPress: onPress, media: { Image(systemName: systemImage) }, actions: { EmptyView() })
    }
}

/// A list of ``OuroItem`` rows, web's `ItemGroup`: a label above that names the list, and lines between the rows
/// (`divided`), a bordered box around them (`outline`) or neither (`plain`).
///
/// ```swift
/// OuroItemGroup("Steps", ordered: true, empty: "No steps yet.") {
///     ForEach(recipe.steps) { step in OuroItem(step.text) }
/// }
/// ```
///
/// The label is a heading for VoiceOver, and the rows are one container it names. With no rows the group shows
/// `empty` in their place, a sentence or a view such as an ``OuroEmptyState``, outside the list. An `ordered`
/// group's rows each say where they are ("2 of 5"), for rows whose order means something, such as steps.
public struct OuroItemGroup<Content: View>: View {
    let label: String?
    let variant: OuroItemGroupVariant
    let ordered: Bool
    let empty: AnyView?
    let content: Content
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.ouroOnFill) private var onFill

    public init(_ label: String? = nil, variant: OuroItemGroupVariant = OuroItemMetrics.defaultGroupVariant, ordered: Bool = false, empty: String? = nil, @ViewBuilder content: () -> Content) {
        if let label { OuroAccessibleName.check(label, as: "OuroItemGroup's label") }
        self.label = label
        self.variant = variant
        self.ordered = ordered
        self.empty = empty.map { AnyView(OuroItemGroupEmptyText(words: $0)) }
        self.content = content()
    }

    /// A group that shows a view, such as an ``OuroEmptyState``, when it has no rows.
    public init<Empty: View>(_ label: String? = nil, variant: OuroItemGroupVariant = OuroItemMetrics.defaultGroupVariant, ordered: Bool = false, @ViewBuilder content: () -> Content, @ViewBuilder empty: () -> Empty) {
        if let label { OuroAccessibleName.check(label, as: "OuroItemGroup's label") }
        self.label = label
        self.variant = variant
        self.ordered = ordered
        self.empty = AnyView(empty())
        self.content = content()
    }

    public var body: some View {
        let palette = OuroItemPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast, onFill: onFill))
        let width = OuroButtonMetrics.outlineWidth(contrast: contrast)
        let shape = RoundedRectangle(cornerRadius: theme.radius(OuroItemMetrics.radius), style: .continuous)
        Group(subviews: content) { rows in
            // One pressable row starts its words 12 points in, so the label and the other plain rows start there too.
            let inset = rows.contains { $0.containerValues.ouroItemIsPressable == true && !$0.containerValues.ouroItemIsFilled } ? OuroItemMetrics.pressableInset : 0
            VStack(alignment: .leading, spacing: 8) {
                if let label {
                    Text(label)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color(palette.description))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.horizontal, variant == .outline ? 0 : inset)
                }
                if rows.isEmpty {
                    if let empty { empty }
                } else {
                    list(rows, inset: inset, palette: palette, width: width, shape: shape)
                }
            }
        }
    }

    /// The room between the group's frame and what is in it, which a filled row goes through.
    private var frameInset: CGFloat { variant == .outline ? OuroItemMetrics.outlineInset : 0 }

    /// Whether a row reaches both sides of the group: a `plain` one on a fill of the app's own.
    private func fillsWidth(_ row: Subview) -> Bool { row.containerValues.ouroItemIsFilled && row.containerValues.ouroItemIsPressable != nil }

    /// A divided group's filled rows are told apart by their colours.
    private func hasLine(between row: Subview, and next: Subview) -> Bool {
        switch variant {
        case .plain: false
        case .outline: true
        case .divided: !row.containerValues.ouroItemIsFilled && !next.containerValues.ouroItemIsFilled
        }
    }

    private func list(_ rows: SubviewsCollection, inset: CGFloat, palette: OuroItemPalette, width: CGFloat, shape: RoundedRectangle) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                row.modifier(OuroItemPosition(words: ordered ? OuroItemMetrics.position(index, of: rows.count) : nil))
                    .padding(.horizontal, fillsWidth(row) ? 0 : frameInset + (row.containerValues.ouroItemIsPressable == false ? inset : 0))
                    .modifier(OuroItemGroupCorners(shape: shape, isFramed: variant == .outline, isFilled: fillsWidth(row), isFirst: index == 0, isLast: index == rows.count - 1))
                if index < rows.count - 1, hasLine(between: row, and: rows[index + 1]) {
                    Rectangle()
                        .fill(Color(palette.line))
                        .frame(height: width)
                        .padding(.horizontal, fillsWidth(row) || fillsWidth(rows[index + 1]) ? 0 : frameInset)
                        .accessibilityHidden(true)
                }
            }
        }
        .overlay {
            if variant == .outline { shape.strokeBorder(Color(palette.line), lineWidth: width).allowsHitTesting(false) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(label ?? ""))
    }
}

/// Cuts a filled row at the top or the bottom of an outlined group to the group's corners, and leaves the others alone.
private struct OuroItemGroupCorners: ViewModifier {
    let shape: RoundedRectangle
    let isFramed: Bool
    let isFilled: Bool
    let isFirst: Bool
    let isLast: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if isFramed {
            content.clipShape(OuroItemGroupCut(radius: shape.cornerSize.width, top: isFilled && isFirst, bottom: isFilled && isLast))
        } else {
            content
        }
    }
}

private struct OuroItemGroupCut: Shape {
    let radius: CGFloat
    let top: Bool
    let bottom: Bool

    func path(in rect: CGRect) -> Path {
        // Far past the row where nothing is cut, so a control's focus ring still shows.
        guard top || bottom else { return Path(rect.insetBy(dx: -1000, dy: -1000)) }
        return UnevenRoundedRectangle(topLeadingRadius: top ? radius : 0, bottomLeadingRadius: bottom ? radius : 0,
                                      bottomTrailingRadius: bottom ? radius : 0, topTrailingRadius: top ? radius : 0, style: .continuous).path(in: rect)
    }
}

/// An ordered group's row position, spoken after the row as VoiceOver's custom content.
private struct OuroItemPosition: ViewModifier {
    let words: String?

    func body(content: Content) -> some View {
        if let words {
            content.accessibilityCustomContent("Position", Text(words), importance: .high)
        } else {
            content
        }
    }
}

/// An ``OuroItemGroup``'s `empty` sentence, web's `text-sm text-muted-foreground`.
private struct OuroItemGroupEmptyText: View {
    let words: String
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.ouroOnFill) private var onFill

    var body: some View {
        Text(words)
            .font(.subheadline)
            .foregroundStyle(Color(OuroItemPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast, onFill: onFill)).description))
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension VerticalAlignment {
    private enum OuroItemWords: AlignmentID {
        static func defaultValue(in dimensions: ViewDimensions) -> CGFloat { dimensions[VerticalAlignment.center] }
    }

    /// The middle of a row's words, which its actions are centred on.
    fileprivate static let ouroItemWords = VerticalAlignment(OuroItemWords.self)
}

/// A row's words with its content under them. The height it is offered is the least its words' line takes, which
/// ``OuroItemWordsAndActions`` gives as its actions' height, so the content starts under both.
private struct OuroItemWordsAndContent: Layout {
    private func frames(_ proposal: ProposedViewSize, _ subviews: Subviews) -> (words: CGRect, content: CGRect?, line: CGFloat)? {
        guard let words = subviews.first else { return nil }
        func size(_ view: LayoutSubview) -> CGSize {
            let size = view.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
            return CGSize(width: proposal.width ?? size.width, height: size.height)
        }
        let wordsSize = size(words)
        let line = max(wordsSize.height, proposal.height ?? 0)
        let content = subviews.dropFirst().first.map { CGRect(origin: CGPoint(x: 0, y: line + OuroItemMetrics.stackSpacing), size: size($0)) }
        return (CGRect(origin: CGPoint(x: 0, y: (line - wordsSize.height) / 2), size: wordsSize), content, line)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let frames = frames(proposal, subviews) else { return .zero }
        return CGSize(width: max(frames.words.width, frames.content?.width ?? 0), height: frames.content?.maxY ?? frames.line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let frames = frames(ProposedViewSize(width: bounds.width, height: proposal.height), subviews) else { return }
        for (view, frame) in zip(subviews, [frames.words, frames.content].compactMap(\.self)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? {
        guard guide == .ouroItemWords, let frames = frames(proposal, subviews) else { return nil }
        return bounds.minY + frames.line / 2
    }
}

/// A row's words and content, and its actions. The actions keep their own width, as web's `auto` column does, and the words
/// get the rest: squeezed, a segmented control truncated its labels (Gatefold's Fine-Tune, 2026-11-22). The actions are
/// centred on the words, never on the content, which goes under the words and lines up with them. Where the words would get
/// less than ``OuroItemMetrics/minimumWordsWidth``, the actions go under both.
private struct OuroItemWordsAndActions: Layout {
    private struct Plan {
        var column: ProposedViewSize
        var actions: CGRect?
        var size: CGSize
    }

    private func plan(_ width: CGFloat?, _ subviews: Subviews) -> Plan? {
        guard let column = subviews.first else { return nil }
        guard let actions = subviews.dropFirst().first else {
            let offer = ProposedViewSize(width: width, height: nil), size = column.sizeThatFits(offer)
            return Plan(column: offer, size: CGSize(width: width ?? size.width, height: size.height))
        }
        let ideal = actions.sizeThatFits(.unspecified)
        let taken = ideal.width + OuroItemMetrics.spacing
        if width.map({ $0 - taken >= OuroItemMetrics.minimumWordsWidth }) ?? true {
            let offer = ProposedViewSize(width: width.map { $0 - taken }, height: ideal.height)
            let words = column.dimensions(in: offer)
            let whole = width ?? words.width + taken
            let frame = CGRect(origin: CGPoint(x: whole - ideal.width, y: words[.ouroItemWords] - ideal.height / 2), size: ideal)
            return Plan(column: offer, actions: frame, size: CGSize(width: whole, height: words.height))
        }
        let offer = ProposedViewSize(width: width, height: nil), size = column.sizeThatFits(offer)
        let narrow = min(ideal.width, width ?? ideal.width)
        let height = actions.sizeThatFits(ProposedViewSize(width: narrow, height: nil)).height
        let frame = CGRect(x: 0, y: size.height + OuroItemMetrics.stackSpacing, width: narrow, height: height)
        return Plan(column: offer, actions: frame, size: CGSize(width: width ?? size.width, height: frame.maxY))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        plan(proposal.width, subviews)?.size ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let plan = plan(bounds.width, subviews) else { return }
        subviews[0].place(at: bounds.origin, proposal: plan.column)
        if let frame = plan.actions {
            subviews[1].place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }
}
