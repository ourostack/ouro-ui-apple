import OuroHX
import SwiftUI

final class TabsGalleryPage: GalleryComponentPage {
    override class var page: String { "tabs" }
    override class var title: String { "Tabs" }
    @MainActor override class var content: AnyView { AnyView(TabsPage()) }
}

struct TabsPage: View {
    @State private var tab = "ingredients"

    var body: some View {
        OuroTabs("Recipe", selection: $tab, tabs: [
            OuroTab("Ingredients", value: "ingredients"),
            OuroTab("Method", value: "method"),
            OuroTab("Notes", value: "notes", disabled: true),
        ]) { value in
            Text(value == "ingredients" ? "Two lemons, a cup of orzo." : "Boil, drain, toss.")
                .font(.body)
        }
    }
}
