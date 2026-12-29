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
        switch self {
        case .notChecked: "Updates have not been checked yet."
        case .checking: "Checking for updates…"
        case .current: "\(appName) is up to date."
        case .updateAvailable: version.map { "Update \($0) is available." } ?? "An update is available."
        case .installing: "Installing update…"
        case .readyToRelaunch: version.map { "Update \($0) is downloaded and ready to install." } ?? "The update is downloaded and ready to install."
        case .installed: version.map { "Updated to \($0) on this launch." } ?? "Updated on this launch."
        case .unavailable: "Updates are unavailable."
        case .failed:
            if before == .checking { "Couldn't check for updates." }
            else if before == .installing || before == .readyToRelaunch {
                version.map { "Update \($0) failed." } ?? "The update failed."
            } else { "The update check or install failed." }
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

/// The update as data, for an agent: what the person sees, and the actions the state allows.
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
        self.current = current
        self.version = version
        self.progress = state == .installing ? OuroLoadingMetrics.fraction(progress, min: 0, max: 1) : nil
        self.message = message
        self.whatsNew = whatsNew
        self.back = back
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

/// The resolved colours of an update: its words on the page inline, or on a raised card when prominent, washed in the
/// tone when there is something to do. Every one reads at 5:1 on what is behind it (7:1 under increased contrast).
public struct OuroUpdateSurfacePalette: Sendable {
    public let surface: Color.Resolved
    public let edge: Color.Resolved
    public let icon: Color.Resolved
    public let text: Color.Resolved
    public let quiet: Color.Resolved
    public let warning: Color.Resolved

    public init(state: OuroUpdateState, prominent: Bool, style: OuroHXStyle) {
        let c = style.colors
        let card = OuroInk.r(c.card)
        let toneColour = OuroInk.r(state.tone.fill(c).fill)
        let washed = state == .updateAvailable || state == .readyToRelaunch || state == .failed
        surface = !prominent ? OuroInk.r(c.background) : washed ? OuroInk.tint(toneColour, over: card, 0.08) : card
        let foreground = OuroInk.r(c.foreground)
        text = OuroInk.readable(foreground, on: surface, style)
        quiet = OuroInk.readable(OuroInk.tint(foreground, over: OuroInk.r(c.mutedForeground), 0.2), on: surface, style)
        warning = OuroInk.readable(OuroInk.tint(foreground, over: OuroInk.r(c.warning), 0.25), on: surface, style)
        icon = state.tone == .secondary ? quiet : OuroInk.readable(toneColour, on: surface, style)
        let line = washed ? toneColour : OuroInk.r(c.border)
        edge = style.contrast == .increased
            ? OuroColor.push(line, against: surface, to: OuroColor.increasedLineContrast)
            : washed ? OuroInk.tint(toneColour, over: card, OuroBannerMetrics.edgeTint(scheme: style.scheme)) : line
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
/// an installed update is always inline. A button shows only when the state allows it and the app passes its callback,
/// so leave `onRelaunch` out where the app can't restart itself.
///
/// VoiceOver hears a change of state once, but not `installed`: the app says that itself after a relaunch, in a toast.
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
    @State private var before: OuroUpdateState?
    @AccessibilityFocusState private var focus: Part?
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The parts VoiceOver can be on when a press changes the state.
    private enum Part: Hashable { case line, primary, goBack }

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
        if onGoBack != nil, let back { OuroAccessibleName.check("\(labels.goBack) to \(back)", as: "OuroUpdateSurface's go back label") }
        if onOpenRelease != nil { OuroAccessibleName.check(labels.releaseNotes, as: "OuroUpdateSurface's release notes label") }
        self.state = state
        self.appName = appName
        self.current = current
        self.version = version
        self.channel = channel
        self.progress = progress
        self.message = message
        self.detail = detail
        self.warning = warning
        self.checkedAt = checkedAt
        self.whatsNew = whatsNew
        self.back = back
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

    /// The state's one main action. It is one button in every state, so a person on it stays there as it changes from
    /// Download to Relaunch.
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

    private var facts: [(name: String, value: String)] {
        [
            current.map { ("Current", $0) },
            state == .current || state == .notChecked ? nil : version.map { ("Latest", $0) },
            channel.map { ("Channel", $0) },
        ].compactMap { $0 }
    }

    public var body: some View {
        let palette = OuroUpdateSurfacePalette(state: state, prominent: prominent, style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        Group {
            if prominent { band(palette) } else { row(palette) }
        }
        .font(.subheadline)
        .foregroundStyle(Color(palette.text))
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Update status")
        .onChange(of: state) { old, new in
            before = old
            // A press can take away the button VoiceOver was on; the line that says what happened is the next thing to hear.
            if (focus == .primary && primary == nil) || (focus == .goBack && !goesBack) { focus = .line }
            if let announcement = new.announcement(from: old, appName: appName, version: version) {
                OuroAnnounce.post(announcement, priority: .default)
            }
        }
    }

    private func row(_ palette: OuroUpdateSurfacePalette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            let header = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
            header {
                OuroBadge(state.label, tone: state.tone, variant: .soft)
                line
            }
            detailText(palette)
            bar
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
                OuroSeparator()
                VStack(alignment: .leading, spacing: 4) {
                    Text(whatsNew.version.map { "What's new in \($0)" } ?? "What's new").fontWeight(.medium)
                    Text(whatsNew.text).foregroundStyle(Color(palette.quiet))
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            if primary != nil || goesBack || onOpenRelease != nil {
                OuroUpdateFlow(spacing: 8, lineSpacing: 8) {
                    primaryButton
                    if goesBack, let onGoBack, let back {
                        OuroButton("\(labels.goBack) to \(back)", variant: .outline, size: .sm, action: onGoBack)
                            .accessibilityFocused($focus, equals: .goBack)
                    }
                    if let onOpenRelease {
                        OuroButton(labels.releaseNotes, variant: .outline, size: .sm, action: onOpenRelease)
                    }
                }
            }
        }
    }

    private func band(_ palette: OuroUpdateSurfacePalette) -> some View {
        let shape = RoundedRectangle(cornerRadius: OuroBannerMetrics.cornerRadius, style: .continuous)
        return VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    icon(palette)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        line
                        detailText(palette)
                    }
                    Spacer(minLength: 6)
                    primaryButton
                }
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    icon(palette)
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            line
                            detailText(palette)
                        }
                        primaryButton
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            bar
        }
        .environment(\.ouroRowFill, palette.surface)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(palette.surface), in: shape)
        .overlay {
            shape.strokeBorder(Color(palette.edge), lineWidth: contrast == .increased ? 2 : 1).allowsHitTesting(false)
        }
    }

    private func icon(_ palette: OuroUpdateSurfacePalette) -> some View {
        Image(systemName: state.tone.systemImage(for: .banner) ?? "info.circle.fill")
            .foregroundStyle(Color(palette.icon))
            .accessibilityHidden(true)
    }

    private var line: some View {
        Text(state.statusLine(before: before, appName: appName, version: version))
            .fontWeight(.medium)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityFocused($focus, equals: .line)
    }

    @ViewBuilder private func detailText(_ palette: OuroUpdateSurfacePalette) -> some View {
        if let words = warning ?? message ?? detail {
            Text(words)
                .foregroundStyle(Color(warning == nil ? palette.quiet : palette.warning))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var bar: some View {
        if state == .checking || state == .installing {
            let words = state == .checking ? "Checking for updates" : "Installing update"
            OuroProgress(words, value: state == .installing ? progress : nil, max: 1, hideLabel: true, indeterminateText: words)
        }
    }

    @ViewBuilder private var primaryButton: some View {
        if let primary {
            let reason = state == .checking ? state.statusLine(appName: appName) : ""
            OuroButton(primary.title, variant: primary.variant, size: .sm, action: primary.action)
                .disabled(state == .checking)
                .help(reason)
                .accessibilityHint(Text(reason))
                .accessibilityFocused($focus, equals: .primary)
        }
    }
}

/// Lays its views in a row and starts another when one doesn't fit; one wider than the row wraps inside it.
private struct OuroUpdateFlow: Layout {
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
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            if size.width > width { size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if x > 0 && x + size.width > width {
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
