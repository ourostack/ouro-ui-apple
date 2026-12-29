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

    var canCheck: Bool { self == .notChecked || self == .current || self == .installed || self == .failed }

    /// State changes are news; the initial state, unchanged state and installed confirmation are not.
    public func announcement(from old: OuroUpdateState, appName: String, version: String? = nil) -> String? {
        guard old != self, self != .installed else { return nil }
        return statusLine(before: old, appName: appName, version: version)
    }
}

public enum OuroUpdatePresentation: Sendable { case inline, prominent }

/// Release notes supplied by the app, not fetched by the surface.
public struct OuroUpdateWhatsNew: Sendable, Equatable {
    public var version: String?
    public var text: String

    public init(version: String? = nil, text: String) {
        self.version = version
        self.text = text
    }
}

/// The update data an app can expose to an agent. The only agent action is `check`.
public struct OuroUpdateSnapshot: Sendable, Equatable {
    public var state: OuroUpdateState
    public var current: String?
    public var version: String?
    public var progress: Double?
    public var message: String?
    public var whatsNew: OuroUpdateWhatsNew?
    public var back: String?
    public var actions: [String] { state.canCheck ? ["check"] : [] }

    public init(
        state: OuroUpdateState, current: String? = nil, version: String? = nil, progress: Double? = nil,
        message: String? = nil, whatsNew: OuroUpdateWhatsNew? = nil, back: String? = nil
    ) {
        self.state = state
        self.current = current
        self.version = version
        self.progress = state == .installing ? progress : nil
        self.message = message
        self.whatsNew = whatsNew
        self.back = back
    }
}

/// An agent's door to an update. Recreate it from the app's current state for each read or action.
@MainActor public struct OuroUpdateAgent {
    public let update: OuroUpdateSnapshot
    private let onCheck: (() -> Void)?

    public init(update: OuroUpdateSnapshot, onCheck: (() -> Void)? = nil) {
        self.update = update
        self.onCheck = onCheck
    }

    public var actions: [String] { onCheck != nil ? update.actions : [] }

    /// Returns false without calling the app when checking is unavailable.
    @discardableResult public func check() -> Bool {
        guard update.state.canCheck, let onCheck else { return false }
        onCheck()
        return true
    }
}

/// Button words an app can translate.
public struct OuroUpdateLabels: Sendable, Equatable {
    public var check = "Check for updates"
    public var retry = "Try again"
    public var download = "Download update"
    public var relaunch = "Relaunch to update"
    public var goBack = "Go back"
    public var releaseNotes = "View release notes"

    public init() {}
}

/// Colours for the update's words and its prominent surface.
public struct OuroUpdateSurfacePalette: Sendable {
    public let surface: Color.Resolved
    public let text: Color.Resolved
    public let warning: Color.Resolved

    public init(state: OuroUpdateState, prominent: Bool, style: OuroHXStyle) {
        let colors = style.colors
        let page = OuroInk.r(colors.background)
        if prominent && (state == .updateAvailable || state == .readyToRelaunch || state == .failed) {
            let tint = OuroInk.r(state == .failed ? colors.destructive : colors.warning)
            surface = OuroInk.tint(tint, over: page, 0.08)
        } else {
            surface = page
        }
        text = OuroInk.readable(OuroInk.r(colors.foreground), on: surface, style)
        warning = OuroInk.readable(OuroInk.r(colors.warning), on: surface, style)
    }
}

/// An app's update state and the actions the person can take. The app owns the updater and its state.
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
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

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

    public var body: some View {
        let style = OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast)
        let palette = OuroUpdateSurfacePalette(state: state, prominent: prominent, style: style)
        VStack(alignment: .leading, spacing: 12) {
            if !prominent { OuroBadge(state.label, tone: state.tone, variant: .soft) }
            Text(state.statusLine(before: before, appName: appName, version: version))
                .fontWeight(.medium)
                .fixedSize(horizontal: false, vertical: true)
            if let text = warning ?? message ?? detail {
                Text(text).fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(Color(warning == nil ? palette.text : palette.warning))
            }
            if state == .checking || state == .installing {
                OuroProgress(state == .checking ? "Checking for updates" : "Installing update",
                             value: state == .installing ? progress : nil, max: 1, hideLabel: true,
                             indeterminateText: state == .checking ? "Checking for updates" : "Installing update")
            }
            if !prominent {
                if let current { Text("Current: \(current)") }
                if let version, state != .current && state != .notChecked { Text("Latest: \(version)") }
                if let channel { Text("Channel: \(channel)") }
                if let checkedAt { Text(checkedAt) }
                if let whatsNew, state == .updateAvailable || state == .readyToRelaunch || state == .installed {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(whatsNew.version.map { "What's new in \($0)" } ?? "What's new").fontWeight(.medium)
                        Text(whatsNew.text).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            actions
                .environment(\.ouroRowFill, prominent ? palette.surface : nil)
        }
        .font(.subheadline)
        .foregroundStyle(Color(palette.text))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(prominent ? 16 : 0)
        .background {
            if prominent {
                RoundedRectangle(cornerRadius: 12).fill(Color(palette.surface))
            }
        }
        .overlay {
            if prominent {
                RoundedRectangle(cornerRadius: 12).stroke(Color(palette.text).opacity(0.35))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Update status")
        .onChange(of: state) { old, new in
            before = old
            if let announcement = new.announcement(from: old, appName: appName, version: version) {
                OuroAnnounce.post(announcement, priority: .default)
            }
        }
    }

    @ViewBuilder private var actions: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let onCheck, state.canCheck || state == .checking {
                OuroButton(state == .failed ? labels.retry : labels.check, variant: state == .failed ? .solid : .outline, size: .sm, action: onCheck)
                    .disabled(state == .checking)
            }
            if let onDownload, state == .updateAvailable {
                OuroButton(labels.download, size: .sm, action: onDownload)
            }
            if let onRelaunch, state == .readyToRelaunch {
                OuroButton(labels.relaunch, size: .sm, action: onRelaunch)
            }
            if !prominent, let onGoBack, let back, state != .installing {
                OuroButton("\(labels.goBack) to \(back)", variant: .outline, size: .sm, action: onGoBack)
            }
            if !prominent, let onOpenRelease {
                OuroButton(labels.releaseNotes, variant: .outline, size: .sm, action: onOpenRelease)
            }
        }
    }
}
