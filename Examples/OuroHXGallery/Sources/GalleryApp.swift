@_spi(OuroMotionClock) import OuroHX
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Launch arguments pick what to show, so screenshots and UI tests need no taps: `-theme abyss -page pairs`,
/// `-page sheet -open 1` (opens the sheet, or sends the sample toasts), `-scheme dark`, `-banner 1` (``GalleryBanner``),
/// `-ideas asked -crowd lots -signal lost` (a pretend app with an idea board, ``IdeasScene``), `-settings 1` (switch theme, scheme, contrast and text size without a relaunch, ``GalleryLook``).
@main
struct GalleryApp: App {
    init() {
        GalleryBanner.start()
        // A UI test asks the gallery to quit before the next launch (`ComponentClaimTests.launch`).
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in exit(0) },
                                        "bot.ouro.hx.gallery.quit" as CFString, nil, .deliverImmediately)
    }

    var body: some Scene {
        WindowGroup {
            Group {
                #if os(iOS)
                if CrowdedBar.isOn { CrowdedBar() } else { screen }
                #else
                screen
                #endif
            }
            // `-reduceMotion 1` draws the gallery as Reduce Motion does, which a UI test can't turn on in Settings.
            .transformEnvironment(\._accessibilityReduceMotion) { if UserDefaults.standard.bool(forKey: "reduceMotion") { $0 = true } }
        }
    }

    @ViewBuilder private var screen: some View {
        if UserDefaults.standard.bool(forKey: "immersiveQuarters") {
            ImmersiveControlsQuarters()
        } else if let journey = GalleryJourney(named: UserDefaults.standard.string(forKey: "journey") ?? "") {
            GalleryJourneyScreen(journey: journey)
                .ouroTheme(GalleryLook.shared.theme)
                .preferredColorScheme(GalleryLook.shared.scheme)
        } else if let scene = IdeasSceneApp.named(.standard) {
            IdeasSceneApp(scene: scene)
                .ouroTheme(GalleryLook.shared.theme)
                .preferredColorScheme(GalleryLook.shared.scheme)
        } else if FoldPages.kind != nil {
            FoldPages()
        } else if FoldTyping.isOn {
            FoldTyping()
        } else {
            GalleryScreen(
                look: GalleryLook.shared,
                page: GalleryPage(named: UserDefaults.standard.string(forKey: "page") ?? "") ?? .colors
            )
        }
    }
}

/// The gallery's theme, colour scheme and Increase Contrast. `-theme` and `-scheme` set them at launch, and the theme
/// menu changes the theme. With `-settings 1`, a UI test posts a ``GallerySetting``'s Darwin notification to switch to
/// that setting without a relaunch, so it can read one launch of a page under every setting core lists.
@MainActor @Observable final class GalleryLook {
    static let shared = GalleryLook()
    var theme: OuroThemeName
    /// Nil follows the system.
    var scheme: ColorScheme?
    /// Launched with `-settings 1`: a UI test switches the setting, and each ``GallerySettingMarker`` shows it.
    let switching: Bool

    private init() {
        let defaults = UserDefaults.standard
        switching = defaults.bool(forKey: "settings")
        theme = OuroThemeName(rawValue: defaults.string(forKey: "theme") ?? "") ?? .pearl
        let launched: ColorScheme? = switch defaults.string(forKey: "scheme") {
        case "dark": .dark
        case "light": .light
        default: nil
        }
        // With `-settings 1` the scheme is the scene's (``apply(_:)``), from the first frame: a sheet presented while
        // the page prefers a scheme keeps it.
        scheme = switching ? nil : launched
        guard switching else { return }
        for setting in GallerySetting.all {
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque(),
                                            gallerySettingPosted, setting.notification as CFString, nil, .deliverImmediately)
        }
        #if os(iOS)
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque(),
                                        galleryTextSizePosted, "bot.ouro.hx.gallery.text-size" as CFString, nil, .deliverImmediately)
        #endif
    }

    /// Switches the whole gallery, sheets and toasts included, to `setting`.
    func apply(_ setting: GallerySetting) {
        theme = setting.theme
        #if os(iOS)
        // Dark Mode and Increase Contrast as the system sets them, for the whole scene, so a sheet follows them too:
        // `.preferredColorScheme` sets only "the nearest enclosing presentation, like a popover, a sheet, or a window"
        // (SwiftUI's documentation), and a sheet over the page is a presentation of its own. SwiftUI reads them as
        // `colorScheme` and `colorSchemeContrast`.
        scheme = nil
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.traitOverrides.userInterfaceStyle = setting.dark ? .dark : .light
            if setting.increasedContrast {
                scene.traitOverrides.accessibilityContrast = .high
            } else {
                scene.traitOverrides.remove(UITraitAccessibilityContrast.self)
            }
        }
        #else
        scheme = setting.dark ? .dark : .light
        #endif
    }
}

/// With `-settings 1`, the setting this view is drawn in, as it reads it from its environment (`pearl-dark-contrast`),
/// with the text size as its value (`large`, `accessibility5`), for a test to wait for after a switch: one in the page's header, and one in each surface the gallery
/// presents over the page, such as a sheet, which hides the header from accessibility. The test leaves it out of what
/// it reads, as it does all of the gallery's own chrome (identifiers starting `gallery.`). Without `-settings 1`, nothing.
struct GallerySettingMarker: View {
    @Environment(\.ouroTheme) private var theme
    @Environment(\.ouroColors) private var colors
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        if GalleryLook.shared.switching {
            Text(GallerySetting(theme: theme.name, dark: scheme == .dark, increasedContrast: contrast == .increased).name)
                .font(.caption)
                .foregroundStyle(colors.mutedForeground)
                .accessibilityIdentifier("gallery.drawn")
                .accessibilityValue(String(describing: textSize))
        }
    }
}

/// A ``GallerySetting``'s notification arrived. Not main-actor code: Darwin notifications may arrive on any thread, so
/// the callback hops to the main queue itself, as the clock's does.
private let gallerySettingPosted: CFNotificationCallback = { _, _, name, _, _ in
    guard let posted = name?.rawValue as String? else { return }
    DispatchQueue.main.async {
        MainActor.assumeIsolated {
            if let setting = GallerySetting.all.first(where: { $0.notification == posted }) { GalleryLook.shared.apply(setting) }
        }
    }
}

#if os(iOS)
/// With `-settings 1`, switches the scene between the default text size and the one it launched at.
private let galleryTextSizePosted: CFNotificationCallback = { _, _, _, _, _ in
    DispatchQueue.main.async {
        MainActor.assumeIsolated {
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                if scene.traitOverrides.contains(UITraitPreferredContentSizeCategory.self) {
                    scene.traitOverrides.remove(UITraitPreferredContentSizeCategory.self)
                } else {
                    scene.traitOverrides.preferredContentSizeCategory = .large
                }
            }
        }
    }
}
#endif

/// A page of the gallery: one of its own (colours, pairs, feel), or a component's, which registers itself
/// (``GalleryComponentPage``).
enum GalleryPage: Hashable, Identifiable {
    case colors, pairs, feel
    case component(String)

    /// Every page, in the menu's order: the gallery's own, then the components' by title.
    @MainActor static var all: [GalleryPage] { [.colors, .pairs, .feel] + GalleryComponentPage.all.map { .component($0.page) } }

    var id: String {
        switch self {
        case .colors: "colors"
        case .pairs: "pairs"
        case .feel: "feel"
        case .component(let page): page
        }
    }

    /// The page `-page <name>` opens, or nil.
    @MainActor init?(named name: String) {
        switch name.lowercased() {
        case "colors", "colours": self = .colors
        case "pairs": self = .pairs
        case "feel": self = .feel
        default:
            guard let page = GalleryComponentPage.named(name) else { return nil }
            self = .component(page.page)
        }
    }

    @MainActor var title: String {
        switch self {
        case .colors: "Colours"
        case .pairs: "Pairs"
        case .feel: "Feel"
        case .component(let page): GalleryComponentPage.named(page)?.title ?? page
        }
    }
}

struct GalleryScreen: View {
    let look: GalleryLook
    @State var page: GalleryPage
    @StateObject private var probe = FrameProbe()

    var body: some View {
        // As an app would: the fold reader around the pages, so a sheet held as a tabletop rests below the fold
        // (FoldPostureTests, on an iPhone Duo).
        OuroFoldReader { posture, _ in
            Group {
                if WebFoldPage.fit != nil {
                    WebFoldPage()
                } else {
                    ThemedPage(theme: look.theme, page: $page, pickTheme: { look.theme = $0 })
                        .modifier(FoldPane(posture: posture))
                }
            }
                .overlay { if FoldProbe.isOn { GeometryReader { FoldProbe(posture: posture, origin: $0.frame(in: .global).origin) } } }
        }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if FrameProbe.isOn { FrameProbeControls(probe: probe) }
            }
            .overlay(alignment: .bottomLeading) { if let clock = GalleryClock.shared { ClockCount(clock: clock) } }
            .ouroToaster()
            .ouroTheme(look.theme)
            .preferredColorScheme(look.scheme)
            .task {
                // With `-demo` too, the probe times the demo on its own: it starts a second after the page appears,
                // past launch's own first frames and half a second before the demo's first move, and shows its result
                // in the "probe" element for MotionTests (and prints it for the capture scripts).
                // Without a demo, `-probeSeconds` alone times a window for a test's own gesture, `-probeDelay` seconds
                // in. Either way nothing queries the app while it measures: an XCUITest query takes the main thread.
                let defaults = UserDefaults.standard
                guard FrameProbe.isOn, defaults.string(forKey: "demo") != nil || defaults.double(forKey: "probeSeconds") > 0 else { return }
                // With `-warm 1`, after the demo's unmeasured first play; with no demo there is nothing to wait for.
                while !DemoWarmup.done, defaults.string(forKey: "demo") != nil { try? await Task.sleep(for: .milliseconds(50)) }
                try? await Task.sleep(for: .seconds(defaults.object(forKey: "probeDelay") == nil ? 1 : defaults.double(forKey: "probeDelay")))
                probe.start()
                #if canImport(UIKit)
                if FrameProbe.startsAtTouch {
                    guard await probe.waitForTouch() else { return probe.giveUp() }
                }
                #endif
                try? await Task.sleep(for: .seconds(max(6, UserDefaults.standard.double(forKey: "probeSeconds"))))
                probe.stop()
                print("PROBE \(probe.summary) \(probe.hitchLog)")
            }
    }
}

private struct ThemedPage: View {
    let theme: OuroThemeName
    @Binding var page: GalleryPage
    let pickTheme: (OuroThemeName) -> Void
    @Environment(\.ouroColors) private var colors
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                // A menu Picker's own button draws about 34 points tall, under the 44 the gallery proves, so the page
                // picker is a Menu with a 44-point label.
                Menu {
                    Picker("Page", selection: $page) {
                        ForEach(GalleryPage.all) { Text($0.title).tag($0) }
                    }
                } label: {
                    Label(page.title, systemImage: "chevron.up.chevron.down")
                        .labelStyle(TrailingIconLabel())
                        .font(.body.weight(.semibold))
                        .foregroundStyle(colors.foreground)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Page, \(page.title)")
                .accessibilityIdentifier("gallery.page")
                switch page {
                case .colors: ColorGrid()
                case .pairs: PairList()
                case .feel: FeelPage()
                case .component(let name): GalleryComponentPage.named(name)?.content
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        // `-anchor bottom` opens a page scrolled to its end, so captures can show what sits below the fold.
        .defaultScrollAnchor(UserDefaults.standard.string(forKey: "anchor") == "bottom" ? .bottom : .top)
        .ouroKeepsScroll("gallery.\(page.id)")
        .background(colors.background.ignoresSafeArea())
        .foregroundStyle(colors.foreground)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Menu {
                ForEach(OuroThemeName.allCases, id: \.self) { name in
                    Button(name.rawValue.capitalized) { pickTheme(name) }
                }
            } label: {
                Text(theme.rawValue.capitalized)
                    .font(.largeTitle.bold())
                    .foregroundStyle(colors.foreground)
                    .frame(minHeight: 44)
            }
            .accessibilityIdentifier("gallery.theme")
            Text("\(scheme == .dark ? "Dark" : "Light")\(contrast == .increased ? ", increased contrast" : "") · ouro-ui-core")
                .font(.subheadline)
                .foregroundStyle(colors.mutedForeground)
                // The gallery's chrome, which names the setting: the same-tree test leaves it out.
                .accessibilityIdentifier("gallery.scheme")
            GallerySettingMarker()
        }
        .padding(.top, 8)
    }
}

/// Every colour token, as a chip with its name.
private struct ColorGrid: View {
    @Environment(\.ouroColors) private var colors
    @Environment(\.ouroTheme) private var theme

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
            ForEach(Tokens.all(colors), id: \.name) { token in
                VStack(spacing: 2) {
                    RoundedRectangle(cornerRadius: theme.radius(.sm), style: .continuous)
                        .fill(token.color)
                        .overlay(RoundedRectangle(cornerRadius: theme.radius(.sm), style: .continuous).strokeBorder(colors.border, lineWidth: 1))
                        .frame(height: 30)
                    Text(token.name)
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .foregroundStyle(colors.mutedForeground)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Text on its surface, with the WCAG ratio, plus the radius scale.
private struct PairList: View {
    @Environment(\.ouroColors) private var colors
    @Environment(\.ouroTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Tokens.pairs(colors), id: \.name) { pair in
                let ratio = OuroColor.contrastRatio(pair.text, pair.surface)
                HStack {
                    Text(pair.name).font(.callout.weight(.medium))
                    Spacer()
                    Text(String(format: "%.1f:1", ratio)).font(.callout.monospacedDigit())
                }
                .foregroundStyle(pair.text)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(pair.surface, in: .rect(cornerRadius: theme.radius(.md), style: .continuous))
            }
            Text("Radii").font(.headline).padding(.top, 8)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(OuroRadius.allCases, id: \.self) { step in
                    VStack(spacing: 3) {
                        UnevenRoundedRectangle(topLeadingRadius: theme.radius(step), style: .continuous)
                            .fill(colors.primary)
                            .frame(width: 38, height: 38)
                        Text(step.rawValue).font(.caption2.monospaced()).foregroundStyle(colors.mutedForeground)
                    }
                }
            }
        }
    }
}

/// Motion and haptics: tap things.
private struct FeelPage: View {
    @Environment(\.ouroColors) private var colors
    @Environment(\.ouroTheme) private var theme
    @State private var lit = false
    @State private var checked: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                lit.toggle()
            } label: {
                Text(lit ? "Boing, but politely" : "Press me")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .foregroundStyle(colors.primaryForeground)
                    .background(colors.primary, in: .rect(cornerRadius: theme.radius(.lg), style: .continuous))
            }
            .buttonStyle(.ouroPress)
            .ouroHaptic(.turned, trigger: lit)
            Circle()
                .fill(colors.accentForeground)
                .frame(width: 24, height: 24)
                .offset(x: lit ? 280 : 0)
                .ouroAnimation(.spring, value: lit)
            Text("Moments").font(.headline)
            ForEach(OuroHaptics.table, id: \.name) { moment in
                Button {
                    if checked.contains(moment.name) { checked.remove(moment.name) } else { checked.insert(moment.name) }
                    OuroHaptics.play(moment)
                } label: {
                    HStack {
                        Image(systemName: checked.contains(moment.name) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(colors.primary)
                        Text(moment.name)
                        Spacer()
                        Text(moment.feedback.label).font(.caption).foregroundStyle(colors.mutedForeground)
                    }
                }
                .buttonStyle(.ouroPress)
            }
        }
    }
}

enum Tokens {
    struct Token { let name: String; let color: Color }
    struct Pair { let name: String; let text: Color; let surface: Color }

    static func all(_ c: OuroColors) -> [Token] {
        Mirror(reflecting: c).children.compactMap { child in
            (child.value as? Color).map { Token(name: child.label ?? "?", color: $0) }
        }
    }

    static func pairs(_ c: OuroColors) -> [Pair] {
        [
            Pair(name: "foreground", text: c.foreground, surface: c.background),
            Pair(name: "mutedForeground", text: c.mutedForeground, surface: c.background),
            Pair(name: "cardForeground", text: c.cardForeground, surface: c.card),
            Pair(name: "primaryForeground", text: c.primaryForeground, surface: c.primary),
            Pair(name: "secondaryForeground", text: c.secondaryForeground, surface: c.secondary),
            Pair(name: "accentForeground", text: c.accentForeground, surface: c.accent),
            Pair(name: "destructiveForeground", text: c.destructiveForeground, surface: c.destructive),
            Pair(name: "successForeground", text: c.successForeground, surface: c.success),
            Pair(name: "warningForeground", text: c.warningForeground, surface: c.warning),
            Pair(name: "sidebarForeground", text: c.sidebarForeground, surface: c.sidebar),
            Pair(name: "sidebarPrimaryForeground", text: c.sidebarPrimaryForeground, surface: c.sidebarPrimary),
        ]
    }
}

/// Title first, then the icon, the way a menu Picker draws its current value.
struct TrailingIconLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.title
            configuration.icon.imageScale(.small)
        }
    }
}

/// `-clock 1`: OuroHX's motion and the demos run on a clock the UI test moves one tick at a time, by posting the Darwin
/// notification `name`, and the screen shows the count (`gallery.clock`). A Feel film then samples every tick, stamped
/// with the app's time, so a busy runner reaches the same verdicts as an idle one (#33). Each tick moves OuroHX's
/// ``OuroMotionClock`` and runs whatever the demo set for it in the same main-queue turn, so a change and the count
/// that shows it reach the screen together.
/// Not main-actor code: Darwin notifications may arrive on any thread, so the callback hops to the main queue itself.
private let galleryClockTicked: CFNotificationCallback = { _, _, _, _, _ in
    DispatchQueue.main.async { MainActor.assumeIsolated { GalleryClock.shared?.tick() } }
}

@MainActor @Observable final class GalleryClock {
    static let shared: GalleryClock? = UserDefaults.standard.bool(forKey: "clock") ? GalleryClock() : nil
    static let name = "bot.ouro.hx.gallery.tick"
    /// Seconds per tick.
    static let seconds = 0.05
    private(set) var ticks = 0
    /// Whether a demo has set its steps: the count shows only then, so the test's first tick never comes before them.
    private(set) var armed = false
    @ObservationIgnored private let motion = OuroMotionClock()
    @ObservationIgnored private var due: [(tick: Int, run: @MainActor () -> Void)] = []

    private init() {
        OuroMotion.clock = motion
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque(),
                                        galleryClockTicked, Self.name as CFString, nil, .deliverImmediately)
    }

    /// Runs `run` `seconds` of this clock from now.
    func after(_ seconds: Double, _ run: @escaping @MainActor () -> Void) {
        due.append((ticks + Int((seconds / Self.seconds).rounded()), run))
        armed = true
    }

    fileprivate func tick() {
        ticks += 1
        motion.advance(by: Self.seconds)
        let now = due.filter { $0.tick <= ticks }
        due.removeAll { $0.tick <= ticks }
        for item in now { item.run() }
    }
}

/// The clock's count, in a view of its own so a tick redraws only it, shown once a demo is armed.
private struct ClockCount: View {
    let clock: GalleryClock
    var body: some View {
        if clock.armed { Text(verbatim: String(clock.ticks)).font(.caption2).accessibilityIdentifier("gallery.clock") }
    }
}

/// `-foldProbe 1`: the posture the fold reader gives, as an element FoldPostureTests reads: "tabletop, fold 371 to
/// 419", the fold band in screen points.
struct FoldProbe: View {
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "foldProbe") }
    let posture: OuroFoldPosture
    /// Where the reader's space starts on screen, so the band is reported in the coordinates XCUITest's frames use.
    let origin: CGPoint

    var described: String {
        switch posture {
        case .single: "single"
        case .closed: "closed"
        case .tabletop(let split): "tabletop, fold \(Int(origin.y + split.fold.minY)) to \(Int(origin.y + split.fold.maxY))"
        case .book(let split): "book, fold \(Int(origin.x + split.fold.minX)) to \(Int(origin.x + split.fold.maxX))"
        }
    }

    var body: some View {
        Text(described).font(.caption2).opacity(0.01)
            .accessibilityIdentifier("fold.posture")
    }
}

/// `-foldPane 1`: the page in one pane, as an app places a component beside the fold: a book's leading page, or a
/// tabletop's lower half. Other postures keep the whole screen.
/// `-foldLayouts 1`: a layout each for shut (tabs), one page and a book (a split view), as an app has. `-foldFades 1` fades
/// from one to the next for a second.
/// `-swapLayouts 1`: tabs, and a navigation stack once Swap is pressed, for a device that doesn't fold (KeptPlaceTests).
/// `-swapStays 1` changes the layout around a page that stays on screen, as one that a resized window keeps does.
/// `-swapAfter 0.2` presses it that many seconds after launch, and `-swapAgain 0.05` once more that long after.
struct FoldPane: ViewModifier {
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "foldPane") }
    /// Posted in the same update as `-swapAfter`'s swap.
    static let swaps = Notification.Name("gallery.swaps")
    let posture: OuroFoldPosture
    @State private var swapped = false
    @State private var swaps = 0

    func body(content: Content) -> some View {
        if UserDefaults.standard.bool(forKey: "swapLayouts") {
            Group {
                if UserDefaults.standard.bool(forKey: "swapStays") { content } else if swapped { NavigationStack { content } } else { TabView { Tab("Page", systemImage: "book") { content } } }
            }
            .ouroKeepsState(layout: swapped)
            .onChange(of: swapped) { swaps += 1 }
            .task {
                guard UserDefaults.standard.object(forKey: "swapAfter") != nil else { return }
                try? await Task.sleep(for: .seconds(UserDefaults.standard.double(forKey: "swapAfter")))
                NotificationCenter.default.post(name: Self.swaps, object: nil)
                // `-swapAnimated 1` fades from one to the other for a second, so the old layout is slow to go.
                withAnimation(UserDefaults.standard.bool(forKey: "swapAnimated") ? .linear(duration: 1) : nil) { swapped = true }
                guard UserDefaults.standard.object(forKey: "swapAgain") != nil else { return }
                try? await Task.sleep(for: .seconds(UserDefaults.standard.double(forKey: "swapAgain")))
                swapped = false
            }
            .overlay(alignment: .topTrailing) {
                Button("Swap") { swapped.toggle() }.frame(minWidth: 44, minHeight: 44).padding(.trailing, 16).accessibilityIdentifier("gallery.swap").accessibilityValue("\(swaps)")
            }
        } else if UserDefaults.standard.bool(forKey: "foldLayouts") {
            Group {
                switch posture {
                case .closed: TabView { Tab("Page", systemImage: "book") { content }; Tab("Other", systemImage: "star") { Text("Other") } }
                case .book: NavigationSplitView { Text("Pages") } detail: { content }
                default: content
                }
            }
            .animation(UserDefaults.standard.bool(forKey: "foldFades") ? .linear(duration: 1) : nil, value: posture)
        } else if Self.isOn, let pane = posture.book?.first ?? posture.tabletop?.second {
            content
                .frame(width: pane.width, height: pane.height)
                .padding(.leading, pane.minX)
                .padding(.top, pane.minY)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            content
        }
    }
}
