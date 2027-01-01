public import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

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
    /// What `OuroCodeCleaner` last left in the box, which `onChange` has nothing to add to: a binding that hasn't kept the code
    /// yet would complete it twice.
    @State private var cleaned: String?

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
            // Both read what is there now: a key typed since the change that started them has already changed it.
            .onChange(of: typed) {
                guard typed != cleaned else { return }
                let code = take(typed)
                if code != typed { typed = code }
            }
            .onChange(of: text) {
                let code = Self.digits(in: text, length: length)
                if code != typed { typed = code }
            }
            #if os(iOS) || os(visionOS)
            .background(OuroCodeCleaner { now in
                let shown = take(now)
                cleaned = shown
                return shown
            })
            #endif
    }

    /// Tells the app the code in `now`, and answers what the box should show for it.
    private func take(_ now: String) -> String {
        let before = Self.digits(in: text, length: length)
        let code = Self.code(typed: now, before: before, length: length)
        if code != text { text = code }
        guard code != before, code.count == length else { return code }
        onValueComplete?(code)
        // An app that clears a wrong code right here can leave `text` as it was before, which `onChange` never sees.
        return Self.digits(in: text, length: length)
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

#if os(iOS) || os(visionOS)
/// Cleans the text field in front of it during the key press that changed it. SwiftUI writes a changed `text` to the field a
/// moment later, over any key typed in between, so a letter taken out that way could take the next digit with it (#977).
private struct OuroCodeCleaner: UIViewRepresentable {
    /// Given what the field holds, answers what it should show.
    let take: (String) -> String

    func makeUIView(context: Context) -> Cleaner { Cleaner() }
    func updateUIView(_ view: Cleaner, context: Context) { view.take = take }

    final class Cleaner: UIView {
        var take: (String) -> String = { $0 }

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
            NotificationCenter.default.addObserver(self, selector: #selector(changed), name: UITextField.textDidChangeNotification, object: nil)
        }

        required init?(coder: NSCoder) { nil }

        @objc private func changed(_ note: Notification) {
            guard let field = note.object as? UITextField, field === own else { return }
            let now = field.text ?? "", shown = take(now)
            guard shown != now else { return }
            // The digits after the caret stay after it.
            let caret = field.selectedTextRange?.end ?? field.endOfDocument
            let rest = field.textRange(from: caret, to: field.endOfDocument).flatMap(field.text(in:)) ?? ""
            let after = OuroOtpField.digits(in: rest, length: shown.count).count
            field.text = shown
            if let place = field.position(from: field.endOfDocument, offset: -after) {
                field.selectedTextRange = field.textRange(from: place, to: place)
            }
            field.sendActions(for: .editingChanged)
        }

        /// The code field this was drawn behind: the one in the nearest view that has one here. Looked for from the window down, a
        /// sheet's field over this one would do too.
        private var own: UITextField? {
            sequence(first: self as UIView, next: \.superview).lazy.compactMap(code).first
        }

        private func code(in view: UIView) -> UITextField? {
            if let field = view as? UITextField {
                let middle = convert(CGPoint(x: field.bounds.midX, y: field.bounds.midY), from: field)
                return field.textContentType == .oneTimeCode && bounds.contains(middle) ? field : nil
            }
            return view.subviews.lazy.compactMap(code).first
        }
    }
}
#endif
