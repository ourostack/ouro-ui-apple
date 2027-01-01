import OuroHX
import SwiftUI

final class TextFieldsGalleryPage: GalleryComponentPage {
    override class var page: String { "textfields" }
    override class var title: String { "Text fields" }
    override class var aliases: [String] { ["textfield", "text-field"] }
    @MainActor override class var content: AnyView { AnyView(TextFieldsPage()) }
}

/// Text fields as an app's sign-in and editor screens use them: an email with a description, a password, a field
/// with an error, a search with a clear button, a large field, a plain one in the app's own frame and a disabled one.
struct TextFieldsPage: View {
    @OuroKeptState private var email = "cook@example.com"
    @OuroKeptState private var password = "lemon-orzo"
    @OuroKeptState private var title = ""
    @OuroKeptState private var query = "orzo"
    @OuroKeptState private var servings = "6"
    @OuroKeptState private var note = ""
    @Environment(\.ouroColors) private var colors

    var body: some View {
        if UserDefaults.standard.bool(forKey: "emptyFields") { EmptyFields() } else { fields }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 20) {
            OuroTextField("Email", text: $email, placeholder: "you@example.com", description: "We send your recipes here.", type: .email, required: true)
            OuroTextField("Password", text: $password, type: .password)
            OuroTextField("Recipe title", text: $title, placeholder: "Lemon orzo with peas", error: title.isEmpty ? "Give the recipe a title." : nil, required: true)
            OuroTextField("Search recipes", text: $query, placeholder: "Search recipes", type: .search, hideLabel: true, clearable: true)
            OuroTextField("Servings", text: $servings, size: .lg)
            HStack(spacing: 8) {
                OuroTextField("Note to self", text: $note, placeholder: "Oven runs hot", variant: .plain, hideLabel: true)
                OuroButton("Add", variant: .soft, size: .sm) { note = "" }
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 12)
            .background(colors.card, in: .rect(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(colors.border))
            OuroTextField("Kitchen name", text: .constant("Ari's kitchen"), description: "Set by your household.")
                .disabled(true)
            #if os(iOS)
            GalleryFocusLog()
            #endif
        }
    }
}

/// With `-emptyFields 1`, every kind of field with nothing typed, so a test can measure each one's example (#882).
private struct EmptyFields: View {
    @State private var typed = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OuroTextField("Plain", text: $typed, placeholder: "Harbour", variant: .plain)
            OuroTextField("Outlined", text: $typed, placeholder: "Harbour")
            OuroTextField("Large", text: $typed, placeholder: "Harbour", size: .lg)
            OuroTextField("Secret", text: $typed, placeholder: "Harbour", type: .password)
            OuroTextField("Find", text: $typed, placeholder: "Harbour", type: .search)
            OuroTextField("Bare", text: $typed)
            OuroTextField("Hidden", text: $typed, hideLabel: true)
            OuroOtpField("Code", text: $typed, placeholder: "000000") { _ in }
            OuroComposer("Message", text: $typed, placeholder: "Harbour") { _ in }
        }
    }
}

#if os(iOS)
/// With `-focusLog 1`, the fields that have taken the keyboard, in order, for the Tab test: a simulator can move focus by
/// none, one or two fields for one simulated press (#337), so the test reads where focus went, not what a press did.
private struct GalleryFocusLog: View {
    @State private var fields: [String] = []

    var body: some View {
        if UserDefaults.standard.bool(forKey: "focusLog") {
            Text("Focused: " + fields.joined(separator: " > "))
                .font(.caption)
                .accessibilityIdentifier("gallery.focus-log")
                .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
                    guard let field = (note.object as? UIView)?.accessibilityLabel, field != fields.last else { return }
                    fields.append(field)
                }
        }
    }
}
#endif
