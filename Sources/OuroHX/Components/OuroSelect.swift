public import SwiftUI

/// One choice in an ``OuroSelect``.
public struct OuroSelectOption<Value: Hashable>: Identifiable {
    public let value: Value
    public let label: String
    public let disabled: Bool
    public var id: Value { value }

    public init(_ label: String, value: Value, disabled: Bool = false) {
        OuroAccessibleName.check(label, as: "OuroSelectOption's label")
        self.value = value
        self.label = label
        self.disabled = disabled
    }
}

/// Metrics every ``OuroSelect`` shares, as data.
public enum OuroSelectMetrics {
    /// What the box says while nothing is chosen and the app gave no placeholder.
    public static let defaultPlaceholder = "Select"
    /// What VoiceOver reads as the value while nothing is chosen.
    public static let emptyValue = "No selection"
    /// The box is a text field's: its height, padding, corner and edge come from ``OuroTextFieldMetrics``.
    public static let minimumHeight = OuroTextFieldMetrics.minimumHeight(.md)

    /// The words the box shows: the chosen option's label, or the placeholder.
    public static func shown<Value: Hashable>(_ selection: Value?, options: [OuroSelectOption<Value>], placeholder: String?) -> String {
        options.first { $0.value == selection }?.label ?? placeholder ?? defaultPlaceholder
    }

    /// What VoiceOver reads as the value: the chosen option's label, or ``emptyValue``.
    public static func value<Value: Hashable>(_ selection: Value?, options: [OuroSelectOption<Value>]) -> String {
        options.first { $0.value == selection }?.label ?? emptyValue
    }
}

/// Ouro HX's select: a labeled list of choices that opens as the system's own menu from a box drawn like
/// ``OuroTextField``'s, web's `Select`.
///
/// ```swift
/// OuroSelect("Course", selection: $course, placeholder: "Choose a course", options: [
///     OuroSelectOption("Starter", value: Course.starter),
///     OuroSelectOption("Main", value: Course.main),
/// ])
/// ```
///
/// The label, description and error are ``OuroField``'s. Choosing plays a selection tick. VoiceOver names the box by
/// its label (with required), reads the chosen option (or "No selection") as its value, then its error and
/// description, as a button that opens a menu. A `Binding<Value>` that is never empty works too; with a
/// `Binding<Value?>`, nothing is chosen until the person chooses. Disable it with `.disabled(_:)`.
public struct OuroSelect<Value: Hashable>: View {
    let label: String
    @Binding var selection: Value?
    let options: [OuroSelectOption<Value>]
    let placeholder: String?
    let description: String?
    let error: String?
    let required: Bool
    let hideLabel: Bool
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    public init(
        _ label: String,
        selection: Binding<Value?>,
        placeholder: String? = nil,
        description: String? = nil,
        error: String? = nil,
        required: Bool = false,
        hideLabel: Bool = false,
        options: [OuroSelectOption<Value>]
    ) {
        OuroAccessibleName.check(label, as: "OuroSelect's label")
        self.label = label
        self._selection = selection
        self.options = options
        self.placeholder = placeholder
        self.description = description
        self.error = error
        self.required = required
        self.hideLabel = hideLabel
    }

    /// A select that always has a choice.
    public init(
        _ label: String,
        selection: Binding<Value>,
        description: String? = nil,
        error: String? = nil,
        required: Bool = false,
        hideLabel: Bool = false,
        options: [OuroSelectOption<Value>]
    ) {
        self.init(
            label,
            selection: Binding<Value?>(get: { selection.wrappedValue }, set: { if let v = $0 { selection.wrappedValue = v } }),
            description: description,
            error: error,
            required: required,
            hideLabel: hideLabel,
            options: options
        )
    }

    private var invalid: Bool { OuroFieldMetrics.isInvalid(error) }

    public var body: some View {
        let palette = OuroTextFieldPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        let shape = RoundedRectangle(cornerRadius: theme.radius(OuroTextFieldMetrics.radius), style: .continuous)
        let chosen = options.contains { $0.value == selection }
        VStack(alignment: .leading, spacing: OuroFieldMetrics.spacing) {
            if !hideLabel { OuroFieldLabel(label: label, required: required, palette: palette) }
            if let description, !description.isEmpty {
                Text(description).font(.footnote).foregroundStyle(Color(palette.description))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
            }
            Menu {
                Picker(label, selection: $selection) {
                    ForEach(options) { option in
                        Text(option.label).tag(Optional(option.value)).disabled(option.disabled)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                HStack(spacing: 8) {
                    Text(OuroSelectMetrics.shown(selection, options: options, placeholder: placeholder))
                        .font(.body)
                        .foregroundStyle(Color(chosen ? palette.text : palette.placeholder))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color(palette.description))
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, OuroTextFieldMetrics.horizontalPadding)
                .padding(.vertical, 8)
                .frame(minHeight: OuroSelectMetrics.minimumHeight)
                .background(shape.fill(Color(palette.surface)))
                .overlay { shape.strokeBorder(Color(invalid ? palette.invalidEdge : palette.edge), lineWidth: invalid ? OuroTextFieldMetrics.edgeWidth * 2 : OuroTextFieldMetrics.edgeWidth) }
                .contentShape(Rectangle()) // not the outline (#606)
            }
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .ouroHaptic(.selected, trigger: selection)
            .accessibilityLabel(Text(OuroFieldMetrics.name(label, required: required)))
            .accessibilityValue(Text(OuroSelectMetrics.value(selection, options: options)))
            .accessibilityHint(OuroFieldMetrics.hint(description: description, error: error).map { Text($0) } ?? Text(""))
            OuroFieldError(error: error, palette: palette)
        }
        .opacity(isEnabled ? 1 : 0.5)
    }
}
