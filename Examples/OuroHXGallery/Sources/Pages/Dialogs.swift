import OuroHX
import SwiftUI

final class DialogsGalleryPage: GalleryComponentPage {
    override class var page: String { "dialogs" }
    override class var title: String { "Dialogs" }
    override class var aliases: [String] { ["dialog", "confirmdialog"] }
    @MainActor override class var content: AnyView { AnyView(DialogsPage()) }
}

struct DialogsPage: View {
    @State private var showing = false
    @State private var confirming = false
    @State private var deleted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            OuroButton("Rename recipe", variant: .outline) { showing = true }
            OuroButton("Delete recipe", tone: .destructive, variant: .soft) { confirming = true }
            if deleted { Text("Recipe deleted.") }
        }
        .frame(maxWidth: .infinity, minHeight: 480, alignment: .topLeading)
        .ouroDialog("Rename recipe", isPresented: $showing, description: "Pick a name you will find again.") {
            Text("Lemon orzo")
            // For the UI test that opens a dialog over this one.
            if UserDefaults.standard.bool(forKey: "dialogOverDialog") { OuroButton("Delete instead", variant: .outline) { confirming = true } }
        } actions: {
            OuroButton("Done") { showing = false }
        }
        .ouroConfirmDialog("Delete recipe?", isPresented: $confirming, description: "This can't be undone.", confirmLabel: "Delete", tone: .destructive) {
            deleted = true
        }
    }
}
