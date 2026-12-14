public import SwiftUI

/// Metrics ``OuroField`` and the controls built on it share, as data.
public enum OuroFieldMetrics {
    /// The gap between the label, description, control and error, as web's `Field`.
    public static let spacing: CGFloat = 6

    /// A control's name for VoiceOver: its label, with `required` when the field is.
    public static func name(_ label: String, required: Bool) -> String { required ? "\(label), required" : label }

    /// What VoiceOver reads after the control's name: its error, then its description, so a person hears why a field is
    /// invalid before they change it (web's `aria-describedby`). Nil when there is neither.
    public static func hint(description: String?, error: String?) -> String? {
        OuroTextFieldMetrics.hint(description: description, error: error)
    }

    /// Whether `error` marks the field invalid: any text. An empty string means valid, as on web.
    public static func isInvalid(_ error: String?) -> Bool { !(error ?? "").isEmpty }
}

/// Ouro HX's field: a label above that stays, a description under it, your control, and an error that says what is
/// wrong, web's `Field`. Every Ouro form control is built on it; use it yourself to give another control, such as a
/// `DatePicker` or a stepper, the same label, description and error.
///
/// ```swift
/// OuroField("Servings", description: "How many people it feeds.", error: servingsError, required: true) {
///     Stepper("\(servings)", value: $servings, in: 1...24)
/// }
/// ```
///
/// The order is fixed: label, description, control, error. VoiceOver names the control by the label (with
/// "required"), then reads its error and description as its hint, and the visible texts are hidden from it so nothing
/// is read twice. Disable the field, and the control in it, with `.disabled(_:)`.
public struct OuroField<Content: View>: View {
    let label: String
    let description: String?
    let error: String?
    let required: Bool
    let hideLabel: Bool
    let content: Content
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var isEnabled

    public init(
        _ label: String,
        description: String? = nil,
        error: String? = nil,
        required: Bool = false,
        hideLabel: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        OuroAccessibleName.check(label, as: "OuroField's label")
        self.label = label
        self.description = description
        self.error = error
        self.required = required
        self.hideLabel = hideLabel
        self.content = content()
    }

    public var body: some View {
        let palette = OuroTextFieldPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        VStack(alignment: .leading, spacing: OuroFieldMetrics.spacing) {
            if !hideLabel {
                OuroFieldLabel(label: label, required: required, palette: palette)
            }
            if let description, !description.isEmpty {
                Text(description)
                    .font(.footnote)
                    .foregroundStyle(Color(palette.description))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
            }
            content
                .accessibilityLabel(Text(OuroFieldMetrics.name(label, required: required)))
                .accessibilityHint(OuroFieldMetrics.hint(description: description, error: error).map { Text($0) } ?? Text(""))
            OuroFieldError(error: error, palette: palette)
        }
        .opacity(isEnabled ? 1 : 0.5)
    }
}

/// A field's label with its required marker, hidden from VoiceOver because the control carries the name.
struct OuroFieldLabel: View {
    let label: String
    let required: Bool
    let palette: OuroTextFieldPalette

    var body: some View {
        (Text(label) + Text(required ? " *" : "").foregroundStyle(Color(palette.error)))
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Color(palette.label))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityHidden(true)
    }
}

/// A field's error, with an icon so colour is not the only sign, hidden from VoiceOver because the control's hint
/// carries it.
struct OuroFieldError: View {
    let error: String?
    let palette: OuroTextFieldPalette

    var body: some View {
        if OuroFieldMetrics.isInvalid(error), let error {
            Label { Text(error) } icon: { Image(systemName: "exclamationmark.circle") }
                .font(.footnote)
                .foregroundStyle(Color(palette.error))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
        }
    }
}
