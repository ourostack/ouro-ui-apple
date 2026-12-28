public import SwiftUI

/// A one-time code from a text or an email, web's `OtpField`: iOS offers the code above the keyboard as it arrives, and
/// the last digit can send it.
///
/// ```swift
/// OuroOtpField("Sign-in code", text: $code, error: codeError) { code in verify(code) }
/// ```
///
/// It keeps digits only, so a pasted "123 456" works, and writes them to `text` as 0 to 9 whichever script they were
/// typed in. `onValueComplete` runs when typing, pasting or autofill completes the code. It runs again when the person
/// changes the code and completes it again, and never for a code your app sets. After a wrong code, set `error` and
/// either clear `text` or leave it to be corrected.
///
/// It is one field, where web draws a slot for each digit. The number pad has no Return key, so keep a button beside
/// the field for sending the same code again.
public struct OuroOtpField: View {
    let label: String
    @Binding var text: String
    let length: Int
    let placeholder: String?
    let description: String?
    let error: String?
    let required: Bool
    let hideLabel: Bool
    let onValueComplete: ((String) -> Void)?
    /// What the box shows. A binding that filtered on its way in would leave a seventh digit on screen: the filtered
    /// code hasn't changed, so SwiftUI wouldn't redraw the field.
    @State private var typed: String

    public init(
        _ label: String,
        text: Binding<String>,
        length: Int = 6,
        placeholder: String? = nil,
        description: String? = nil,
        error: String? = nil,
        required: Bool = false,
        hideLabel: Bool = false,
        onValueComplete: ((String) -> Void)? = nil
    ) {
        OuroAccessibleName.check(label, as: "OuroOtpField's label")
        precondition(length > 0, "OuroOtpField's length must be at least 1")
        self.label = label
        self._text = text
        self.length = length
        self.placeholder = placeholder
        self.description = description
        self.error = error
        self.required = required
        self.hideLabel = hideLabel
        self.onValueComplete = onValueComplete
        self._typed = State(initialValue: Self.digits(in: text.wrappedValue, length: length))
    }

    public var body: some View {
        OuroTextField(label, text: $typed, placeholder: placeholder, description: description, error: error, size: .lg, required: required, hideLabel: hideLabel)
            .oneTimeCode()
            .onChange(of: typed) { _, now in take(now) }
            .onChange(of: text) { _, now in show(now) }
    }

    private func take(_ now: String) {
        let before = Self.digits(in: text, length: length)
        let code = Self.code(typed: now, before: before, length: length)
        if code != now { typed = code }
        if code != text { text = code }
        guard code != before, code.count == length else { return }
        onValueComplete?(code)
        // An app that clears a wrong code right here can leave `text` as it was before, which `onChange` never sees.
        show(text)
    }

    private func show(_ now: String) {
        let code = Self.digits(in: now, length: length)
        if code != typed { typed = code }
    }

    /// The code once the box holds `typed`. One digit more than a complete code changes nothing, wherever it was typed: cutting
    /// the end off would complete a code nobody was sent.
    static func code(typed: String, before: String, length: Int) -> String {
        let all = digits(in: typed, length: .max)
        return before.count == length && all.count == length + 1 ? before : String(all.prefix(length))
    }

    /// The first `length` digits in `typed`, as 0 to 9.
    static func digits(in typed: String, length: Int) -> String {
        typed.unicodeScalars
            .filter { $0.properties.generalCategory == .decimalNumber }
            .prefix(length)
            .compactMap { $0.properties.numericValue.map { String(Int($0)) } }
            .joined()
    }
}
