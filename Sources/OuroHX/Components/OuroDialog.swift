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

/// An Ouro dialog's panel: its title, description, content and actions on the popover surface, web's `Dialog`.
///
/// Present one with ``SwiftUI/View/ouroDialog(_:isPresented:description:dismissOnOutsidePress:closeLabel:content:actions:)``;
/// draw it yourself only to place it in your own container. It is a modal to VoiceOver: the title heads it, and the
/// rest of the screen is out of reach while it is open. Its close button, drawn in the top corner, comes last in the
/// order VoiceOver reads, after the content and the actions, and Escape or Command-period presses it (core's
/// `focus.order` and `keyboard.operable`), unless a dialog presented inside this one is open.
public struct OuroDialog<Content: View, Actions: View>: View {
    let title: String
    let description: String?
    let onClose: (() -> Void)?
    let closeLabel: String
    let content: Content
    let actions: Actions
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    /// Whether a dialog presented inside this one is open, which then takes Escape.
    @State private var innerOpen = false

    public init(
        _ title: String,
        description: String? = nil,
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
        self.content = content()
        self.actions = actions()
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
                Text(title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color(palette.title))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityHeading(.h1)
                if let description, !description.isEmpty {
                    Text(description).font(.subheadline).foregroundStyle(Color(palette.description))
                }
            }
            .padding(.trailing, onClose == nil ? 0 : OuroDialogMetrics.closeTarget - 12)
            .fixedSize(horizontal: false, vertical: true)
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
        .overlay { shape.strokeBorder(Color(palette.title).opacity(OuroSheetMetrics.rimOpacity(scheme: scheme) + 0.08), lineWidth: OuroSheetMetrics.rimWidth) }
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
                .accessibilityLabel(Text(closeLabel))
                // Escape, or Command-period, closes it wherever focus is, or with none.
                .keyboardShortcut(innerOpen ? nil : .cancelAction)
                .ouroCommandPeriod(closeLabel, isEnabled: !innerOpen, action: onClose)
                // Drawn in the corner, read last: after the content and the actions, as web's is.
                .accessibilitySortPriority(-1)
            }
        }
        .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.2), radius: 24, y: 8)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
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
                .keyboardShortcut(.cancelAction)
                .ouroCommandPeriod(cancelLabel, action: onCancel)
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
    let dialog: Dialog
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var focusReturn = OuroFocusReturn()

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(isPresented)
            .overlay {
                if isPresented {
                    ZStack {
                        Color.black.opacity(OuroDialogMetrics.scrimOpacity(scheme: scheme))
                            .ignoresSafeArea()
                            .contentShape(Rectangle())
                            .onTapGesture { if dismissOnOutsidePress { isPresented = false } }
                            .accessibilityHidden(true)
                        dialog
                            .padding(OuroDialogMetrics.margin)
                            .transition(OuroDialogMetrics.transition(reduceMotion: reduceMotion))
                    }
                    .transition(.opacity)
                    .zIndex(1)
                    .onKeyPress(.escape) { isPresented = false; return .handled }
                    .accessibilityAction(.escape) { isPresented = false }
                    // However it closed, focus goes back to what opened it, once it has gone.
                    .onDisappear { focusReturn.restore() }
                }
            }
            .onChange(of: isPresented) { _, open in if open { focusReturn.remember() } }
            // Tells a sheet or a dialog around this view that a dialog is open, so it leaves Escape to the dialog.
            // Merged with any dialog presented deeper in this view's content.
            .transformPreference(OuroDialogOpenKey.self) { [isPresented] open in open = open || isPresented }
            .animation(OuroDialogMetrics.motion(reduceMotion: reduceMotion).animation, value: isPresented)
            .sensoryFeedback(trigger: isPresented) { old, new in new && !old ? haptic?.sensoryFeedback : nil }
    }
}

extension View {
    /// Presents a dialog over this view: a scrim, the dialog centred on it, and Escape (the Mac's, a keyboard's and
    /// VoiceOver's two-finger scrub) or Command-period closing it. When it closes, however it closes, VoiceOver goes
    /// back to the control that opened it. `content` is what the person has to do; `actions` are its buttons,
    /// which close the dialog themselves by setting `isPresented` to false. An outside press closes it too, unless
    /// `dismissOnOutsidePress` is false. Put it on your app's root view so the scrim covers the screen. For a
    /// question that only needs yes or no, use ``ouroConfirmDialog(_:isPresented:description:confirmLabel:cancelLabel:tone:onConfirm:)``.
    public func ouroDialog<Content: View, Actions: View>(
        _ title: String,
        isPresented: Binding<Bool>,
        description: String? = nil,
        dismissOnOutsidePress: Bool = true,
        closeLabel: String = OuroDialogMetrics.closeLabel,
        @ViewBuilder content: () -> Content,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        modifier(OuroDialogPresenter(
            isPresented: isPresented,
            dismissOnOutsidePress: dismissOnOutsidePress,
            haptic: nil,
            dialog: OuroDialog(title, description: description, onClose: { isPresented.wrappedValue = false }, closeLabel: closeLabel, content: content, actions: actions)
        ))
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
            dialog: OuroConfirmDialog(title, description: description, confirmLabel: confirmLabel, cancelLabel: cancelLabel, tone: tone, loading: running, onCancel: { close(false) }, onConfirm: confirm)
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
