public import SwiftUI

/// A button's visual weight, as on web: `solid` for the screen's main action, `soft` for secondary actions,
/// `outline` for a quiet bordered control, `plain` for a borderless one, and `glass` for Liquid Glass (iOS 26 and
/// macOS 26; a material before them), the way Spoonjoy and Gatefold float actions over content.
public enum OuroButtonVariant: String, CaseIterable, Sendable { case solid, soft, outline, plain, glass }

/// A button's size, as on web. On a touch screen every size is at least 44 points tall (core claim `target.touch`);
/// with a pointer they step down to desktop density.
public enum OuroButtonSize: String, CaseIterable, Sendable {
    case sm, md, lg

    /// The smallest target a control may have on `input`: 44 points on a touch screen.
    public static func minimumTarget(on input: OuroInput) -> CGFloat { input == .touch ? 44 : 24 }

    /// The button's minimum pressable height: 44, 50 and 56 on a touch screen, 28, 32 and 40 with a pointer.
    public func minimumHeight(on input: OuroInput) -> CGFloat {
        minimumHeight(on: input, target: Self.minimumTarget(on: .touch))
    }

    /// The minimum pressable height when the touch target is `target` points, as inside an `.ouroSheet`
    /// (``OuroSheetMetrics/touchTarget``): never below it on a touch screen, and desktop density with a pointer.
    public func minimumHeight(on input: OuroInput, target: CGFloat) -> CGFloat {
        switch (self, input) {
        case (.sm, .touch): max(44, target)
        case (.md, .touch): max(50, target)
        case (.lg, .touch): max(56, target)
        case (.sm, .pointer): 28
        case (.md, .pointer): 32
        case (.lg, .pointer): 40
        }
    }

    /// The height the button is drawn at, which grows with the text: on a touch screen a small button is drawn 34 points
    /// tall, centred in its 44-point target, Apple's small-control proportion; the others are drawn at their full
    /// target, 50 and 56 points, the proportions of iOS 26's prominent buttons.
    public func visualHeight(on input: OuroInput, target: CGFloat) -> CGFloat {
        self == .sm && input == .touch ? 34 : minimumHeight(on: input, target: target)
    }

    /// Padding at the label's sides: generous, so a pill's ends have room to round.
    public var horizontalPadding: CGFloat {
        switch self { case .sm: 14; case .md: 20; case .lg: 24 }
    }

    /// The padding a `variant` takes: none for `plain`, whose words sit on the layout margin as the system's borderless
    /// buttons' do (its target still reaches 44 points), the size's own otherwise.
    public func horizontalPadding(for variant: OuroButtonVariant) -> CGFloat { variant == .plain ? 0 : horizontalPadding }

    /// An icon beside the words, a step smaller than them so it never outweighs them.
    var iconFont: Font {
        switch self {
        case .sm: .footnote.weight(.semibold)
        case .md, .lg: .subheadline.weight(.semibold)
        }
    }

    /// Semibold, as Apple's prominent buttons are; a regular weight reads as a link rather than a control.
    var font: Font {
        switch self {
        case .sm: .subheadline.weight(.semibold)
        case .md, .lg: .body.weight(.semibold)
        }
    }
}

/// A button's outline: `rounded`, the default, the theme's control radius (``OuroTheme/controlCorner``) as a squircle,
/// as web's button is in every theme; or `pill`, a capsule, for a moment that wants Apple's iOS 26 look.
public enum OuroButtonShape: String, CaseIterable, Sendable { case rounded, pill }

/// The resolved colours of a button, for one tone, variant and theme as seen. `surface` is what the label sits on:
/// the fill, or the page (`background`) when the variant has none. Its label reads at 5:1 on it (7:1 under
/// increased contrast) in every theme; core claim `contrast.text`.
public struct OuroButtonPalette: Sendable {
    public var label: Color.Resolved
    public var fill: Color.Resolved?
    public var border: Color.Resolved?
    public var surface: Color.Resolved

    /// `isEnabled: false` gives the disabled look, the same for every tone and variant: a muted fill with an outline
    /// and a label still reading at the target, rather than web's half opacity, which Xcode's audit fails.
    /// `action` is the app's main-action colours (``OuroAction``, web's `--ouro-action`): only a solid primary
    /// button, the page's main action, takes them.
    public init(tone: OuroTone, variant: OuroButtonVariant, style: OuroHXStyle, isEnabled: Bool = true, action: OuroAction? = nil) {
        let c = style.colors
        let action = tone == .primary && variant == .solid ? action : nil
        if !isEnabled, let action, let disabled = action.disabledFill {
            // Web's `--ouro-action-disabled` and its foreground: the app's own disabled main action, unless no label
            // can read on that fill at the target (Cookbook's grey reaches 5.8:1 at most, short of Increase
            // Contrast's 7:1); then it greys out like any button below.
            let base = OuroInk.r(disabled)
            let text = OuroInk.readable(OuroInk.r(action.disabledForeground ?? action.foreground), on: base, style)
            if OuroColor.contrastRatio(text, base) >= OuroInk.target(style) {
                fill = base
                surface = base
                border = nil
                label = text
                return
            }
        }
        guard isEnabled else {
            // Every variant looks the same disabled: a muted chip with an outline and a label that still reads. Some
            // themes' tones are close to their muted grey, so the outline and fill, not the colour alone, say it.
            let muted = OuroInk.r(c.muted)
            fill = muted
            surface = muted
            border = OuroColor.push(OuroInk.r(c.border), against: muted, to: style.contrast == .increased ? OuroColor.increasedLineContrast : OuroButtonMetrics.disabledOutlineContrast)
            label = OuroInk.readable(OuroInk.r(c.mutedForeground), on: muted, style)
            return
        }
        let background = OuroInk.r(c.background)
        let (toneFill, toneLabel) = action.map { ($0.fill, $0.foreground) } ?? tone.fill(c)
        let fill = OuroInk.r(toneFill)
        // Secondary's own colour is a pale fill, so as text it reads as the page's foreground.
        let toneText = tone == .secondary ? OuroInk.r(c.foreground) : fill
        switch variant {
        case .solid:
            // The label first; where even white or black falls short, the fill moves away from it.
            // Secondary's pale fill takes a step of the page's foreground, so solid reads stronger than soft.
            let base = tone == .secondary ? OuroInk.tint(OuroInk.r(c.foreground), over: fill, OuroButtonMetrics.secondarySolidStep(scheme: style.scheme)) : fill
            let text = OuroInk.readable(OuroInk.r(toneLabel), on: base, style)
            let shown = OuroColor.contrastRatio(text, base) >= OuroInk.target(style) ? base : OuroColor.push(base, against: text, to: OuroInk.target(style))
            self.fill = shown
            surface = shown
            label = text
            border = nil
        case .soft:
            // A little stronger in dark, where a faint tint over near-black reads as mud.
            let tinted = tone == .secondary ? fill : OuroInk.tint(fill, over: background, OuroButtonMetrics.softTint(scheme: style.scheme))
            self.fill = tinted
            surface = tinted
            label = OuroInk.readable(toneText, on: tinted, style)
            border = nil
        case .outline:
            self.fill = nil
            surface = background
            label = OuroInk.readable(toneText, on: background, style)
            // In its tone at 50% over the page, so an outline row reads as its tones; secondary keeps the border. Under
            // increased contrast, the full tone, raised to 3:1, so the line stays its colour rather than going grey.
            let increased = style.contrast == .increased
            // Secondary's is the page's foreground at 25%, a neutral that still reads beside the tones.
            let neutral = OuroInk.tint(OuroInk.r(c.foreground), over: background, OuroButtonMetrics.neutralOutlineTint)
            let line = tone == .secondary ? (increased ? OuroInk.r(c.border) : neutral) : (increased ? fill : OuroInk.tint(fill, over: background, OuroButtonMetrics.outlineTint))
            border = OuroColor.push(line, against: background, to: style.contrast == .increased ? OuroColor.increasedLineContrast : 1)
        case .plain:
            self.fill = nil
            surface = background
            label = OuroInk.readable(toneText, on: background, style)
            border = nil
        case .glass:
            // Glass shows the page through it, so the label is measured against the page, with a margin: the glass
            // lifts the page a little toward white, and a label made at exactly the target read just under it.
            self.fill = nil
            surface = background
            label = OuroColor.push(tone == .primary ? OuroInk.r(c.foreground) : toneText, against: background,
                                   to: OuroInk.target(style) + OuroButtonMetrics.glassLabelMargin)
            border = nil
        }
    }
}

extension OuroButtonPalette {
    /// The same button on a pressable row's fill (``OuroItem``): with no fill of its own, its label is raised to read there.
    func on(row fill: Color.Resolved?, _ style: OuroHXStyle) -> Self {
        guard let fill, self.fill == nil else { return self }
        var raised = self
        raised.label = OuroInk.readable(label, on: fill, style)
        return raised
    }
}

/// Metrics and motion every ``OuroButton`` shares, as data.
public enum OuroButtonMetrics {
    /// How strongly a disabled button's outline reads on its muted fill (3:1 under increased contrast): enough to show
    /// the chip where a theme's tone is close to its muted grey.
    public static let disabledOutlineContrast = 1.5

    /// The room at each end of a plain button's words in what is drawn behind them: its press shade, or its disabled chip.
    static let plainRoom: CGFloat = 8

    /// Core's press scale while pressed, or none under Reduce Motion.
    public static func pressScale(isPressed: Bool, reduceMotion: Bool) -> Double {
        OuroMotion.pressScale(isPressed: isPressed, reduceMotion: reduceMotion)
    }

    /// A rounded button's corner for a button `height` points tall in `theme`: the theme's control radius, at most half
    /// the height, as CSS draws a `border-radius` larger than the box.
    public static func controlCorner(theme: OuroTheme, height: Double) -> Double { min(theme.controlCorner, height / 2) }

    /// A pill's end radius for a button `height` points tall: half of it, a capsule, at every text size, up to 44
    /// points, so a label wrapped onto several lines becomes a rounded rectangle rather than an oval. A small or plain
    /// button has less room beside its words, so its ends stop sooner once they wrap (`WordsRoom`).
    public static func pillRadius(height: CGFloat) -> CGFloat { min(height / 2, 44) }

    /// The room above and below a button's words.
    static let verticalPadding: CGFloat = 7

    /// The largest corner that keeps clear of words `beside` points in from the side and `above` points down from the
    /// top: a circle through the words' own corner.
    static func cornerClear(beside: CGFloat, above: CGFloat) -> CGFloat { beside + above + (2 * beside * above).squareRoot() }

    /// How far past the text target a glass button's label is pushed against the page. The glass lifts what is under
    /// it a little toward white, so a label made at exactly 5:1 against the page read 4.90:1 on the glass on iPad.
    public static let glassLabelMargin = 0.5

    /// How much of the page tints a glass button, so the glass stays near the page its label is made readable on.
    public static func glassPageTint(scheme: ColorScheme) -> Double { scheme == .dark ? 0.6 : 0.35 }

    /// How much of its tone a soft fill washes over the page: 14% in light, 26% in dark, where less reads as mud.
    public static func softTint(scheme: ColorScheme) -> Double { scheme == .dark ? 0.26 : 0.14 }

    /// How much of its tone an outline is drawn with over the page.
    public static let outlineTint = 0.5
    /// An outline's width: a point, or two under increased contrast.
    public static func outlineWidth(contrast: ColorSchemeContrast) -> CGFloat { contrast == .increased ? 2 : 1 }
    /// How much of the page's foreground secondary's solid fill takes over its pale colour: more in dark, where the
    /// step reads smaller.
    public static func secondarySolidStep(scheme: ColorScheme) -> Double { scheme == .dark ? 0.12 : 0.1 }
    /// How much of the page's foreground secondary's outline is drawn with.
    public static let neutralOutlineTint = 0.25

}

/// Ouro HX's button look for any SwiftUI `Button`: `.buttonStyle(.ouro(.soft, tone: .destructive))`.
///
/// It keeps every size at least 44 points tall on a touch screen, lets its label wrap at large text sizes instead of
/// truncating, shrinks to core's press scale (not under Reduce Motion), and takes its colours from the theme.
public struct OuroButtonStyle: ButtonStyle {
    public var variant: OuroButtonVariant
    public var tone: OuroTone
    public var size: OuroButtonSize
    public var shape: OuroButtonShape
    public var fullWidth: Bool
    /// Set by ``OuroButton/init(name:tone:variant:size:shape:fullWidth:role:loading:loadingLabel:haptic:action:label:)``,
    /// whose label may show only an icon: drawn as web draws an icon-only button, with no padding at its sides and at
    /// least as wide as it is tall.
    var iconOnly = false

    public init(_ variant: OuroButtonVariant = .solid, tone: OuroTone = .primary, size: OuroButtonSize = .md, shape: OuroButtonShape = .rounded, fullWidth: Bool = false) {
        self.variant = variant
        self.tone = tone
        self.size = size
        self.shape = shape
        self.fullWidth = fullWidth
    }

    public func makeBody(configuration: Configuration) -> some View {
        ButtonBody(style: self, configuration: configuration)
    }

    /// The tone drawn for a button with `role`: a destructive role draws in the destructive tone unless a tone other
    /// than primary was asked for, so `Button("Delete", role: .destructive) {}.buttonStyle(.ouro())` reads as one.
    public func resolvedTone(for role: ButtonRole?) -> OuroTone {
        role == .destructive && tone == .primary ? .destructive : tone
    }

    private struct ButtonBody: View {
        let style: OuroButtonStyle
        let configuration: Configuration
        @Environment(\.ouroTheme) private var theme
        @Environment(\.colorScheme) private var scheme
        @Environment(\.colorSchemeContrast) private var contrast
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var environmentEnabled
        @Environment(\.ouroButtonLoading) private var loading
        @Environment(\.ouroTouchTarget) private var touchTarget
        /// A loading button is disabled but keeps its tone: it is busy, not unavailable.
        private var isEnabled: Bool { environmentEnabled || loading }
        @Environment(\.ouroButtonFillsWidth) private var fillsWidth
        @Environment(\.ouroButtonOwnsLabel) private var ownsLabel
        @Environment(\.ouroAction) private var action
        @Environment(\.ouroHeldPress) private var heldPress
        @Environment(\.ouroRowFill) private var rowFill
        /// A line of a button's words at this text size.
        @ScaledMetric(relativeTo: .body) private var line: CGFloat = 22
        private var fills: Bool { style.fullWidth || fillsWidth }
        /// Words with nothing behind them, until a press or being disabled draws it.
        private var isWords: Bool { style.variant == .plain && !style.iconOnly }

        var body: some View {
            let look = OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast)
            let palette = OuroButtonPalette(tone: style.resolvedTone(for: configuration.role), variant: style.variant, style: look, isEnabled: isEnabled, action: (action ?? theme.action)?.colors(for: scheme))
                .on(row: rowFill, look)
            let pressed = heldPress ?? configuration.isPressed
            let visual = style.size.visualHeight(on: .current, target: touchTarget)
            let pressable = style.size.minimumHeight(on: .current, target: touchTarget)
            // The narrowest the target may be: 44 points on a touch screen (46 inside a sheet), 24 with a pointer.
            let targetWidth = OuroInput.current == .touch ? max(touchTarget, OuroButtonSize.minimumTarget(on: .touch)) : OuroButtonSize.minimumTarget(on: .pointer)
            // A pill is a capsule at every height, its ends half the height it is drawn (taller at large text sizes),
            // up to 44 points: a label wrapped onto several lines becomes a rounded rectangle, not an oval. Circular
            // ends, a true capsule: a continuous corner at half the height reads slightly square.
            // Wrapped words reach into the corners, where one line's sit between them, so theirs are smaller.
            let words = style.iconOnly ? nil : WordsRoom(
                beside: isWords ? OuroButtonMetrics.plainRoom : style.size.horizontalPadding(for: style.variant),
                oneLine: max(visual, line * 1.5 + 2 * OuroButtonMetrics.verticalPadding))
            let shape = style.shape == .pill ? AnyShape(PillShape(words: words)) : AnyShape(OuroControlShape(theme: theme, words: words))
            configuration.label
                // Ouro's icon-and-words spacing on an OuroButton's own label only, so a plain `Button` styled
                // `.ouro()` keeps a label style set around it (`.iconOnly`, `.titleOnly`).
                .modifier(OuroLabelIfOwned(owned: ownsLabel, iconFont: style.size.iconFont))
                .font(style.size.font)
                .multilineTextAlignment(.center)
                // Wraps instead of truncating at every text size (core claim `text.reflows`).
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(Color(palette.label))
                // An icon-only button has no padding at its sides, as on web: its height sets its width, below.
                .padding(.horizontal, style.iconOnly ? 0 : style.size.horizontalPadding(for: style.variant))
                // Centred, not on the margin, so the words can have the room inside.
                .padding(.horizontal, isWords && fills ? OuroButtonMetrics.plainRoom : 0)
                .padding(.vertical, OuroButtonMetrics.verticalPadding)
                .frame(maxWidth: fills ? .infinity : nil, minHeight: visual)
                .modifier(DrawnWidth(iconOnly: style.iconOnly, targetWidth: targetWidth))
                // The shade fades in on its own curve, as web's does, not on the press spring below.
                .background {
                    background(palette, shape: shape, pressed: pressed)
                        .padding(.horizontal, isWords && !fills ? -OuroButtonMetrics.plainRoom : 0)
                        .animation(OuroMotion.pressShadeStep(reduceMotion: reduceMotion).animation, value: pressed)
                }
                .modifier(GlassIfNeeded(enabled: style.variant == .glass, interactive: isEnabled, shape: shape,
                                        page: Color(palette.surface), scheme: scheme))
                .scaleEffect(OuroButtonMetrics.pressScale(isPressed: pressed, reduceMotion: reduceMotion))
                // Springs both ways, critically damped, landing where web's 160 ms ease out does; a spring picks up
                // from wherever the press had got to rather than restarting.
                .animation(OuroMotion.animation(pressed ? .pressIn : .pressOut, reduceMotion: reduceMotion), value: pressed)
                // The target reaches past a small capsule to the full 44 points, and past an icon's square drawn
                // narrower than that, and the hit area is the whole of it.
                .modifier(IconOnlyTarget(iconOnly: style.iconOnly, targetWidth: targetWidth))
                .padding(.vertical, max(0, (pressable - visual) / 2))
                .contentShape(Rectangle())
        }

        @ViewBuilder
        private func background(_ p: OuroButtonPalette, shape: AnyShape, pressed: Bool) -> some View {
            let layer = Color(p.label).opacity(pressed ? 0.12 : 0)
            let w = OuroButtonMetrics.outlineWidth(contrast: contrast)
            if let fill = p.fill {
                shape.fill(Color(fill)).overlay(shape.fill(layer)).overlay {
                    if let border = p.border { shape.stroke(Color(border), lineWidth: w).padding(w / 2) }
                }
            } else if let border = p.border {
                shape.stroke(Color(border), lineWidth: w).padding(w / 2).background(shape.fill(layer))
            } else {
                shape.fill(layer)
            }
        }
    }

    /// How wide a button is drawn. A button with words is at least the target's width. An icon-only button is at least
    /// as wide as it is tall, as web's `min-w-(--ouro-button-h)` makes it
    /// ([button.tsx](https://github.com/ourostack/ouro-ui/blob/f348f042225d49dedf2fd15ac771394476c5c4e0/registry/ouro/components/ouro/button/button.tsx#L360-L366)),
    /// so an icon sits in a square, or a circle where the corners are half the height. Its target reaches past that
    /// square instead (`IconOnlyTarget`), so a small one is still drawn square inside a 44-point target.
    private struct DrawnWidth: ViewModifier {
        let iconOnly: Bool
        let targetWidth: CGFloat

        func body(content: Content) -> some View {
            if iconOnly {
                AtLeastAsWideAsTall { content }
            } else {
                content.frame(minWidth: targetWidth)
            }
        }
    }

    /// An icon-only button's target: at least `targetWidth` wide, centred on the square drawn inside it.
    private struct IconOnlyTarget: ViewModifier {
        let iconOnly: Bool
        let targetWidth: CGFloat

        func body(content: Content) -> some View {
            if iconOnly { content.frame(minWidth: targetWidth) } else { content }
        }
    }

    /// Lays its one subview out at least as wide as it is tall, at whatever height the text size makes it, and a
    /// subview wider than that keeps its width: web's height is a floor for the width, never the width.
    private struct AtLeastAsWideAsTall: Layout {
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            guard let label = subviews.first else { return .zero }
            let size = label.sizeThatFits(proposal)
            return CGSize(width: max(size.width, size.height), height: size.height)
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews.first?.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: ProposedViewSize(bounds.size))
        }
    }

    private struct GlassIfNeeded: ViewModifier {
        let enabled: Bool
        let interactive: Bool
        let shape: AnyShape
        /// The page the label is made readable on.
        let page: Color
        let scheme: ColorScheme

        func body(content: Content) -> some View {
            if !enabled {
                content
            } else if #available(iOS 26, macOS 26, visionOS 26, *) {
                // Untinted, the glass drifts from the page the label is made readable on: after a theme switch iOS 26
                // can keep the last scheme's glass (1.05:1, #647), and iOS 27 lifts what is under it toward white
                // (2.9:1 over a coloured field). Tinted with the page, it stays near it.
                content.glassEffect(.regular.tint(page.opacity(OuroButtonMetrics.glassPageTint(scheme: scheme))).interactive(interactive), in: shape)
            } else {
                content.background(.regularMaterial, in: shape)
            }
        }
    }
}

/// An app's main-action colours, web's `--ouro-action`, `--ouro-action-foreground`, `--ouro-action-disabled` and
/// `--ouro-action-disabled-foreground`. A solid primary button, the page's main action, paints these instead of the
/// theme's primary; every other button keeps the theme's tones. The label is still raised until it reads on the fill.
public struct OuroAction: Sendable, Equatable {
    public var fill: Color
    public var foreground: Color
    /// The disabled main action's fill; nil keeps the muted chip every disabled button shows.
    public var disabledFill: Color?
    public var disabledForeground: Color?

    public init(fill: Color, foreground: Color, disabledFill: Color? = nil, disabledForeground: Color? = nil) {
        self.fill = fill
        self.foreground = foreground
        self.disabledFill = disabledFill
        self.disabledForeground = disabledForeground
    }
}

/// ``OuroAction`` for each colour scheme, as a theme sets `--ouro-action` in light and dark.
public struct OuroActionColors: Sendable, Equatable {
    public var light: OuroAction
    public var dark: OuroAction

    public init(light: OuroAction, dark: OuroAction) {
        self.light = light
        self.dark = dark
    }

    public func colors(for scheme: ColorScheme) -> OuroAction { scheme == .dark ? dark : light }
}

extension EnvironmentValues {
    /// The app's main-action colours; see ``View/ouroAction(light:dark:)``.
    @Entry public var ouroAction: OuroActionColors? = nil
}

extension View {
    /// Paints every solid primary ``OuroButton`` inside in the app's own main-action colours, as a web theme sets
    /// `--ouro-action`: `.ouroAction(light: OuroAction(fill: charcoal, foreground: bone), dark: …)`. Without it a
    /// button takes the theme's own, ``OuroTheme/action`` (Cookbook's charcoal), or else the primary.
    public func ouroAction(light: OuroAction, dark: OuroAction) -> some View {
        environment(\.ouroAction, OuroActionColors(light: light, dark: dark))
    }
}

extension EnvironmentValues {
    /// Set by ``OuroButton`` while `loading`, so its style keeps the tone rather than the disabled look.
    @Entry var ouroButtonLoading = false
    /// Set by ``OuroButton``, whose label takes Ouro's icon spacing; a plain `Button` keeps the label style around it.
    @Entry var ouroButtonOwnsLabel = false
}

private struct OuroHeldPressKey: EnvironmentKey {
    static let defaultValue: Bool? = nil
}

@_spi(OuroMotionClock) extension EnvironmentValues {
    /// Holds an ``OuroButtonStyle`` button pressed (true) or released (false) whatever the finger does, so a test can
    /// film the press one clock tick at a time: XCUITest's tap presses and lifts at once, and its long press blocks
    /// screenshots until it lets go. Nil, the default, follows the finger. Test-only, like ``OuroMotionClock``.
    public var ouroHeldPress: Bool? {
        get { self[OuroHeldPressKey.self] }
        set { self[OuroHeldPressKey.self] = newValue }
    }
}

/// An ``OuroButton``'s name, given with a label of its own, as its accessibility label; nothing when its label is its
/// title's words.
private struct OuroButtonName: ViewModifier {
    let name: String?
    func body(content: Content) -> some View {
        if let name { content.accessibilityLabel(Text(name)) } else { content }
    }
}

private struct OuroLabelIfOwned: ViewModifier {
    let owned: Bool
    let iconFont: Font
    func body(content: Content) -> some View {
        if owned { content.labelStyle(ButtonLabel(iconFont: iconFont)) } else { content }
    }
}

extension ButtonStyle where Self == OuroButtonStyle {
    /// Ouro HX's button look: `.buttonStyle(.ouro())`, or `.buttonStyle(.ouro(.glass, shape: .pill))` for a capsule.
    public static func ouro(_ variant: OuroButtonVariant = .solid, tone: OuroTone = .primary, size: OuroButtonSize = .md, shape: OuroButtonShape = .rounded, fullWidth: Bool = false) -> OuroButtonStyle {
        OuroButtonStyle(variant, tone: tone, size: size, shape: shape, fullWidth: fullWidth)
    }
}

extension View {
    /// SwiftUI's own `buttonStyle`, for a button of the kit's, which has its own stop for Tab.
    func styled<Style: ButtonStyle>(_ style: Style) -> some View { buttonStyle(style) }
}

#if os(macOS)
extension View {
    /// Draws the buttons in this view in Ouro HX's look and makes each a stop for Tab, whatever the Mac's keyboard navigation
    /// setting is. `.buttonStyle(.ouro())` on a Mac is this one: SwiftUI's own gives a style no way to press its button.
    public func buttonStyle(_ style: OuroButtonStyle) -> some View {
        buttonStyle(OuroTabbedButtonStyle(look: style, ring: style.shape == .pill ? .round : .control))
    }

    /// Gives the buttons in this view core's press and makes each a stop for Tab, whatever the Mac's keyboard navigation setting
    /// is. `.buttonStyle(.ouroPress)` on a Mac is this one.
    public func buttonStyle(_ style: OuroPressStyle) -> some View {
        buttonStyle(OuroTabbedButtonStyle(look: style))
    }

    /// Presses the ``OuroCheckboxMark`` in this view's buttons and makes each a stop for Tab that Space turns, whatever the Mac's
    /// keyboard navigation setting is. `.buttonStyle(OuroCheckboxPressStyle())` on a Mac is this one. The box shows the ring.
    public func buttonStyle(_ style: OuroCheckboxPressStyle) -> some View {
        buttonStyle(OuroTabbedButtonStyle(look: style, ring: .none, keys: [.space]))
    }
}

private struct OuroTabbedButtonStyle<Look: ButtonStyle>: PrimitiveButtonStyle {
    let look: Look
    var ring = OuroStopRing.control
    var keys: Set<KeyEquivalent> = [.space, .return]

    func makeBody(configuration: Configuration) -> some View {
        Button(configuration)
            .styled(look)
            .ouroKeyStop(ring, keys: keys) { configuration.trigger() }
    }
}
#endif

/// Ouro HX's button: the obvious control for any action, web's `Button`.
///
/// ```swift
/// OuroButton("Save", systemImage: "checkmark", loading: saving) { save() }
/// OuroButton("Delete", tone: .destructive, variant: .soft) { delete() }
/// OuroButton("Add to list", variant: .glass, shape: .pill) { add() }
/// OuroButton(name: "Close", variant: .plain, action: close) { Image(systemName: "xmark") }
/// ```
///
/// Its VoiceOver label is its title, with the button trait; a button with a label of its own, which may show no words,
/// is named by `name`, and drawn as web's icon-only button is: no padding at its sides, and at least as wide as it is
/// tall. A title or name that breaks Ouro HX's accessible-name rule (``OuroAccessibleName``) fails an assertion in a
/// debug build. `loading` shows a spinner in place of the label, keeps the width, disables the button and has
/// VoiceOver say `loadingLabel`. `haptic` plays a moment on every press.
public struct OuroButton<Label: View>: View {
    private let action: () -> Void
    private let label: Label
    /// What VoiceOver says and Voice Control listens for, given with a label of the button's own; nil when the label is
    /// the title's words.
    private let name: String?
    private let style: OuroButtonStyle
    private let role: ButtonRole?
    private let loading: Bool
    private let loadingLabel: String
    @Environment(\.isEnabled) private var outerEnabled
    private let haptic: OuroHapticMoment?
    @State private var presses = 0

    /// A button with any label, named `name`: what VoiceOver says and Voice Control listens for. A label may show no
    /// words, such as a symbol, so the name is required: a few words saying what it does ("Close" for ×). When the label
    /// shows words, the name starts with them, in their order, so a person using voice control can say what they see
    /// (WCAG 2.5.3). A name that breaks Ouro HX's accessible-name rule fails an assertion in a debug build.
    ///
    /// It is drawn as web draws an icon-only button: no padding at its sides, and at least as wide as it is tall at every
    /// size, shape and text size. A symbol sits in a square, or in a circle where the corners are half the height: a
    /// `pill`, or a theme whose controls are capsules, such as Cookbook. A label wider than the height keeps its own
    /// width. A small one is drawn 34 points square on a touch screen, and its target still reaches 44 points each way.
    /// For words, use ``init(_:tone:variant:size:shape:fullWidth:role:loading:loadingLabel:haptic:action:)``, which pads
    /// them.
    public init(
        name: String,
        tone: OuroTone = .primary,
        variant: OuroButtonVariant = .solid,
        size: OuroButtonSize = .md,
        shape: OuroButtonShape = .rounded,
        fullWidth: Bool = false,
        role: ButtonRole? = nil,
        loading: Bool = false,
        loadingLabel: String = "Loading",
        haptic: OuroHapticMoment? = nil,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Label
    ) {
        OuroAccessibleName.check(name, as: "OuroButton's name")
        var style = OuroButtonStyle(variant, tone: tone, size: size, shape: shape, fullWidth: fullWidth)
        style.iconOnly = true
        self.init(named: name, style: style, role: role,
                  loading: loading, loadingLabel: loadingLabel, haptic: haptic, action: action, label: label())
    }

    /// A button with any label and no name, which VoiceOver reads from the label's words, if it shows any.
    @available(*, deprecated, message: "A label may show no words, so name the button: OuroButton(name: \"Close\", action: close) { Image(systemName: \"xmark\") }, or OuroButton(\"Save\") { save() } for one with words.")
    public init(
        tone: OuroTone = .primary,
        variant: OuroButtonVariant = .solid,
        size: OuroButtonSize = .md,
        shape: OuroButtonShape = .rounded,
        fullWidth: Bool = false,
        role: ButtonRole? = nil,
        loading: Bool = false,
        loadingLabel: String = "Loading",
        haptic: OuroHapticMoment? = nil,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Label
    ) {
        self.init(named: nil, style: OuroButtonStyle(variant, tone: tone, size: size, shape: shape, fullWidth: fullWidth), role: role,
                  loading: loading, loadingLabel: loadingLabel, haptic: haptic, action: action, label: label())
    }

    private init(named name: String?, style: OuroButtonStyle, role: ButtonRole?, loading: Bool, loadingLabel: String,
                 haptic: OuroHapticMoment?, action: @escaping () -> Void, label: Label) {
        self.action = action
        self.label = label
        self.name = name
        self.style = style
        self.role = role
        self.loading = loading
        self.loadingLabel = loadingLabel
        self.haptic = haptic
    }

    public var body: some View {
        Button(role: role) {
            presses += 1
            action()
        } label: {
            label
                .opacity(loading ? 0 : 1)
                .overlay { if loading { BusySpinner() } }
        }
        .styled(style)
        .ouroKeyStop(style.shape == .pill ? .round : .control) {
            // Focus can still be here for a moment after the button turns busy: a second press mustn't act twice.
            guard !loading, outerEnabled else { return }
            presses += 1
            action()
        }
        .environment(\.ouroButtonOwnsLabel, true)
        // Busy, not unavailable, unless something around the button disabled it anyway.
        .environment(\.ouroButtonLoading, loading && outerEnabled)
        .disabled(loading)
        .modifier(OuroButtonName(name: name))
        .accessibilityValue(loading ? Text(loadingLabel) : Text(""))
        .sensoryFeedback(trigger: presses) { _, _ in haptic?.sensoryFeedback }
        .onChange(of: loading) { _, now in
            if now { OuroAnnounce.post(loadingLabel, priority: .default) }
        }
    }
}

extension OuroButton where Label == SwiftUI.Label<Text, Image> {
    /// A button with a title and an SF Symbol before it. The symbol is decorative; VoiceOver says the title, which
    /// fails an assertion in a debug build when it breaks Ouro HX's accessible-name rule.
    public init(
        _ title: String,
        systemImage: String,
        tone: OuroTone = .primary,
        variant: OuroButtonVariant = .solid,
        size: OuroButtonSize = .md,
        shape: OuroButtonShape = .rounded,
        fullWidth: Bool = false,
        role: ButtonRole? = nil,
        loading: Bool = false,
        loadingLabel: String = "Loading",
        haptic: OuroHapticMoment? = nil,
        action: @escaping () -> Void
    ) {
        OuroAccessibleName.check(title, as: "OuroButton's title")
        self.init(named: nil, style: OuroButtonStyle(variant, tone: tone, size: size, shape: shape, fullWidth: fullWidth), role: role,
                  loading: loading, loadingLabel: loadingLabel, haptic: haptic, action: action, label: SwiftUI.Label(title, systemImage: systemImage))
    }
}

extension OuroButton where Label == Text {
    /// A button with a title, which VoiceOver says and which fails an assertion in a debug build when it breaks Ouro HX's
    /// accessible-name rule. A button that shows only a symbol, such as − or ×, takes its name instead:
    /// ``init(name:tone:variant:size:shape:fullWidth:role:loading:loadingLabel:haptic:action:label:)``.
    public init(
        _ title: String,
        tone: OuroTone = .primary,
        variant: OuroButtonVariant = .solid,
        size: OuroButtonSize = .md,
        shape: OuroButtonShape = .rounded,
        fullWidth: Bool = false,
        role: ButtonRole? = nil,
        loading: Bool = false,
        loadingLabel: String = "Loading",
        haptic: OuroHapticMoment? = nil,
        action: @escaping () -> Void
    ) {
        OuroAccessibleName.check(title, as: "OuroButton's title")
        self.init(named: nil, style: OuroButtonStyle(variant, tone: tone, size: size, shape: shape, fullWidth: fullWidth), role: role,
                  loading: loading, loadingLabel: loadingLabel, haptic: haptic, action: action, label: Text(title))
    }
}

extension EnvironmentValues {
    /// Whether ``OuroButton``s here span the width they are offered, as if `fullWidth` were set. ``OuroEmptyState``
    /// sets it for its action at the accessibility text sizes.
    @Entry public var ouroButtonFillsWidth = false
}

/// The room a button's words have, which limits its corners once the words wrap: a corner of half the height is a capsule's
/// end around one line, and an oval that cuts through the first and last of three (#496).
struct WordsRoom {
    /// The room at each side of the words.
    var beside: CGFloat
    /// The tallest a button of one line is, in Ouro's own fonts: a label that sets its own font is judged by its height too.
    var oneLine: CGFloat

    func corner(_ radius: CGFloat, height: CGFloat) -> CGFloat {
        height <= oneLine ? radius : min(radius, OuroButtonMetrics.cornerClear(beside: beside, above: OuroButtonMetrics.verticalPadding))
    }
}

/// A capsule at the height it is drawn: ends of ``OuroButtonMetrics/pillRadius(height:)``, drawn as a squircle
/// (`.continuous`) like every Ouro corner.
struct PillShape: Shape {
    var words: WordsRoom?

    func path(in rect: CGRect) -> Path {
        let radius = OuroButtonMetrics.pillRadius(height: rect.height)
        return RoundedRectangle(cornerRadius: words?.corner(radius, height: rect.height) ?? radius, style: .continuous).path(in: rect)
    }
}

/// The spinner a busy button shows in its label's place, web's `button-spinner`: an arc on a faint ring, turning once
/// every 0.8 seconds, or pulsing in place under Reduce Motion. It takes the label's colour and size from the button's
/// style, so it reads on the fill as the words did; the system's spinner is grey on a Mac whatever its tint, and fades
/// as it turns.
private struct BusySpinner: View {
    @State private var turning = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric private var line: CGFloat = 2

    var body: some View {
        // The symbol is never seen: it makes the ring as big as an icon in the label's font.
        Image(systemName: "circle").hidden().overlay {
            ZStack {
                Circle().stroke(lineWidth: line).opacity(0.25)
                Circle().trim(from: 0, to: 0.25).stroke(style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .animation(reduceMotion ? nil : .linear(duration: 0.8).repeatForever(autoreverses: false)) {
                        $0.rotationEffect(.degrees(turning && !reduceMotion ? 360 : 0))
                    }
            }
            .padding(line / 2)
            .modifier(ReducedMotionPulse())
        }
        .onAppear { turning = true }
        .accessibilityHidden(true)
    }
}

/// A button's icon and words: 6 points apart, the icon a step smaller and centred on the words.
private struct ButtonLabel: LabelStyle {
    let iconFont: Font
    func makeBody(configuration: Configuration) -> some View {
        // On the first line's baseline, so a label wrapped at the accessibility sizes keeps its icon by its first word.
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            configuration.icon.font(iconFont)
            configuration.title
        }
    }
}

/// A control's squircle at the theme's control radius, clamped to half its height as CSS clamps a `border-radius`.
struct OuroControlShape: Shape {
    let theme: OuroTheme
    var words: WordsRoom?

    func path(in rect: CGRect) -> Path {
        let radius = CGFloat(OuroButtonMetrics.controlCorner(theme: theme, height: rect.height))
        return RoundedRectangle(cornerRadius: words?.corner(radius, height: rect.height) ?? radius, style: .continuous).path(in: rect)
    }
}
