import OuroHX
import SwiftUI

final class KeyboardFieldsGalleryPage: GalleryComponentPage {
    override class var page: String { "keyboardfields" }
    override class var title: String { "Fields and the keyboard" }
    override class var aliases: [String] { ["keyboardfield", "keyboard-fields"] }
    @MainActor override class var content: AnyView { AnyView(KeyboardFieldsPage()) }
}

/// Fields low on a page that scrolls, where the keyboard comes up over them: a medium one with a description and a
/// large one with an error.
struct KeyboardFieldsPage: View {
    @OuroKeptState private var email = ""
    @OuroKeptState private var servings = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Color.clear.frame(height: 320)
            OuroTextField("Email", text: $email, placeholder: "you@example.com", description: "We send your recipes here.", type: .email)
            OuroTextField("Servings", text: $servings, error: "Say how many it serves.", size: .lg)
                // As an app names a field for its own tests: the check must still find what it paints.
                .accessibilityIdentifier("keyboard.servings")
            // Room to scroll the last field clear.
            Color.clear.frame(height: 320)
        }
    }
}
