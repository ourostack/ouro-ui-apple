public import SwiftUI

/// The resolved colours of a switch as seen. Its label, description and error read at 5:1 on the page (7:1 under
/// increased contrast), core claim `contrast.text`; its track and thumb are graphics, so each reads at 3:1 against what
/// it sits on (WCAG 1.4.11), in both states.
public struct OuroSwitchPalette: Sendable {
    public var label: Color.Resolved
    public var description: Color.Resolved
    public var error: Color.Resolved
    /// The on track: the primary fill.
    public var onTrack: Color.Resolved
    /// The thumb on the on track.
    public var onThumb: Color.Resolved
    /// The off track's edge, and the thumb on it.
    public var offEdge: Color.Resolved
    public var offThumb: Color.Resolved
    public var invalidEdge: Color.Resolved
    public var ring: Color.Resolved
    public var surface: Color.Resolved

    public init(style: OuroHXStyle) {
        let c = style.colors
        let page = OuroInk.r(c.background)
        let line = style.contrast == .increased ? OuroColor.increasedLineContrast : 3
        surface = page
        label = OuroInk.readable(OuroInk.r(c.foreground), on: page, style)
        description = OuroInk.readable(OuroInk.r(c.mutedForeground), on: page, style)
        error = OuroInk.readable(OuroInk.r(c.destructive), on: page, style)
        onTrack = OuroColor.push(OuroInk.r(c.primary), against: page, to: line)
        onThumb = OuroColor.push(OuroInk.r(c.primaryForeground), against: onTrack, to: line)
        offEdge = OuroColor.push(OuroInk.r(c.mutedForeground), against: page, to: line)
        offThumb = offEdge
        invalidEdge = OuroColor.push(OuroInk.r(c.destructive), against: page, to: line)
        ring = OuroColor.push(OuroInk.r(c.ring), against: page, to: line)
    }
}

/// Metrics every ``OuroSwitch`` shares, as data.
public enum OuroSwitchMetrics {
    /// The track's size: 52 by 32 to touch (Apple's own switch is 51 by 31), 40 by 24 with a pointer.
    public static func trackSize(_ input: OuroInput) -> CGSize { input == .touch ? CGSize(width: 52, height: 32) : CGSize(width: 40, height: 24) }
    /// The gap between the thumb and the track's edge.
    public static let thumbInset: CGFloat = 3
    /// How much wider the thumb grows while pressed: it stretches toward where it is going, as web's does.
    public static let pressStretch: CGFloat = 4
    /// The row's least height: the touch target (core claim `target.touch`) to touch.
    public static func rowMinHeight(_ input: OuroInput) -> CGFloat { input == .touch ? 44 : 24 }
    /// The gap between the label and the track.
    public static let gap: CGFloat = 12

    /// The thumb's diameter.
    public static func thumbSide(_ input: OuroInput) -> CGFloat {
        let track = trackSize(input)
        return track.height - thumbInset * 2
    }

    /// How far the thumb's centre sits from the track's middle: toward the end when on.
    public static func thumbOffset(isOn: Bool, input: OuroInput, pressed: Bool, reduceMotion: Bool) -> CGFloat {
        let track = trackSize(input)
        let width = thumbWidth(input: input, pressed: pressed, reduceMotion: reduceMotion)
        let travel = track.width - thumbInset * 2 - width
        return isOn ? travel / 2 : -travel / 2
    }

    /// The thumb's width: its diameter, plus ``pressStretch`` while pressed (none under Reduce Motion).
    public static func thumbWidth(input: OuroInput, pressed: Bool, reduceMotion: Bool) -> CGFloat {
        thumbSide(input) + (pressed && !reduceMotion ? pressStretch : 0)
    }

    /// What VoiceOver reads as its state.
    public static func value(isOn: Bool) -> String { isOn ? "On" : "Off" }

    /// The focus ring, as the checkbox's.
    public static let focusRingWidth = OuroChoiceMetrics.focusRingWidth
    public static let focusRingOffset = OuroChoiceMetrics.focusRingOffset
}

/// Ouro HX's switch: a setting that takes effect at once, with its label to the right, web's `Switch`.
///
/// ```swift
/// @State private var backups = true
/// OuroSwitch("Nightly backups", isOn: $backups, description: "At 2 a.m.")
/// OuroSwitch("Wi-Fi", isOn: $wifi, hideLabel: true)
/// ```
///
/// Use ``OuroCheckbox`` instead for a choice that applies when a form is submitted. The whole row is its target, at
/// least 44 points tall to touch. The thumb slides on core's spring and stretches while pressed (it only slides under
/// Reduce Motion), with a light tap to feel (`turned`). VoiceOver hears the label (with required), "On" or "Off", and
/// the error and description as its hint, as a toggle. Disable it with `.disabled(_:)`.
public struct OuroSwitch: View {
    let label: String
    @Binding var isOn: Bool
    let description: String?
    let error: String?
    let required: Bool
    let hideLabel: Bool
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ label: String, isOn: Binding<Bool>, description: String? = nil, error: String? = nil, required: Bool = false, hideLabel: Bool = false) {
        OuroAccessibleName.check(label, as: "OuroSwitch's label")
        self.label = label
        self._isOn = isOn
        self.description = description
        self.error = error
        self.required = required
        self.hideLabel = hideLabel
    }

    public var body: some View {
        let palette = OuroSwitchPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        Button {
            isOn.toggle()
        } label: {
            HStack(alignment: .top, spacing: OuroSwitchMetrics.gap) {
                if !hideLabel {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(label).foregroundStyle(Color(palette.label))
                            if required { Text("*").foregroundStyle(Color(palette.error)) }
                        }
                        .font(.body)
                        if let description, !description.isEmpty {
                            Text(description).font(.subheadline).foregroundStyle(Color(palette.description))
                        }
                        if OuroFieldMetrics.isInvalid(error), let error {
                            Text(error).font(.subheadline).foregroundStyle(Color(palette.error))
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                OuroSwitchTrack(isOn: isOn, invalid: OuroFieldMetrics.isInvalid(error))
            }
            .frame(minHeight: OuroSwitchMetrics.rowMinHeight(.current))
            .contentShape(Rectangle())
        }
        .buttonStyle(OuroSwitchPressStyle())
        .ouroKeyStop(.none, keys: [.space]) { isOn.toggle() }
        .focusEffectDisabled()
        .opacity(isEnabled ? 1 : 0.5)
        .animation(OuroMotion.animation(.fast, reduceMotion: reduceMotion), value: isEnabled)
        .ouroHaptic(.turned, trigger: isOn)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(OuroFieldMetrics.name(label, required: required)))
        .accessibilityValue(Text(OuroSwitchMetrics.value(isOn: isOn)))
        .accessibilityHint(OuroFieldMetrics.hint(description: description, error: error).map { Text($0) } ?? Text(""))
        .accessibilityAddTraits(.isToggle)
        .ouroAssistivePresses { if isEnabled { isOn.toggle() } }
    }
}

/// The switch's track and thumb, with the press and focus ring. Decoration to VoiceOver: the row says its state.
struct OuroSwitchTrack: View {
    let isOn: Bool
    let invalid: Bool
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isFocused) private var isFocused
    @Environment(\.ouroStopFocused) private var stopFocused
    @Environment(\.ouroSwitchPressed) private var pressed

    var body: some View {
        let palette = OuroSwitchPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        let input = OuroInput.current
        let size = OuroSwitchMetrics.trackSize(input)
        let side = OuroSwitchMetrics.thumbSide(input)
        let width = OuroSwitchMetrics.thumbWidth(input: input, pressed: pressed, reduceMotion: reduceMotion)
        let track = Capsule(style: .continuous)
        let ring = OuroSwitchMetrics.focusRingOffset + OuroSwitchMetrics.focusRingWidth / 2
        ZStack {
            track.fill(isOn ? Color(palette.onTrack) : .clear)
            track.strokeBorder(Color(invalid ? palette.invalidEdge : (isOn ? palette.onTrack : palette.offEdge)), lineWidth: 1.5)
            Capsule(style: .continuous)
                .fill(Color(isOn ? palette.onThumb : palette.offThumb))
                .frame(width: width, height: side)
                .offset(x: OuroSwitchMetrics.thumbOffset(isOn: isOn, input: input, pressed: pressed, reduceMotion: reduceMotion))
        }
        .frame(width: size.width, height: size.height)
        .animation(OuroMotion.animation(.spring, reduceMotion: reduceMotion), value: isOn)
        .animation(OuroMotion.animation(pressed ? .pressIn : .pressOut, reduceMotion: reduceMotion), value: pressed)
        .overlay {
            if ouroShowsRing(focused: isFocused || stopFocused) {
                Capsule(style: .continuous)
                    .stroke(Color(palette.ring), lineWidth: OuroSwitchMetrics.focusRingWidth)
                    .padding(-ring)
            }
        }
        .accessibilityHidden(true)
    }
}

extension EnvironmentValues {
    /// Whether the row an ``OuroSwitch`` sits in is pressed, so its thumb stretches.
    @Entry var ouroSwitchPressed = false
}

private struct OuroSwitchPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.environment(\.ouroSwitchPressed, configuration.isPressed)
    }
}
