import SwiftUI

/// The two colours everything in a filled row is drawn in, as what is drawn there sees them: what is behind it, and what
/// draws words on that. Core's `standard/hx/fills.md` is the rule.
struct OuroOnFill: Sendable {
    var surface: Color.Resolved
    var words: Color.Resolved
    /// The theme around the row, for what opens over the page.
    var page: OuroTheme

    /// Inside a surface, such as an outlined card or an icon's tile, the two swap.
    var swapped: OuroOnFill { OuroOnFill(surface: words, words: surface, page: page) }

    /// `page` with every colour one of the two, for what doesn't know about a fill: an app's own part, or a component that
    /// reads only the theme.
    var theme: OuroTheme {
        OuroTheme(name: page.name, light: page.light.on(self), dark: page.dark.on(self), radius: page.radius, extras: page.extras,
                  heading: page.heading, controlRadius: page.controlRadius)
    }
}

extension OuroFillColors {
    /// This fill's two colours, for a row on `page`.
    func pair(on page: OuroTheme) -> OuroOnFill {
        OuroOnFill(surface: OuroInk.r(Self.color(fill)), words: OuroInk.r(Self.color(words)), page: page)
    }
}

extension OuroColors {
    /// These colours on a fill. Popovers, avatars and charts keep their own.
    fileprivate func on(_ pair: OuroOnFill) -> OuroColors {
        let surface = Color(pair.surface), words = Color(pair.words)
        return OuroColors(
            background: surface, foreground: words,
            card: surface, cardForeground: words,
            popover: popover, popoverForeground: popoverForeground,
            primary: words, primaryForeground: surface,
            secondary: words, secondaryForeground: surface,
            muted: surface, mutedForeground: words,
            accent: surface, accentForeground: words,
            destructive: words, destructiveForeground: surface,
            border: words, input: words, ring: words,
            success: words, successForeground: surface,
            warning: words, warningForeground: surface,
            chart1: chart1, chart2: chart2, chart3: chart3, chart4: chart4, chart5: chart5,
            avatar1: avatar1, avatar2: avatar2, avatar3: avatar3, avatar4: avatar4, avatar5: avatar5, avatar6: avatar6, avatar7: avatar7, avatar8: avatar8,
            sidebar: surface, sidebarForeground: words,
            sidebarPrimary: words, sidebarPrimaryForeground: surface,
            sidebarAccent: surface, sidebarAccentForeground: words,
            sidebarBorder: words, sidebarRing: words
        )
    }
}

extension OuroHXStyle {
    /// A component's look where it is: on a fill, or nil on the page.
    init(theme: OuroTheme, scheme: ColorScheme, contrast: ColorSchemeContrast, onFill: OuroOnFill?) {
        self.init(theme: theme, scheme: scheme, contrast: contrast)
        self.onFill = onFill
    }
}

extension EnvironmentValues {
    /// The fill this is drawn on, or nil on the page.
    @Entry var ouroOnFill: OuroOnFill?
}

private struct OuroOnFillModifier: ViewModifier {
    let pair: OuroOnFill?

    @ViewBuilder func body(content: Content) -> some View {
        // A tint can't be set to the one around it, so this is a branch.
        if let pair {
            let theme = pair.theme
            content
                .environment(\.ouroOnFill, pair)
                .environment(\.ouroTheme, theme)
                .environment(\.ouroColors, theme.light)
                .environment(\.ouroRowFill, nil)
                .tint(Color(pair.words))
                .foregroundStyle(Color(pair.words))
        } else {
            content
        }
    }
}

/// Gives what opens over the page the page's own theme, whatever opened it.
private struct OuroOverPageModifier: ViewModifier {
    @Environment(\.ouroOnFill) private var onFill

    @ViewBuilder func body(content: Content) -> some View {
        if let onFill {
            content
                .foregroundStyle(Color.primary)
                .ouroTheme(onFill.page)
                .environment(\.ouroOnFill, nil)
        } else {
            content
        }
    }
}

/// What a control on a fill shows under a pointer, an edge inside it in its words' colour, and when it has the keyboard's
/// focus, a ring around it in the colour that draws words on what it is on. Nothing off a fill. It goes inside the control's label.
struct OuroOnFillMarks<Outline: Shape>: ViewModifier {
    let shape: Outline
    /// The control's words or symbol; nil off a fill.
    let edge: Color.Resolved?
    /// The fill the control is on.
    let onFill: OuroOnFill?
    @State private var hovering = false
    @Environment(\.isFocused) private var isFocused
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        let width = OuroChoiceMetrics.focusRingWidth, gap = OuroChoiceMetrics.focusRingOffset
        content
            .overlay {
                ZStack {
                    if let edge, hovering, isEnabled {
                        shape.stroke(Color(edge), lineWidth: width).padding(width / 2)
                    }
                    if let onFill, isFocused {
                        shape.stroke(Color(onFill.words), lineWidth: width).padding(-gap - width / 2)
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .onHover { hovering = onFill != nil && $0 }
    }
}

extension View {
    /// Draws this on a fill, or as it was with nil.
    func ouroOnFill(_ pair: OuroOnFill?) -> some View { modifier(OuroOnFillModifier(pair: pair)) }

    /// For what opens over the page: a sheet, a dialog.
    func ouroOverPage() -> some View { modifier(OuroOverPageModifier()) }
}
