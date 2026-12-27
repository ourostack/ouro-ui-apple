public import SwiftUI

/// Which key sends, as web's `Composer` `sendOn`.
public enum OuroComposerSendKey: String, CaseIterable, Sendable {
    /// Return sends and Shift+Return starts a new line.
    case enter
    /// Command+Return sends and Return starts a new line.
    case modEnter
}

/// What a press of Return does in a composer.
public enum OuroComposerReturnAction: Equatable, Sendable { case send, newline }

/// The resolved colours of a composer as seen. Its words and placeholder read at 5:1 on the page (7:1 under increased
/// contrast), core claim `contrast.text`; the frame, the focus ring and the Send and Stop buttons are graphics, so each
/// reads at 3:1 against what is behind it (WCAG 1.4.11), and the arrow on Send at 5:1 on its fill.
public struct OuroComposerPalette: Sendable {
    public var text: Color.Resolved
    public var placeholder: Color.Resolved
    public var frame: Color.Resolved
    public var ring: Color.Resolved
    public var sendFill: Color.Resolved
    public var sendLabel: Color.Resolved
    public var stopFill: Color.Resolved
    public var stopLabel: Color.Resolved
    public var reason: Color.Resolved
    public var surface: Color.Resolved

    public init(style: OuroHXStyle) {
        let c = style.colors
        let page = OuroInk.r(c.background)
        let graphic = style.contrast == .increased ? OuroColor.increasedLineContrast : 3
        surface = page
        text = OuroInk.readable(OuroInk.r(c.foreground), on: page, style)
        placeholder = OuroInk.readable(OuroInk.r(c.mutedForeground), on: page, style)
        reason = placeholder
        frame = OuroColor.push(OuroInk.r(c.border), against: page, to: graphic)
        ring = OuroColor.push(OuroInk.r(c.ring), against: page, to: graphic)
        let solid = OuroButtonPalette(tone: .primary, variant: .solid, style: style)
        sendFill = solid.fill ?? solid.surface
        sendLabel = solid.label
        stopFill = OuroInk.readable(OuroInk.r(c.foreground), on: page, style)
        stopLabel = OuroInk.readable(OuroInk.r(c.background), on: stopFill, style)
    }
}

/// Metrics, wording and key rules every ``OuroComposer`` shares, as data.
public enum OuroComposerMetrics {
    public static let sendLabel = "Send"
    public static let stopLabel = "Stop"
    public static let defaultPlaceholder = "Message"
    /// The button that puts the keyboard away, shown while the person is typing on a phone or tablet.
    public static let hideKeyboardLabel = "Hide keyboard"
    /// How many lines the text grows to before it scrolls.
    public static let maxLines = 8
    /// The Send button's drawn size, inside a touch target of 44 points.
    public static let buttonSide: CGFloat = 32
    /// Its symbol grows with the text to here, the largest that stays inside the button.
    public static let largestSymbol = DynamicTypeSize.xxxLarge
    public static let padding: CGFloat = 12
    public static let verticalPadding: CGFloat = 4

    /// The frame's least height: the touch target (core claim `target.touch`) to touch.
    public static func minHeight(_ input: OuroInput) -> CGFloat { input == .touch ? 44 : 40 }

    /// What Return does: send on a plain Return, or on Command+Return with `modEnter`; Shift+Return always starts a
    /// new line.
    public static func returnAction(shift: Bool, command: Bool, sendOn: OuroComposerSendKey) -> OuroComposerReturnAction {
        if shift { return .newline }
        switch sendOn {
        case .enter: return .send
        case .modEnter: return command ? .send : .newline
        }
    }

    /// Whether Send works: there are words, nothing says why not, and no reply is still being written.
    public static func canSend(text: String, disabledReason: String?, responding: Bool) -> Bool {
        !responding && disabledReason == nil && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The words that go: the text without the whitespace around it.
    public static func outgoing(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// Ouro HX's message box: text that grows from one line as the person writes, a send button, and room for the rest
/// of a composer, in one frame with one focus ring drawn inside it, web's `Composer`.
///
/// ```swift
/// @State private var draft = ""
/// OuroComposer("Message Mia", text: $draft, placeholder: "Write a message") { text in
///     send(text); draft = ""
/// }
/// OuroComposer("Reply", text: $draft, isResponding: reply.streaming, onStop: { reply.cancel() }) { send($0) }
///     actions: { Button("Attach", systemImage: "paperclip") { attach() } }
///     attachments: { ForEach(files) { AttachmentChip($0) } }
/// ```
///
/// Return sends and Shift+Return starts a new line (`sendOn: .modEnter` sends on Command+Return instead); on a
/// software keyboard Return starts a line, the Send button sends and Hide keyboard puts the keyboard away. A press anywhere in the frame puts the caret in
/// the text. While a reply is being written (`isResponding` with `onStop`) Send becomes Stop. `sendDisabledReason`
/// turns sending off and says why, to VoiceOver as Send's hint, while the person can still write. The buttons are 44
/// points to touch, and the frame's corners are continuous.
public struct OuroComposer<Actions: View, Attachments: View>: View {
    let label: String
    @Binding var text: String
    let placeholder: String
    let sendOn: OuroComposerSendKey
    let sendDisabledReason: String?
    let isResponding: Bool
    let onStop: (() -> Void)?
    let onSend: (String) -> Void
    let actions: Actions
    let attachments: Attachments
    @FocusState private var focused: Bool
    @State private var sent = 0
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        _ label: String,
        text: Binding<String>,
        placeholder: String = OuroComposerMetrics.defaultPlaceholder,
        sendOn: OuroComposerSendKey = .enter,
        sendDisabledReason: String? = nil,
        isResponding: Bool = false,
        onStop: (() -> Void)? = nil,
        onSend: @escaping (String) -> Void,
        @ViewBuilder actions: () -> Actions,
        @ViewBuilder attachments: () -> Attachments
    ) {
        OuroAccessibleName.check(label, as: "OuroComposer's label")
        self.label = label
        self._text = text
        self.placeholder = placeholder
        self.sendOn = sendOn
        self.sendDisabledReason = sendDisabledReason
        self.isResponding = isResponding
        self.onStop = onStop
        self.onSend = onSend
        self.actions = actions()
        self.attachments = attachments()
    }

    private var canSend: Bool { OuroComposerMetrics.canSend(text: text, disabledReason: sendDisabledReason, responding: isResponding) }
    private var showsStop: Bool { isResponding && onStop != nil }

    public var body: some View {
        let palette = OuroComposerPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        let shape = RoundedRectangle(cornerRadius: min(theme.controlCorner, 22), style: .continuous)
        VStack(alignment: .leading, spacing: 8) {
            attachments
            HStack(alignment: .bottom, spacing: 8) {
                actions
                TextField(label, text: $text, prompt: Text(placeholder).foregroundStyle(Color(palette.placeholder)), axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.body)
                    .foregroundStyle(Color(palette.text))
                    .accessibilityLabel(Text(label)) // iOS 26 drops the title of a field that has a placeholder
                    .lineLimit(1...OuroComposerMetrics.maxLines)
                    .focused($focused)
                    .padding(.vertical, OuroComposerMetrics.padding - OuroComposerMetrics.verticalPadding) // several lines fill the row
                    .frame(minHeight: OuroComposerMetrics.minHeight(.current), alignment: .center)
                    .onKeyPress(.return, phases: .down) { press in
                        switch OuroComposerMetrics.returnAction(shift: press.modifiers.contains(.shift), command: press.modifiers.contains(.command), sendOn: sendOn) {
                        case .send:
                            send()
                        case .newline:
                            text += "\n"
                        }
                        return .handled
                    }
                    .accessibilityHint(Text(sendOn == .enter ? "Return sends. Shift Return starts a new line." : "Command Return sends."))
                #if os(iOS)
                if focused {
                    Button { focused = false } label: {
                        Image(systemName: "keyboard.chevron.compact.down")
                            .font(.body)
                            .dynamicTypeSize(...OuroComposerMetrics.largestSymbol)
                            .foregroundStyle(Color(palette.placeholder))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.ouroPress)
                    .accessibilityLabel(Text(OuroComposerMetrics.hideKeyboardLabel))
                }
                #endif
                button(palette)
            }
            if let reason = sendDisabledReason {
                Text(reason)
                    .font(.caption)
                    .foregroundStyle(Color(palette.reason))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 8)
            }
        }
        .padding(.horizontal, OuroComposerMetrics.padding)
        .padding(.vertical, OuroComposerMetrics.verticalPadding)
        .background { shape.fill(Color(palette.surface)).allowsHitTesting(probeBack()) }
        .overlay {
            // A frame is only drawn. On macOS 15 and 26 it otherwise takes a click at the exact middle of the box, as well as
            // on its line, and the field under it never gets the focus (#606).
            shape.strokeBorder(Color(focused ? palette.ring : palette.frame), lineWidth: focused ? 2 : 1)
                .allowsHitTesting(probeRing())
        }
        .modifier(ProbeShape(shape: shape))
        .onTapGesture { focused = true }
        .ouroHaptic(.turned, trigger: sent)
        .animation(OuroMotion.animation(.fast, reduceMotion: reduceMotion), value: focused)
    }

    private func send() {
        guard canSend else { return }
        onSend(OuroComposerMetrics.outgoing(text))
        sent += 1
    }

    @ViewBuilder
    private func button(_ palette: OuroComposerPalette) -> some View {
        let enabled = showsStop || canSend
        Button {
            if showsStop { onStop?() } else { send() }
        } label: {
            Image(systemName: showsStop ? "stop.fill" : "arrow.up")
                .font(.body.weight(.bold))
                .dynamicTypeSize(...OuroComposerMetrics.largestSymbol)
                .foregroundStyle(Color(showsStop ? palette.stopLabel : palette.sendLabel))
                .frame(width: OuroComposerMetrics.buttonSide, height: OuroComposerMetrics.buttonSide)
                .background(Color(showsStop ? palette.stopFill : palette.sendFill), in: Circle())
                .opacity(enabled ? 1 : 0.4)
                .frame(minWidth: OuroComposerMetrics.minHeight(.current), minHeight: OuroComposerMetrics.minHeight(.current))
                .contentShape(Rectangle())
        }
        .buttonStyle(.ouroPress)
        .disabled(!enabled)
        .accessibilityLabel(Text(showsStop ? OuroComposerMetrics.stopLabel : OuroComposerMetrics.sendLabel))
        .accessibilityHint(Text(showsStop ? "" : sendDisabledReason ?? ""))
    }
}

extension OuroComposer where Actions == EmptyView, Attachments == EmptyView {
    public init(
        _ label: String,
        text: Binding<String>,
        placeholder: String = OuroComposerMetrics.defaultPlaceholder,
        sendOn: OuroComposerSendKey = .enter,
        sendDisabledReason: String? = nil,
        isResponding: Bool = false,
        onStop: (() -> Void)? = nil,
        onSend: @escaping (String) -> Void
    ) {
        self.init(label, text: text, placeholder: placeholder, sendOn: sendOn, sendDisabledReason: sendDisabledReason, isResponding: isResponding, onStop: onStop, onSend: onSend) { EmptyView() } attachments: { EmptyView() }
    }
}

/// Probe only.
struct ProbeShape<S: Shape>: ViewModifier {
    let shape: S
    func body(content: Content) -> some View {
        switch UserDefaults.standard.string(forKey: "pShape") {
        case "rect": content.contentShape(Rectangle())
        case "none": content
        default: content.contentShape(shape)
        }
    }
}
func probeRing() -> Bool { UserDefaults.standard.string(forKey: "pRing") == "on" }
func probeBack() -> Bool { UserDefaults.standard.string(forKey: "pBack") != "off" }
