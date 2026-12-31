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
        } actions: {
            OuroButton("Done") { showing = false }
        }
        .ouroConfirmDialog("Delete recipe?", isPresented: $confirming, description: "This can't be undone.", confirmLabel: "Delete", tone: .destructive) {
            deleted = true
        }
    }
}

/// Dialogs over the whole screen, as an app presents them from its root (the page's own sit in its scroll view), for
/// #894's tests: `-rootDialog long` opens one with a field and more words than a phone on its side has room for,
/// `short` the same with one line, and `confirm` a question. `-rootDialogToasts 2` sends that many toasts first, two
/// seconds ahead. Nothing in the gallery opens them without the flag.
struct RootDialogs: ViewModifier {
    private static let kind = UserDefaults.standard.string(forKey: "rootDialog")
    @State private var editing = false
    @State private var confirming = false
    @State private var deleting = false
    @State private var note = ""
    @State private var answer = ""
    @Environment(\.ouroToast) private var toast

    func body(content: Content) -> some View {
        if let kind = Self.kind {
            content
                .overlay(alignment: .bottom) { Text(answer).accessibilityIdentifier("rootDialog.answer") }
                .ouroDialog("Edit note", isPresented: $editing, description: "It shows on the recipe.", onClose: { _ in answer = "Closed" }) {
                    OuroTextField("Note", text: $note)
                    if kind == "long" {
                        ForEach(1..<7) { Text("Step \($0): stir it slowly and taste it often, then let it rest.") }
                    }
                    if kind == "nested" {
                        OuroButton("Delete note", tone: .destructive, variant: .outline) { deleting = true }
                            .ouroConfirmDialog("Delete this note?", isPresented: $deleting, description: "It can't come back.", confirmLabel: "Delete", tone: .destructive) {
                                answer = "Note deleted"
                                editing = false
                            }
                    }
                    Text("Last line.")
                } actions: {
                    OuroButton("Discard", tone: .secondary, variant: .outline) { answer = "Discarded"; editing = false }
                    OuroButton("Save") { answer = "Saved"; editing = false }
                }
                .ouroConfirmDialog("Delete this cookbook?", isPresented: $confirming, description: "Its recipes stay in your library, and anyone you shared it with loses it.", confirmLabel: "Delete", tone: .destructive) {
                    answer = "Deleted"
                }
                .task {
                    let toasts = UserDefaults.standard.integer(forKey: "rootDialogToasts")
                    for name in ["Soup moved", "Stew moved", "Recipe moved"].suffix(toasts) { toast(name, action: OuroToastAction("Undo") {}) }
                    if toasts > 0 { try? await Task.sleep(for: .seconds(2)) }
                    if kind == "confirm" { confirming = true } else { editing = true }
                }
        } else {
            content
        }
    }
}
