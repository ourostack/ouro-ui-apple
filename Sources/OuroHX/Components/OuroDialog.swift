public import SwiftUI

/// Metrics and motion every Ouro dialog shares, as data.
public enum OuroDialogMetrics {
    /// The dialog's widest: web's `max-w-md`, 448 points, less on a narrow screen.
    public static let maxWidth: CGFloat = 448
    /// The space around the dialog's words.
    public static let padding: CGFloat = 24
    /// The gap between the dialog's parts.
    public static let spacing: CGFloat = 16
    /// The gap between the dialog and the screen's edge.
    public static let margin: CGFloat = 16
    /// How dark the scrim is behind the dialog.
    public static func scrimOpacity(scheme: ColorScheme) -> Double { scheme == .dark ? 0.6 : 0.4 }
    /// The scale the dialog grows from as it arrives.
    public static let arrivalScale: CGFloat = 0.96
    /// The close button's target, in points: 44 (core claim `target.touch`).
    public static let closeTarget: CGFloat = 44
    /// What VoiceOver calls the close button.
    public static let closeLabel = "Close"
    /// The words VoiceOver hears when a dialog opens: its title.
    public static func announcement(title: String) -> String { title }
    /// What VoiceOver on a Mac hears as a dialog opens: its title, then its description. On an iPhone or iPad VoiceOver
    /// moves to the title and reads it, so nothing is announced there.
    static func announcements(title: String, description: String?) -> [String] {
        [announcement(title: title), description ?? ""].filter { !$0.isEmpty }
    }

    /// Whether the actions stack, the main action at the bottom nearest the thumb: on a compact width (a phone) and at
    /// the accessibility text sizes, where two buttons no longer share a row.
    public static func stacksActions(compactWidth: Bool, typeSize: DynamicTypeSize) -> Bool { compactWidth || typeSize.isAccessibilitySize }

    /// How the dialog moves in and out: `ouro.duration.slow` for a dialog (a fade under Reduce Motion).
    public static func motion(reduceMotion: Bool) -> OuroMotion.Step {
        reduceMotion ? .curve(OuroMotion.cssEase, duration: OuroTokens.Duration.base) : .curve(OuroMotion.cssEase, duration: OuroTokens.Duration.slow)
    }

    /// The dialog's transition: a fade and a small grow, a fade alone under Reduce Motion.
    public static func transition(reduceMotion: Bool) -> AnyTransition {
        OuroMotion.transition(.opacity.combined(with: .scale(scale: arrivalScale)), reduceMotion: reduceMotion)
    }
}

/// How a person closed a dialog: core's `close` reasons.
public enum OuroDialogCloseReason: String, Sendable, CaseIterable {
    /// Escape or Command-period, or VoiceOver's escape.
    case escape
    /// The dialog's close button.
    case closeButton = "close-button"
    /// A press outside the panel.
    case outsidePress = "outside-press"
}

/// An Ouro dialog's panel: its title, description, content and actions on the popover surface, web's `Dialog`.
///
/// Present one with ``SwiftUI/View/ouroDialog(_:isPresented:description:hideTitle:dismissOnOutsidePress:closeLabel:onClose:content:actions:)``;
/// draw it yourself only to place it in your own container. It is a modal to VoiceOver: the title heads it, and the
/// rest of the screen is out of reach while it is open. Its close button, drawn in the top corner, comes last in the
/// order VoiceOver reads, after the content and the actions, and Escape presses it (core's `focus.order` and
/// `keyboard.operable`), unless a dialog presented inside this one is open. `hideTitle` hides the title from view; it
/// still names the dialog.
public struct OuroDialog<Content: View, Actions: View>: View {
    let title: String
    let description: String?
    let onClose: (() -> Void)?
    let closeLabel: String
    let hideTitle: Bool
    let content: Content
    let actions: Actions
    /// What Escape does, when the presenter tells it apart from the close button; otherwise it presses that button.
    var onEscape: (() -> Void)?
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    #if os(macOS)
    @Environment(\.ouroFocusEdges) private var edges
    #endif
    @Environment(\.ouroDialogCovered) private var covered
    /// Whether a dialog presented inside this one is open, which then takes Escape.
    @State private var innerOpen = false

    public init(
        _ title: String,
        description: String? = nil,
        hideTitle: Bool = false,
        onClose: (() -> Void)? = nil,
        closeLabel: String = OuroDialogMetrics.closeLabel,
        @ViewBuilder content: () -> Content,
        @ViewBuilder actions: () -> Actions
    ) {
        OuroAccessibleName.check(title, as: "OuroDialog's title")
        if onClose != nil { OuroAccessibleName.check(closeLabel, as: "OuroDialog's closeLabel") }
        self.title = title
        self.description = description
        self.onClose = onClose
        self.closeLabel = closeLabel
        self.hideTitle = hideTitle
        self.content = content()
        self.actions = actions()
    }

    /// The panel with its title shown.
    public init(
        _ title: String,
        description: String? = nil,
        onClose: (() -> Void)? = nil,
        closeLabel: String = OuroDialogMetrics.closeLabel,
        @ViewBuilder content: () -> Content,
        @ViewBuilder actions: () -> Actions
    ) {
        self.init(title, description: description, hideTitle: false, onClose: onClose, closeLabel: closeLabel, content: content, actions: actions)
    }

    private var compact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    public var body: some View {
        let palette = OuroSheetPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        let shape = RoundedRectangle(cornerRadius: theme.radius(.xl), style: .continuous)
        VStack(alignment: .leading, spacing: OuroDialogMetrics.spacing) {
            VStack(alignment: .leading, spacing: 6) {
                if hideTitle {
                    // As tall as the close button reaches below the padding, so the content starts under it.
                    Color.clear
                        .frame(height: onClose == nil ? 1 : OuroDialogMetrics.closeTarget - OuroDialogMetrics.padding)
                        .accessibilityElement()
                        .accessibilityLabel(Text(title))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityHeading(.h1)
                } else {
                    Text(title)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color(palette.title))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityHeading(.h1)
                }
                if let description, !description.isEmpty {
                    Text(description).font(.subheadline).foregroundStyle(Color(palette.description))
                }
            }
            .padding(.trailing, onClose == nil ? 0 : OuroDialogMetrics.closeTarget - 12)
            .fixedSize(horizontal: false, vertical: true)
            #if os(macOS)
            // Right above the content: level with the close button, as a short header's end is, the button would come next.
            .overlay(alignment: .bottom) { edge(.content).offset(y: OuroDialogMetrics.spacing - 1) }
            #endif
            content
            let layout = OuroDialogMetrics.stacksActions(compactWidth: compact, typeSize: typeSize)
                ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 8))
            layout { actions }
                .environment(\.ouroButtonFillsWidth, OuroDialogMetrics.stacksActions(compactWidth: compact, typeSize: typeSize))
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .multilineTextAlignment(.leading)
        .onPreferenceChange(OuroDialogOpenKey.self) { [innerOpen = $innerOpen] in innerOpen.wrappedValue = $0 }
        .padding(OuroDialogMetrics.padding)
        .frame(maxWidth: OuroDialogMetrics.maxWidth)
        .background(shape.fill(Color(palette.surface)))
        .overlay { shape.strokeBorder(Color(palette.title).opacity(OuroSheetMetrics.rimOpacity(scheme: scheme) + 0.08), lineWidth: OuroSheetMetrics.rimWidth).allowsHitTesting(false) }
        .overlay(alignment: .topTrailing) {
            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(palette.closeMark))
                        .frame(width: OuroDialogMetrics.closeTarget, height: OuroDialogMetrics.closeTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.ouroPress)
                .ouroReturnPresses(onClose)
                .accessibilityLabel(Text(closeLabel))
                // Escape, or Command-period, closes it wherever focus is, or with none.
                .keyboardShortcut(innerOpen || covered || onEscape != nil ? nil : .cancelAction)
                // Drawn in the corner, read last: after the content and the actions, as web's is.
                .accessibilitySortPriority(-1)
            }
        }
        .background {
            if let onEscape {
                // Takes Escape for the close button, so the app hears which of the two closed it.
                Button(action: onEscape) { Color.clear.frame(width: 1, height: 1) }
                    .buttonStyle(.plain)
                    .keyboardShortcut(innerOpen || covered ? nil : .cancelAction)
                    .focusable(false)
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        #if os(macOS)
        .overlay(alignment: .top) { edge(.top) }
        .overlay(alignment: .bottom) { edge(.bottom) }
        .focusSection()
        #endif
        .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.2), radius: 24, y: 8)
        .accessibilityElement(children: .contain)
        #if os(macOS)
        .accessibilityLabel(Text(title))
        #endif
        .accessibilityAddTraits(.isModal)
    }

    #if os(macOS)
    @ViewBuilder private func edge(_ place: OuroFocusEdges.Place) -> some View {
        if let edges {
            OuroFocusEdge(place: place, edges: edges).frame(height: 1).accessibilityHidden(true)
        }
    }
    #endif
}

/// An Ouro confirmation's panel: a question, what happens if you say yes, and Cancel beside the action, web's
/// `ConfirmDialog`. Present one with ``SwiftUI/View/ouroConfirmDialog(_:isPresented:description:confirmLabel:cancelLabel:tone:onConfirm:)``.
///
/// The confirm button names the action ("Delete"), never "OK". `loading` shows its progress and disables it, while
/// Cancel stays enabled.
public struct OuroConfirmDialog: View {
    let title: String
    let description: String?
    let confirmLabel: String
    let cancelLabel: String
    let tone: OuroTone
    let loading: Bool
    let onCancel: () -> Void
    let onConfirm: () -> Void
    @FocusState private var cancelFocused: Bool
    @Environment(\.ouroDialogCovered) private var covered

    public init(
        _ title: String,
        description: String? = nil,
        confirmLabel: String,
        cancelLabel: String = "Cancel",
        tone: OuroTone = .primary,
        loading: Bool = false,
        onCancel: @escaping () -> Void,
        onConfirm: @escaping () -> Void
    ) {
        OuroAccessibleName.check(title, as: "OuroConfirmDialog's title")
        OuroAccessibleName.check(confirmLabel, as: "OuroConfirmDialog's confirmLabel")
        OuroAccessibleName.check(cancelLabel, as: "OuroConfirmDialog's cancelLabel")
        self.title = title
        self.description = description
        self.confirmLabel = confirmLabel
        self.cancelLabel = cancelLabel
        self.tone = tone
        self.loading = loading
        self.onCancel = onCancel
        self.onConfirm = onConfirm
    }

    public var body: some View {
        OuroDialog(title, description: description) {
            EmptyView()
        } actions: {
            // Cancel first in reading order, the confirm last: at the bottom when they stack, nearest the thumb.
            OuroButton(cancelLabel, tone: .secondary, variant: .outline, action: onCancel)
                .focused($cancelFocused)
                // Escape, or Command-period, cancels wherever focus is, or with none.
                .keyboardShortcut(covered ? nil : .cancelAction)
            OuroButton(confirmLabel, tone: tone, loading: loading, loadingLabel: "\(confirmLabel), in progress", action: onConfirm)
        }
        // Cancel has focus when the dialog opens, so Return never confirms by accident.
        .onAppear { cancelFocused = true }
    }
}

private struct OuroDialogPresenter<Dialog: View>: ViewModifier {
    @Binding var isPresented: Bool
    let dismissOnOutsidePress: Bool
    let haptic: OuroHapticMoment?
    /// What VoiceOver on a Mac hears as it opens.
    let announcements: [String]
    /// Hears that a person closed it, and how.
    let onClose: ((OuroDialogCloseReason) -> Void)?
    /// The panel, given what closes it and says how.
    let dialog: (@escaping (OuroDialogCloseReason) -> Void) -> Dialog
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var focusReturn = OuroFocusReturn()
    @State private var surface = OuroOpenSurface()

    /// Closes the dialog for a person. Escape closes the one on top, which can be another opened over this one.
    private func close(_ reason: OuroDialogCloseReason) {
        if reason == .escape { surface.escape() } else { finish(reason) }
    }

    private func finish(_ reason: OuroDialogCloseReason) {
        guard isPresented else { return }
        isPresented = false
        onClose?(reason)
    }

    func body(content: Content) -> some View {
        let _ = surface.close = { finish(.escape) }
        content
            .accessibilityHidden(isPresented)
            .overlay {
                if isPresented {
                    ZStack {
                        Color.black.opacity(OuroDialogMetrics.scrimOpacity(scheme: scheme))
                            .ignoresSafeArea()
                            .contentShape(Rectangle())
                            .onTapGesture { if dismissOnOutsidePress { close(.outsidePress) } }
                            .accessibilityHidden(true)
                        dialog(close)
                            .environment(\.ouroDialogCovered, surface.covered)
                            #if os(macOS)
                            .environment(\.ouroFocusEdges, focusReturn.edges)
                            #endif
                            .ouroWindow(of: surface)
                            .padding(OuroDialogMetrics.margin)
                            .transition(OuroDialogMetrics.transition(reduceMotion: reduceMotion))
                    }
                    .transition(.opacity)
                    .zIndex(1)
                    .onKeyPress(.escape) { close(.escape); return .handled }
                    .accessibilityAction(.escape) { close(.escape) }
                    .onAppear { surface.open() }
                    #if os(macOS)
                    .onAppear {
                        focusReturn.enter()
                        // High, so focus arriving in the panel doesn't cut the title off. The description waits for it.
                        for (index, words) in announcements.enumerated() { OuroAnnounce.post(words, priority: .high, queued: index > 0) }
                    }
                    #endif
                    // However it closed, focus goes back to what opened it, once it has gone.
                    .onDisappear { focusReturn.restore() }
                }
            }
            .onChange(of: isPresented) { _, open in
                // Here as well as when it appears: reopened while it was still leaving, it never appears again.
                if open { surface.open() } else { surface.closed() }
                if open { focusReturn.remember() }
                #if os(macOS)
                if !open { focusReturn.leave() }
                #endif
            }
            // Tells a sheet or a dialog around this view that a dialog is open, so it leaves Escape to the dialog.
            // Merged with any dialog presented deeper in this view's content.
            .transformPreference(OuroDialogOpenKey.self) { [isPresented] open in open = open || isPresented }
            .animation(OuroDialogMetrics.motion(reduceMotion: reduceMotion).animation, value: isPresented)
            .sensoryFeedback(trigger: isPresented) { old, new in new && !old ? haptic?.sensoryFeedback : nil }
    }
}

extension View {
    /// Presents a dialog over this view: a scrim, the dialog centred on it, and Escape (the Mac's, a keyboard's and
    /// VoiceOver's two-finger scrub) closing it. While it is open, Tab stays inside it on a Mac. However it closes, VoiceOver goes back to
    /// the control that opened it, and on a Mac the keyboard's focus goes back to what had it when the dialog opened. `onClose` hears
    /// that the person closed it, and how; it doesn't run when your code sets `isPresented` to false. `hideTitle` hides the title
    /// from view; it still names the dialog. `content` is what the person has to do; `actions` are its buttons,
    /// which close the dialog themselves by setting `isPresented` to false. An outside press closes it too, unless
    /// `dismissOnOutsidePress` is false. Put it on your app's root view so the scrim covers the screen. For a
    /// question that only needs yes or no, use ``ouroConfirmDialog(_:isPresented:description:confirmLabel:cancelLabel:tone:onConfirm:)``.
    public func ouroDialog<Content: View, Actions: View>(
        _ title: String,
        isPresented: Binding<Bool>,
        description: String? = nil,
        hideTitle: Bool = false,
        dismissOnOutsidePress: Bool = true,
        closeLabel: String = OuroDialogMetrics.closeLabel,
        onClose: ((OuroDialogCloseReason) -> Void)? = nil,
        @ViewBuilder content: () -> Content,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        let content = content(), actions = actions()
        return modifier(OuroDialogPresenter(
            isPresented: isPresented,
            dismissOnOutsidePress: dismissOnOutsidePress,
            haptic: nil,
            announcements: OuroDialogMetrics.announcements(title: title, description: description),
            onClose: onClose,
            dialog: { close in
                var panel = OuroDialog(title, description: description, hideTitle: hideTitle, onClose: { close(.closeButton) }, closeLabel: closeLabel, content: { content }, actions: { actions })
                panel.onEscape = { close(.escape) }
                return panel
            }
        ))
    }

    /// Presents a dialog with its title shown, for an app that doesn't need to hear how it closed.
    public func ouroDialog<Content: View, Actions: View>(
        _ title: String,
        isPresented: Binding<Bool>,
        description: String? = nil,
        dismissOnOutsidePress: Bool = true,
        closeLabel: String = OuroDialogMetrics.closeLabel,
        @ViewBuilder content: () -> Content,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        ouroDialog(
            title, isPresented: isPresented, description: description, hideTitle: false, dismissOnOutsidePress: dismissOnOutsidePress,
            closeLabel: closeLabel, onClose: nil, content: content, actions: actions)
    }

    /// Asks for a confirmation before an action: always centred, with Cancel focused first, and an outside press does
    /// not close it. A destructive `tone` warns with a haptic as it opens. `onConfirm` may be async: the confirm
    /// button shows progress until it finishes and the dialog then closes; if it throws, the dialog stays open to
    /// retry or cancel. Cancel and Escape close it even while the action runs, and its result is then ignored.
    public func ouroConfirmDialog(
        _ title: String,
        isPresented: Binding<Bool>,
        description: String? = nil,
        confirmLabel: String,
        cancelLabel: String = "Cancel",
        tone: OuroTone = .primary,
        onConfirm: @escaping () async throws -> Void
    ) -> some View {
        modifier(OuroConfirmPresenter(isPresented: isPresented, title: title, description: description, confirmLabel: confirmLabel, cancelLabel: cancelLabel, tone: tone, onConfirm: onConfirm))
    }
}

private struct OuroConfirmPresenter: ViewModifier {
    @Binding var isPresented: Bool
    let title: String
    let description: String?
    let confirmLabel: String
    let cancelLabel: String
    let tone: OuroTone
    let onConfirm: () async throws -> Void
    @State private var running = false
    // Bumped on every close, so a result that lands after Cancel is ignored.
    @State private var generation = 0

    func body(content: Content) -> some View {
        content.modifier(OuroDialogPresenter(
            isPresented: Binding(get: { isPresented }, set: { close($0) }),
            dismissOnOutsidePress: false,
            haptic: tone == .destructive ? .warned : nil,
            announcements: OuroDialogMetrics.announcements(title: title, description: description),
            onClose: nil,
            // Cancel takes Escape too, so it closes as Escape does.
            dialog: { dismiss in OuroConfirmDialog(title, description: description, confirmLabel: confirmLabel, cancelLabel: cancelLabel, tone: tone, loading: running, onCancel: { dismiss(.escape) }, onConfirm: confirm) }
        ))
    }

    private func close(_ open: Bool) {
        isPresented = open
        if !open { generation += 1; running = false }
    }

    private func confirm() {
        guard !running else { return }
        running = true
        let mine = generation
        Task { @MainActor in
            do {
                try await onConfirm()
                if generation == mine { close(false) }
            } catch {
                if generation == mine { running = false }
            }
        }
    }
}
