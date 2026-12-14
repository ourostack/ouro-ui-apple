import OuroHX

/// One of the settings ouro-ui-core's same-tree rule reads each page under (`SAME_TREE_SETTINGS` in core's
/// `src/same-tree.mts`): a theme, light or dark, and Increase Contrast on or off, named as core names it, such as
/// `abyss-dark` or `pearl-light-contrast`. Launched with `-settings 1`, the gallery switches to one without a relaunch
/// when a UI test posts its ``notification``, and `testEveryPageReadsTheSameTreeInEveryTheme` reads each page under all.
struct GallerySetting: Hashable, Sendable {
    let theme: OuroThemeName
    let dark: Bool
    let increasedContrast: Bool

    /// Core's name for it: the theme, `light` or `dark`, and `-contrast` when Increase Contrast is on.
    var name: String { "\(theme.rawValue)-\(dark ? "dark" : "light")\(increasedContrast ? "-contrast" : "")" }

    /// The Darwin notification that switches the gallery to this setting.
    var notification: String { "bot.ouro.hx.gallery.setting.\(name)" }

    /// Core's settings in core's order: every theme in light and in dark, then Pearl in light and in dark with Increase
    /// Contrast on. The UI test checks this is core's `SAME_TREE_SETTINGS` (`OuroSameTree.settings`).
    static let all: [GallerySetting] = OuroThemeName.allCases.flatMap { theme in
        [false, true].map { GallerySetting(theme: theme, dark: $0, increasedContrast: false) }
    } + [false, true].map { GallerySetting(theme: .pearl, dark: $0, increasedContrast: true) }
}
