public import SwiftUI

/// The states of an app's update, named as in web's UpdateSurface.
public enum OuroUpdateState: String, CaseIterable, Sendable {
    case notChecked, checking, current, updateAvailable, installing, readyToRelaunch, installed, unavailable, failed

    public var label: String {
        switch self {
        case .notChecked: "Not checked"
        case .checking: "Checking"
        case .current: "Current"
        case .updateAvailable: "Available"
        case .installing: "Installing"
        case .readyToRelaunch: "Ready"
        case .installed: "Installed"
        case .unavailable: "Unavailable"
        case .failed: "Failed"
        }
    }

    var tone: OuroTone {
        switch self {
        case .current, .installed: .success
        case .updateAvailable, .readyToRelaunch: .warning
        case .failed: .destructive
        default: .secondary
        }
    }

    /// The status sentence. Pass the preceding state when available to describe a failure accurately.
    public func statusLine(before: OuroUpdateState? = nil, appName: String, version: String? = nil) -> String {
        let version = version.filled
        return switch self {
        case .notChecked: "Updates have not been checked yet."
        case .checking: "Checking for updates…"
        case .current: "\(appName) is up to date."
        case .updateAvailable: version.map { "Update \($0) is available." } ?? "An update is available."
        case .installing: "Installing update…"
        case .readyToRelaunch: version.map { "Update \($0) is downloaded and ready to install." } ?? "The update is downloaded and ready to install."
        case .installed: version.map { "Updated to \($0) on this launch." } ?? "Updated on this launch."
        case .unavailable: "Updates are unavailable."
        case .failed:
            if before == .checking {
                "Couldn't check for updates."
            } else if before == .installing || before == .readyToRelaunch {
                version.map { "Update \($0) failed." } ?? "The update failed."
            } else {
                "The update check or install failed."
            }
        }
    }

    /// State changes are news; the initial state, unchanged state and installed confirmation are not.
    public func announcement(from old: OuroUpdateState, appName: String, version: String? = nil) -> String? {
        guard old != self, self != .installed else { return nil }
        return statusLine(before: old, appName: appName, version: version)
    }
}

/// How ``OuroUpdateSurface`` shows: `inline` in About or settings, or `prominent`, a notice in the page.
public enum OuroUpdatePresentation: Sendable { case inline, prominent }

/// What is new in the version on offer. The app supplies the words.
public struct OuroUpdateWhatsNew: Sendable, Equatable {
    public var version: String?
    public var text: String

    public init(version: String? = nil, text: String) {
        self.version = version
        self.text = text
    }
}

/// What can be done about an update, named as web names it. A person and an agent have the same four.
public enum OuroUpdateAction: String, CaseIterable, Sendable {
    case check, download, relaunch, goBack

    /// The actions a state offers, by the rule the buttons follow. `goBack` needs an earlier version to go to.
    public static func allowed(in state: OuroUpdateState, hasBack: Bool = false) -> [OuroUpdateAction] {
        var out: [OuroUpdateAction] = []
        switch state {
        case .notChecked, .current, .installed, .failed: out.append(.check)
        case .updateAvailable: out.append(.download)
        case .readyToRelaunch: out.append(.relaunch)
        case .checking, .installing, .unavailable: break
        }
        if hasBack && state != .installing { out.append(.goBack) }
        return out
    }
}

/// The update as data, for an agent, and the actions the state allows. The surface shows one of `warning`, `message` and
/// `detail` under its line: pass the one it shows as `message`, so an agent reads it too.
public struct OuroUpdateSnapshot: Sendable, Equatable {
    public let state: OuroUpdateState
    public let current: String?
    public let version: String?
    /// How far `installing` has got, from 0 to 1; nil while unknown and in every other state.
    public let progress: Double?
    public let message: String?
    public let whatsNew: OuroUpdateWhatsNew?
    /// The earlier version that `goBack` returns to.
    public let back: String?

    public var label: String { state.label }
    public var actions: [OuroUpdateAction] { OuroUpdateAction.allowed(in: state, hasBack: back != nil) }

    public init(
        state: OuroUpdateState, current: String? = nil, version: String? = nil, progress: Double? = nil,
        message: String? = nil, whatsNew: OuroUpdateWhatsNew? = nil, back: String? = nil
    ) {
        self.state = state
        self.current = current.filled
        self.version = version.filled
        self.progress = state == .installing ? OuroLoadingMetrics.fraction(progress, min: 0, max: 1) : nil
        self.message = message.filled
        self.whatsNew = whatsNew.filled
        self.back = back.filled
    }
}

extension String? {
    /// Nil for an empty string, which says nothing.
    fileprivate var filled: String? { self?.isEmpty == false ? self : nil }
}

extension OuroUpdateWhatsNew? {
    fileprivate var filled: OuroUpdateWhatsNew? {
        flatMap { $0.text.isEmpty ? nil : OuroUpdateWhatsNew(version: $0.version.filled, text: $0.text) }
    }
}

/// An agent's way to read an update and act on it. Make it from the app's current state for each read or action.
///
/// Relaunching and going back restart the app, so have the app's commands for them say what will close.
@MainActor public struct OuroUpdateAgent {
    public let update: OuroUpdateSnapshot
    private let handlers: [OuroUpdateAction: () -> Void]

    public init(
        update: OuroUpdateSnapshot, onCheck: (() -> Void)? = nil, onDownload: (() -> Void)? = nil,
        onRelaunch: (() -> Void)? = nil, onGoBack: (() -> Void)? = nil
    ) {
        self.update = update
        var handlers: [OuroUpdateAction: () -> Void] = [:]
        handlers[.check] = onCheck
        handlers[.download] = onDownload
        handlers[.relaunch] = onRelaunch
        handlers[.goBack] = onGoBack
        self.handlers = handlers
    }

    /// What can be done now: allowed by the state, and supplied by the app.
    public var actions: [OuroUpdateAction] { update.actions.filter { handlers[$0] != nil } }

    /// Runs an action the app supplied and the state allows. Otherwise returns false, and the app isn't called.
    @discardableResult public func perform(_ action: OuroUpdateAction) -> Bool {
        guard actions.contains(action), let run = handlers[action] else { return false }
        run()
        return true
    }
}

/// The words on ``OuroUpdateSurface``'s buttons, for an app that translates them.
public struct OuroUpdateLabels: Sendable, Equatable {
    public var check: String
    public var retry: String
    public var download: String
    public var relaunch: String
    public var goBack: String
    public var releaseNotes: String

    public init(
        check: String = "Check for updates",
        retry: String = "Try again",
        download: String = "Download update",
        relaunch: String = "Relaunch to update",
        goBack: String = "Go back",
        releaseNotes: String = "View release notes"
    ) {
        self.check = check
        self.retry = retry
        self.download = download
        self.relaunch = relaunch
        self.goBack = goBack
        self.releaseNotes = releaseNotes
    }
}

/// Core's numbers for an update's notice.
enum OuroUpdateSurfaceMetrics {
    static let gap: CGFloat = 12
    static let noticePaddingX: CGFloat = 16
    static let noticePaddingY: CGFloat = 12
    static let noticeRowGap: CGFloat = 8
    /// How much of the state's colour is in the notice's dot and line; the rest is the text colour.
    static let noticeTone = 0.8
    static let wash = 0.08
}

/// The resolved colours of an update: its words on the page inline, or on a raised card when prominent, where the dot
/// and the line take the state's colour and the card is washed with it when there is something to do. Every one reads
/// at 5:1 on what is behind it (7:1 under increased contrast).
public struct OuroUpdateSurfacePalette: Sendable {
    public let surface: Color.Resolved
    public let edge: Color.Resolved
    /// The line, and the notice's dot.
    public let line: Color.Resolved
    public let quiet: Color.Resolved
    public let warning: Color.Resolved

    public init(state: OuroUpdateState, prominent: Bool, style: OuroHXStyle) {
        let c = style.colors
        let card = OuroInk.r(c.card)
        let toneColour = OuroInk.r(state.tone.fill(c).fill)
        let washed = state == .updateAvailable || state == .readyToRelaunch || state == .failed
        surface = !prominent ? OuroInk.r(c.background) : washed ? OuroInk.tint(toneColour, over: card, OuroUpdateSurfaceMetrics.wash) : card
        let foreground = OuroInk.r(prominent ? c.cardForeground : c.foreground)
        let words = prominent && state.tone != .secondary ? OuroInk.tint(toneColour, over: foreground, OuroUpdateSurfaceMetrics.noticeTone) : foreground
        line = OuroInk.readable(words, on: surface, style)
        quiet = OuroInk.readable(OuroInk.tint(foreground, over: OuroInk.r(c.mutedForeground), 0.2), on: surface, style)
        warning = OuroInk.readable(OuroInk.tint(foreground, over: OuroInk.r(c.warning), 0.25), on: surface, style)
        let border = OuroInk.r(c.border)
        edge = style.contrast == .increased ? OuroColor.push(border, against: surface, to: OuroColor.increasedLineContrast) : border
    }
}

/// Where an app's update is, and what the person can do about it, web's `UpdateSurface`. The app owns the updater.
///
/// ```swift
/// OuroUpdateSurface(.updateAvailable, appName: "Cookbook", current: "1.3", version: "1.4",
///                   onCheck: updater.check, onDownload: updater.download)
/// ```
///
/// Inline, it is a row for About or settings: a badge names the state, one line says it, and the versions, what's new
/// and the buttons follow. `.prominent` is a notice in the page with the line, its detail and the one action to take;
/// an installed update is always inline. Text that is empty counts as left out. A button shows only when the state allows
/// it and the app passes its callback, so leave `onRelaunch` out where the app can't restart itself.
///
/// While checking, Check for updates keeps its place and its focus, does nothing, and says why. When a change takes away
/// the button that has focus, the keyboard's focus goes to the first button that can be pressed, or to the line when
/// there is none, and VoiceOver goes to the line, which reads the news.
///
/// VoiceOver hears a change of state, but not `installed`: the app says that itself after a relaunch, in a toast.
/// Keep the surface out of a sheet, and never cover the app with it or ask for it to be acknowledged.
public struct OuroUpdateSurface: View {
    let state: OuroUpdateState
    let appName: String
    let current: String?
    let version: String?
    let channel: String?
    let progress: Double?
    let message: String?
    let detail: String?
    let warning: String?
    let checkedAt: String?
    let whatsNew: OuroUpdateWhatsNew?
    let back: String?
    let presentation: OuroUpdatePresentation
    let labels: OuroUpdateLabels
    let onCheck: (() -> Void)?
    let onDownload: (() -> Void)?
    let onRelaunch: (() -> Void)?
    let onGoBack: (() -> Void)?
    let onOpenRelease: (() -> Void)?
    /// Off only in snapshot tests: `ImageRenderer` draws nothing inside a view with `accessibilityFocused`.
    var tracksFocus = true
    @State private var before: OuroUpdateState?
    /// Where the keyboard's focus and VoiceOver's are, and where each was when a change took its place away.
    @FocusState private var keyboard: Part?
    @State private var keyboardHeld: Part?
    @AccessibilityFocusState private var voice: Part?
    @State private var voiceHeld: Part?
    /// Whether the surface itself can take the keyboard's focus, because no button was left to.
    @State private var takesFocus = false
    /// The dot grows with the line.
    @ScaledMetric(relativeTo: .subheadline) private var dotSide: CGFloat = 8
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.ouroRowFill) private var rowFill

    private enum Part: Hashable { case surface, line, primary, goBack, release }

    private struct Held: ViewModifier {
        let keyboard: FocusState<Part?>.Binding
        let voice: AccessibilityFocusState<Part?>.Binding
        let part: Part
        let on: Bool
        func body(content: Content) -> some View {
            if on { content.focused(keyboard, equals: part).accessibilityFocused(voice, equals: part) } else { content }
        }
    }

    private struct VoiceHeld: ViewModifier {
        let voice: AccessibilityFocusState<Part?>.Binding
        let part: Part
        let on: Bool
        func body(content: Content) -> some View {
            if on { content.accessibilityFocused(voice, equals: part) } else { content }
        }
    }

    private struct Shown: Equatable {
        let state: OuroUpdateState
        let parts: [Part]
    }

    /// `version` is the one on offer or just installed, `progress` a fraction from 0 to 1 (nil while unknown), and
    /// `checkedAt` already written for the reader ("Checked 9:41 AM"). Of the three lines about the state, `warning`
    /// wins over `message`, and `message` over `detail`.
    public init(
        _ state: OuroUpdateState, appName: String, current: String? = nil, version: String? = nil,
        channel: String? = nil, progress: Double? = nil, message: String? = nil, detail: String? = nil,
        warning: String? = nil, checkedAt: String? = nil, whatsNew: OuroUpdateWhatsNew? = nil, back: String? = nil,
        presentation: OuroUpdatePresentation = .inline, labels: OuroUpdateLabels = OuroUpdateLabels(),
        onCheck: (() -> Void)? = nil, onDownload: (() -> Void)? = nil, onRelaunch: (() -> Void)? = nil,
        onGoBack: (() -> Void)? = nil, onOpenRelease: (() -> Void)? = nil
    ) {
        if onCheck != nil {
            OuroAccessibleName.check(labels.check, as: "OuroUpdateSurface's check label")
            OuroAccessibleName.check(labels.retry, as: "OuroUpdateSurface's retry label")
        }
        if onDownload != nil { OuroAccessibleName.check(labels.download, as: "OuroUpdateSurface's download label") }
        if onRelaunch != nil { OuroAccessibleName.check(labels.relaunch, as: "OuroUpdateSurface's relaunch label") }
        if onGoBack != nil, let back = back.filled { OuroAccessibleName.check("\(labels.goBack) to \(back)", as: "OuroUpdateSurface's go back label") }
        if onOpenRelease != nil { OuroAccessibleName.check(labels.releaseNotes, as: "OuroUpdateSurface's release notes label") }
        self.state = state
        self.appName = appName
        self.current = current.filled
        self.version = version.filled
        self.channel = channel.filled
        self.progress = progress
        self.message = message.filled
        self.detail = detail.filled
        self.warning = warning.filled
        self.checkedAt = checkedAt.filled
        self.whatsNew = whatsNew.filled
        self.back = back.filled
        self.presentation = presentation
        self.labels = labels
        self.onCheck = onCheck
        self.onDownload = onDownload
        self.onRelaunch = onRelaunch
        self.onGoBack = onGoBack
        self.onOpenRelease = onOpenRelease
    }

    private var prominent: Bool { presentation == .prominent && state != .installed }

    private struct Primary {
        let title: String
        var variant = OuroButtonVariant.solid
        let action: () -> Void
    }

    /// The state's one main action, drawn as one button whatever the state and the layout, so a person on it stays on it.
    private var primary: Primary? {
        switch state {
        case .notChecked, .checking, .current, .installed: onCheck.map { Primary(title: labels.check, variant: .outline, action: $0) }
        case .failed: onCheck.map { Primary(title: labels.retry, action: $0) }
        case .updateAvailable: onDownload.map { Primary(title: labels.download, action: $0) }
        case .readyToRelaunch: onRelaunch.map { Primary(title: labels.relaunch, action: $0) }
        case .installing, .unavailable: nil
        }
    }

    private var goesBack: Bool { !prominent && onGoBack != nil && back != nil && state != .installing }

    /// What can hold focus now, in reading order.
    private var parts: [Part] {
        var parts: [Part] = [.surface, .line]
        if primary != nil { parts.append(.primary) }
        if goesBack { parts.append(.goBack) }
        if onOpenRelease != nil && !prominent { parts.append(.release) }
        return parts
    }

    private var facts: [(name: String, value: String)] {
        var facts: [(name: String, value: String)] = []
        if let current { facts.append((name: "Current", value: current)) }
        if let version, state != .current, state != .notChecked { facts.append((name: "Latest", value: version)) }
        if let channel { facts.append((name: "Channel", value: channel)) }
        return facts
    }

    public var body: some View {
        let palette = OuroUpdateSurfacePalette(state: state, prominent: prominent, style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        let shape = RoundedRectangle(cornerRadius: OuroBannerMetrics.cornerRadius, style: .continuous)
        // One layout for both presentations: an installed notice turns inline, and its button must not be a new one.
        OuroUpdateLayout(prominent: prominent, stacked: typeSize.isAccessibilitySize) {
            if prominent {
                Circle().fill(Color(palette.line)).frame(width: dotSide, height: dotSide)
                    .accessibilityHidden(true)
                    .layoutValue(key: OuroUpdateLayout.Role.self, value: .mark)
            } else {
                OuroBadge(state.label, tone: state.tone, variant: .soft)
                    .layoutValue(key: OuroUpdateLayout.Role.self, value: .mark)
            }
            line
            detailText(palette)
            if !prominent {
                bar
                about(palette)
            }
            buttons
            if prominent { bar }
        }
        .environment(\.ouroRowFill, prominent ? palette.surface : rowFill)
        .font(.subheadline)
        .foregroundStyle(Color(palette.line))
        .multilineTextAlignment(.leading)
        .padding(.horizontal, prominent ? OuroUpdateSurfaceMetrics.noticePaddingX : 0)
        .padding(.vertical, prominent ? OuroUpdateSurfaceMetrics.noticePaddingY : 0)
        .background {
            if prominent {
                shape.fill(Color(palette.surface))
                    .overlay { shape.strokeBorder(Color(palette.edge), lineWidth: contrast == .increased ? 2 : 1) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Update status")
        .onChange(of: keyboard) { old, new in
            // Focus that left by itself is let go; focus whose button went is still held, for the change below.
            if new != nil || old.map(parts.contains) == true { keyboardHeld = new }
            if old == .surface, new != .surface { takesFocus = false }
        }
        .onChange(of: voice) { old, new in
            if new != nil || old.map(parts.contains) == true { voiceHeld = new }
        }
        .onChange(of: Shown(state: state, parts: parts)) { old, new in changed(from: old.state) }
    }

    /// Keeps focus in the surface and says the new state. Focus the surface doesn't hold is never taken.
    private func changed(from old: OuroUpdateState) {
        let parts = parts
        let next = parts.first { ($0 == .primary && state != .checking) || $0 == .goBack || $0 == .release }
        if let held = keyboard ?? keyboardHeld, !parts.contains(held) {
            keyboardHeld = nil
            // After this update, which is still taking the focused button away.
            if let next { Task { keyboard = next } } else { takesFocus = true }
        }
        var readsLine = false
        if let held = voice ?? voiceHeld, !parts.contains(held) {
            voiceHeld = nil
            readsLine = true
            Task { voice = .line }
        }
        guard old != state else { return }
        before = old
        // VoiceOver reads the line when it lands on it, so announcing it too would say it twice.
        if !readsLine, let words = state.announcement(from: old, appName: appName, version: version) {
            OuroAnnounce.post(words, priority: .default)
        }
    }

    private var line: some View {
        Text(state.statusLine(before: before, appName: appName, version: version))
            .fontWeight(.medium)
            .fixedSize(horizontal: false, vertical: true)
            .background {
                // Behind the line, so the next Tab goes to the surface's own first button. Always there, because focus
                // has already gone to the page's next control by the time a view added for it is drawn.
                Color.clear
                    .contentShape(Rectangle())
                    .focusable(takesFocus)
                    .focused($keyboard, equals: .surface)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
                    .task(id: takesFocus) { if takesFocus { keyboard = .surface } }
            }
            .modifier(VoiceHeld(voice: $voice, part: .line, on: tracksFocus))
            .layoutValue(key: OuroUpdateLayout.Role.self, value: .line)
    }

    @ViewBuilder private func detailText(_ palette: OuroUpdateSurfacePalette) -> some View {
        if let words = warning ?? message ?? detail {
            Text(words)
                .foregroundStyle(Color(warning == nil ? palette.quiet : palette.warning))
                .fixedSize(horizontal: false, vertical: true)
                .layoutValue(key: OuroUpdateLayout.Role.self, value: .detail)
        }
    }

    @ViewBuilder private var bar: some View {
        if state == .checking || state == .installing {
            let words = state == .checking ? "Checking for updates" : "Installing update"
            OuroProgress(words, value: state == .installing ? progress : nil, max: 1, hideLabel: true, indeterminateText: words)
        }
    }

    /// The versions, the last check and what's new.
    @ViewBuilder private func about(_ palette: OuroUpdateSurfacePalette) -> some View {
        if !facts.isEmpty {
            OuroUpdateFlow(spacing: 20, lineSpacing: 4) {
                ForEach(facts, id: \.name) { fact in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(fact.name).foregroundStyle(Color(palette.quiet))
                        Text(fact.value).fontWeight(.medium).monospacedDigit()
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("\(fact.name), \(fact.value)"))
                    .accessibilityAddTraits(.isStaticText)
                }
            }
            .font(.caption)
        }
        if let checkedAt {
            Text(checkedAt).font(.caption).foregroundStyle(Color(palette.quiet)).fixedSize(horizontal: false, vertical: true)
        }
        if let whatsNew, state == .updateAvailable || state == .readyToRelaunch || state == .installed {
            VStack(alignment: .leading, spacing: OuroUpdateSurfaceMetrics.gap) {
                OuroSeparator()
                VStack(alignment: .leading, spacing: 4) {
                    Text(whatsNew.version.map { "What's new in \($0)" } ?? "What's new").fontWeight(.medium)
                    Text(whatsNew.text).foregroundStyle(Color(palette.quiet))
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var buttons: some View {
        if let primary {
            let reason = state == .checking ? state.statusLine(appName: appName) : ""
            // Not `.disabled`, which would take it out of the tab order and drop its focus.
            OuroButton(primary.title, variant: primary.variant, size: .sm) {
                if state != .checking { primary.action() }
            }
            .environment(\.ouroButtonUnavailable, state == .checking)
            .help(reason)
            .accessibilityValue(Text(state == .checking ? "Unavailable" : ""))
            .accessibilityHint(Text(reason))
            .modifier(Held(keyboard: $keyboard, voice: $voice, part: .primary, on: tracksFocus))
            .layoutValue(key: OuroUpdateLayout.Role.self, value: .button)
        }
        if goesBack, let onGoBack, let back {
            OuroButton("\(labels.goBack) to \(back)", variant: .outline, size: .sm, action: onGoBack)
                .modifier(Held(keyboard: $keyboard, voice: $voice, part: .goBack, on: tracksFocus))
                .layoutValue(key: OuroUpdateLayout.Role.self, value: .button)
        }
        if !prominent, let onOpenRelease {
            OuroButton(labels.releaseNotes, variant: .outline, size: .sm, action: onOpenRelease)
                .modifier(Held(keyboard: $keyboard, voice: $voice, part: .release, on: tracksFocus))
                .layoutValue(key: OuroUpdateLayout.Role.self, value: .button)
        }
    }
}

/// Places an update's parts for both presentations. Inline, they stack, with the badge beside the line and the buttons in
/// rows. A notice puts its dot, line, detail and button in one row where they fit, then the detail under the line, then
/// the button under both. `stacked`, for the accessibility text sizes, gives the badge or dot a row of its own, so the
/// words get the whole width.
private struct OuroUpdateLayout: Layout {
    enum Part { case mark, line, detail, button, block }
    struct Role: LayoutValueKey { static let defaultValue = Part.block }

    var prominent: Bool
    var stacked: Bool

    private struct Place {
        var origin = CGPoint.zero
        var width: CGFloat?
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = room(proposal.width, subviews)
        return CGSize(width: width, height: arrange(width: width, subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, place) in zip(subviews, arrange(width: bounds.width, subviews).places) {
            subview.place(at: CGPoint(x: bounds.minX + place.origin.x, y: bounds.minY + place.origin.y),
                          proposal: ProposedViewSize(width: place.width, height: nil))
        }
    }

    /// The width it is given, or room for every part in one row when nothing bounds it.
    private func room(_ width: CGFloat?, _ subviews: Subviews) -> CGFloat {
        if let width, width.isFinite { return max(0, width) }
        return subviews.map { $0.sizeThatFits(.unspecified).width + OuroUpdateSurfaceMetrics.gap }.reduce(0, +)
    }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> (places: [Place], height: CGFloat) {
        var places = Array(repeating: Place(), count: subviews.count)
        func all(_ part: Part) -> [Int] { subviews.indices.filter { subviews[$0][Role.self] == part } }
        func size(_ index: Int, _ width: CGFloat? = nil) -> CGSize { subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil)) }
        guard let mark = all(.mark).first, let line = all(.line).first else { return (places, 0) }
        let detail = all(.detail).first, buttons = all(.button)
        let gap = prominent ? OuroUpdateSurfaceMetrics.noticeRowGap : OuroUpdateSurfaceMetrics.gap
        var y: CGFloat = 0
        /// Puts a part on a row of its own, `gap` under what is above it.
        func stack(_ index: Int, x: CGFloat = 0, gap: CGFloat) {
            if y > 0 { y += gap }
            places[index] = Place(origin: CGPoint(x: x, y: y), width: width - x)
            y += size(index, width - x).height
        }

        if stacked {
            stack(mark, gap: 0)
            stack(line, gap: 8)
            if let detail { stack(detail, gap: prominent ? 4 : gap) }
        } else if prominent {
            let markSize = size(mark), oneLine = size(line)
            let start = markSize.width + gap
            let button = buttons.first.map { size($0) }
            let trailing = button.map { $0.width + gap } ?? 0
            let beside = detail.map { gap + size($0).width } ?? 0
            let fits = width + 0.5 - start - oneLine.width - trailing
            let inRow = button != nil && beside <= fits
            let buttonBeside = inRow || (button != nil && fits >= 0)
            // Never narrower than the line it was judged to hold, or the half point would wrap it.
            let words = max(buttonBeside ? oneLine.width : 0, width - start - (buttonBeside ? trailing : 0))
            let lineHeight = size(line, words).height
            let detailHeight = detail.map { size($0, words).height } ?? 0
            let column = inRow || detail == nil ? max(lineHeight, inRow ? detailHeight : 0) : lineHeight + 4 + detailHeight
            let row = max(column, buttonBeside ? button?.height ?? 0 : 0)
            let top = (row - column) / 2
            places[mark] = Place(origin: CGPoint(x: 0, y: top + (oneLine.height - markSize.height) / 2), width: nil)
            places[line] = Place(origin: CGPoint(x: start, y: top), width: inRow ? nil : words)
            if let detail {
                places[detail] = inRow
                    ? Place(origin: CGPoint(x: start + oneLine.width + gap, y: top), width: nil)
                    : Place(origin: CGPoint(x: start, y: top + lineHeight + 4), width: words)
            }
            y = row
            if let first = buttons.first, let button {
                if buttonBeside {
                    places[first] = Place(origin: CGPoint(x: width - button.width, y: (row - button.height) / 2), width: nil)
                } else {
                    stack(first, x: start, gap: gap)
                }
            }
        } else {
            let badge = subviews[mark].dimensions(in: .unspecified)
            let start = badge.width + gap
            let words = subviews[line].dimensions(in: ProposedViewSize(width: max(0, width - start), height: nil))
            let baseline = max(badge[.firstTextBaseline], words[.firstTextBaseline])
            places[mark] = Place(origin: CGPoint(x: 0, y: baseline - badge[.firstTextBaseline]), width: nil)
            places[line] = Place(origin: CGPoint(x: start, y: baseline - words[.firstTextBaseline]), width: max(0, width - start))
            y = max(places[mark].origin.y + badge.height, places[line].origin.y + words.height)
            if let detail { stack(detail, gap: gap) }
        }

        if prominent {
            if stacked, let first = buttons.first { stack(first, gap: gap) }
            for block in all(.block) { stack(block, gap: gap) }
        } else {
            for block in all(.block) { stack(block, gap: gap) }
            if !buttons.isEmpty {
                let flow = OuroUpdateFlow.arrange(buttons.map { size($0) }, width: width, spacing: 8, lineSpacing: 8) { size(buttons[$0], width) }
                y += gap
                for (index, frame) in zip(buttons, flow.frames) {
                    places[index] = Place(origin: CGPoint(x: frame.minX, y: y + frame.minY), width: frame.width)
                }
                y += flow.size.height
            }
        }
        return (places, y)
    }
}

/// Lays its views in a row and starts another when one doesn't fit; one wider than the row wraps inside it.
struct OuroUpdateFlow: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, arrange(width: bounds.width, subviews).frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        Self.arrange(subviews.map { $0.sizeThatFits(.unspecified) }, width: width, spacing: spacing, lineSpacing: lineSpacing) {
            subviews[$0].sizeThatFits(ProposedViewSize(width: width, height: nil))
        }
    }

    /// Frames for views of `sizes` in rows `width` wide. `wrapped` is a view's size when it is given only the row's width.
    static func arrange(_ sizes: [CGSize], width: CGFloat, spacing: CGFloat, lineSpacing: CGFloat, wrapped: (Int) -> CGSize) -> (size: CGSize, frames: [CGRect]) {
        // SwiftUI rounds the size this asks for to the screen's pixels, so the row it is then given can be up to half a
        // point narrower than what fitted in it.
        let room = width + 0.5
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for (index, own) in sizes.enumerated() {
            let size = own.width > room ? wrapped(index) : own
            if x > 0 && x + size.width > room {
                x = 0
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return (CGSize(width: widest, height: y + rowHeight), frames)
    }
}
