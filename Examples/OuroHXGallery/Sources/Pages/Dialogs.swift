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
/// `short` the same with one line, and `confirm` a question. `nested` has a button that asks a short question over the
/// dialog, `nestedLong` one low in a long dialog that asks a long question, `editor` a field of many lines in a dialog
/// that fits, `sheet` the question over a sheet 280 points tall, and `cover` over a full-screen cover. `ouroSheet` asks it from inside a short Ouro sheet, and `sheetNote` has a button
/// near the top of a long Ouro sheet that opens a dialog with a field and an editor, and a field
/// at its end beside a button that asks a question and sends a toast two seconds later.
/// `shortPanel` and `confirmPanel` draw what `short` and `confirm` present with nothing to limit it, to compare them with. `-rootDialogToasts 2` sends that many toasts first, two seconds ahead, and `-rootDialogLateToast 8` one
/// eight seconds after the dialog opens, or for `long` after its note says Stir, which stays over a question and otherwise goes after five seconds; `-rootDialogTallToast YES` gives it more to say. Nothing in the gallery opens them without the flag.
struct RootDialogs: ViewModifier {
    private static let kind = UserDefaults.standard.string(forKey: "rootDialog")
    @State private var editing = false
    @State private var confirming = false
    @State private var deleting = false
    @State private var sheet = false
    @State private var cover = false
    @State private var ouroSheet = false
    @State private var noteSheet = false
    @State private var noting = false
    @State private var leaving = false
    @State private var name = ""
    @State private var asking = false
    @State private var note = ""
    @State private var answer = ""
    @State private var steps = (1...30).map { "Line \($0)" }.joined(separator: "\n")
    @Environment(\.ouroToast) private var toast
    @Environment(\.colorScheme) private var scheme
    private static let shares = "Its recipes stay in your library, and anyone you shared it with loses it."

    @ViewBuilder private func panel(_ kind: String) -> some View {
        if kind.hasSuffix("Panel") {
            ZStack {
                Color.black.opacity(OuroDialogMetrics.scrimOpacity(scheme: scheme)).ignoresSafeArea()
                Group {
                    if kind == "confirmPanel" {
                        OuroConfirmDialog("Delete this cookbook?", description: Self.shares, confirmLabel: "Delete", tone: .destructive, onCancel: {}, onConfirm: {})
                    } else {
                        OuroDialog("Edit note", description: "It shows on the recipe.", onClose: {}) {
                            OuroTextField("Note", text: $note)
                            Text("Last line.")
                        } actions: {
                            OuroButton("Discard", tone: .secondary, variant: .outline) {}
                            OuroButton("Save") {}
                        }
                    }
                }
                .padding(OuroDialogMetrics.margin)
            }
        }
    }

    func body(content: Content) -> some View {
        if let kind = Self.kind {
            content
                .overlay { panel(kind) }
                .overlay(alignment: .bottom) { Text(answer).accessibilityIdentifier("rootDialog.answer") }
                .ouroDialog("Edit note", isPresented: $editing, description: "It shows on the recipe.", onClose: { _ in answer = "Closed" }) {
                    OuroTextField("Note", text: $note)
                    if kind == "editor" {
                        TextEditor(text: $steps).frame(height: 120).accessibilityIdentifier("rootDialog.editor")
                    }
                    if kind == "long" || kind == "nestedLong" {
                        ForEach(1..<7) { Text("Step \($0): stir it slowly and taste it often, then let it rest.") }
                    }
                    if kind == "nested" || kind == "nestedLong" {
                        OuroButton("Delete note", tone: .destructive, variant: .outline) { deleting = true }
                            .ouroConfirmDialog("Delete this note?", isPresented: $deleting, description: kind == "nested" ? "It can't come back." : "It can't come back. Everyone you shared the recipe with loses the note too, and so does every cookbook the recipe is in.", confirmLabel: "Delete", tone: .destructive) {
                                answer = "Note deleted"
                                editing = false
                            }
                    }
                    Text("Last line.")
                } actions: {
                    OuroButton("Discard", tone: .secondary, variant: .outline) { answer = "Discarded"; editing = false }
                    OuroButton("Save") { answer = "Saved"; editing = false }
                }
                .ouroConfirmDialog("Delete this cookbook?", isPresented: $confirming, description: Self.shares, confirmLabel: "Delete", tone: .destructive) {
                    answer = "Deleted"
                }
                .sheet(isPresented: $sheet) {
                    Color.clear
                        .ouroConfirmDialog("Delete this cookbook?", isPresented: $asking, description: Self.shares, confirmLabel: "Delete", tone: .destructive) {
                            answer = "Deleted"
                            sheet = false
                        }
                        .task { asking = true }
                        .presentationDetents([.height(280)])
                        .interactiveDismissDisabled()
                }
                #if os(iOS)
                .fullScreenCover(isPresented: $cover) {
                    Color.clear
                        .ouroConfirmDialog("Delete this cookbook?", isPresented: $asking, description: Self.shares, confirmLabel: "Delete", tone: .destructive) {
                            answer = "Deleted"
                            cover = false
                        }
                        .task { asking = true }
                }
                #endif
                .ouroSheet(isPresented: $noteSheet, title: "Recipe") {
                    VStack(alignment: .leading, spacing: 12) {
                        OuroButton("Edit") { noting = true }
                            .ouroDialog("Edit note", isPresented: $noting) {
                                OuroTextField("Note", text: $note)
                                TextEditor(text: $steps).frame(height: 120).accessibilityIdentifier("rootDialog.editor")
                            } actions: {
                                OuroButton("Save") { noting = false }
                            }
                        ForEach(1..<13) { Text("Step \($0): stir it slowly and taste it often.") }
                        HStack(alignment: .bottom, spacing: 8) {
                            OuroTextField("Name", text: $name)
                            OuroButton("Ask") {
                                leaving = true
                                Task {
                                    try? await Task.sleep(for: .seconds(2))
                                    toast("Recipe moved", action: OuroToastAction("Undo") {})
                                }
                            }
                            .ouroConfirmDialog("Leave?", isPresented: $leaving, confirmLabel: "Leave") {}
                        }
                    }
                }
                .ouroSheet(isPresented: $ouroSheet, title: "Cookbook") {
                    Text("Soups and stews.")
                        .frame(maxWidth: .infinity, minHeight: 100, alignment: .topLeading)
                        .ouroConfirmDialog("Delete this cookbook?", isPresented: $asking, description: Self.shares, confirmLabel: "Delete", tone: .destructive) {
                            answer = "Deleted"
                            ouroSheet = false
                        }
                        .task {
                            // Once the sheet has come up.
                            try? await Task.sleep(for: .seconds(1))
                            asking = true
                        }
                }
                .task {
                    let toasts = UserDefaults.standard.integer(forKey: "rootDialogToasts")
                    for name in ["Soup moved", "Stew moved", "Recipe moved"].suffix(toasts) { toast(name, action: OuroToastAction("Undo") {}) }
                    if toasts > 0 { try? await Task.sleep(for: .seconds(2)) }
                    if kind == "sheet" { sheet = true } else if kind == "cover" { cover = true } else if kind == "ouroSheet" { ouroSheet = true } else if kind == "sheetNote" { noteSheet = true } else if kind.hasSuffix("Panel") {} else if kind == "confirm" { confirming = true } else { editing = true }
                    let late = UserDefaults.standard.integer(forKey: "rootDialogLateToast")
                    if late > 0 {
                        // However long it takes to reach the field, the toast comes with the keyboard up.
                        while kind == "long", note != "Stir", !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
                        try? await Task.sleep(for: .seconds(late))
                        let words = UserDefaults.standard.bool(forKey: "rootDialogTallToast") ? "It is in Soups and stews now, with the notes you wrote and the photos you took." : nil
                        toast("Recipe moved", description: words, action: kind == "confirm" ? OuroToastAction("Undo") {} : nil)
                    }
                }
        } else {
            content
        }
    }
}
