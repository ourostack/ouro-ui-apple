import OuroHX
import SwiftUI

final class ItemsGalleryPage: GalleryComponentPage {
    override class var page: String { "items" }
    override class var title: String { "Items" }
    override class var aliases: [String] { ["item"] }
    @MainActor override class var content: AnyView { AnyView(ItemsPage()) }
}

/// Rows as an app uses them: a divided group with an icon tile, a picture, actions, content and a pressable row, an
/// outlined row on its own, an ordered group, an empty one, and rows in colours of the app's own. `-demo filled` puts
/// those first.
struct ItemsPage: View {
    @Environment(\.ouroToast) private var toast

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if filledFirst { filled }
            OuroItemGroup("Recipes") {
                OuroItem("Braised short ribs", description: "3 hours, serves six", systemImage: "flame") {
                    OuroBadge("New", tone: .primary, variant: .soft)
                }
                OuroItem("Lemon orzo", description: "25 minutes", mediaSize: .md) {
                    LinearGradient(colors: [.yellow, .orange], startPoint: .topLeading, endPoint: .bottomTrailing)
                } actions: {
                    OuroButton("Cook", variant: .outline, size: .sm) { toast("Cooking lemon orzo", tone: .success) }
                }
                OuroItem("Black bean soup", description: "40 minutes", onPress: { toast("Opening black bean soup") }) {
                    OuroButton("Save", variant: .outline, size: .sm) { toast("Saved the soup", tone: .success) }
                }
                OuroItem("Miso soup", description: "15 minutes", mediaSize: .md, onPress: { toast("Opening miso soup") }) {
                    LinearGradient(colors: [.orange, .brown], startPoint: .topLeading, endPoint: .bottomTrailing)
                } actions: {
                    Menu {
                        Button("Share") { toast("Sharing the miso soup") }
                    } label: {
                        Text("More").frame(minWidth: 44, minHeight: 44)
                    }
                }
            }
            OuroItemGroup("Tonight") {
                OuroItem("Lentil soup", description: "30 minutes", systemImage: "leaf", onPress: { toast("Opening lentil soup") }) {
                    OuroBadge("Vegan", tone: .success, variant: .soft)
                    OuroButton("Like", variant: .soft, size: .sm) { toast("Liked the soup", tone: .success) }
                } actions: {
                    OuroButton("Plan", variant: .outline, size: .sm) { toast("Planned the soup", tone: .success) }
                }
            }
            OuroItemGroup("Shopping list", variant: .outline) {
                OuroItem("Flour", description: "1 kg", size: .sm)
                OuroItem("Lemons", description: "4", size: .sm)
            }
            OuroItem("Pantry", description: "12 items", systemImage: "basket", variant: .outline, onPress: { toast("Opening the pantry") }) {
                OuroBadge("Low", tone: .primary, variant: .soft)
                OuroButton("Restock", variant: .outline, size: .sm) { toast("Restocking") }.disabled(true)
            }
            OuroItemGroup("Steps", ordered: true) {
                OuroItem("Toast the orzo in butter", size: .sm)
                OuroItem("Add the stock and simmer", size: .sm)
            }
            OuroItemGroup("Cookbooks", empty: "No cookbooks yet.") {}
            if !filledFirst { filled }
        }
    }

    private var filledFirst: Bool { UserDefaults.standard.string(forKey: "demo") == "filled" }

    /// The same colours in light and dark: the words are black on the first and white on the second, and a surface swaps the two.
    private var filled: some View {
        OuroItemGroup("Friends", variant: .plain) {
            OuroItem("Maya", description: "6 minutes ago", fill: "#4eac63", mediaSize: .icon, onPress: { toast("Opening Maya") }) {
                Text("🐸")
            } actions: {
                OuroButton(name: "React", variant: .soft, shape: .pill) { toast("Reacted to Maya") } label: { Image(systemName: "face.smiling") }
            }
            OuroItem("Leo", description: "2 hours ago", systemImage: "leaf", fill: "#51554d") {
                OuroCard(size: .sm) {
                    Text("Best ramen this week.")
                    OuroBadge("Spicy")
                    OuroButton("Cheer", variant: .outline, size: .sm) { toast("Cheered Leo") }
                }
            } actions: { EmptyView() }
        }
    }
}
