import OuroHX
import SwiftUI

final class TableGalleryPage: GalleryComponentPage {
    override class var page: String { "table" }
    override class var title: String { "Table" }
    @MainActor override class var content: AnyView { AnyView(TablePage()) }
}

struct TablePage: View {
    struct Recipe: Identifiable { let id: Int; let name: String; let minutes: Int }

    private let recipes = [
        Recipe(id: 1, name: "Lemon orzo", minutes: 25),
        Recipe(id: 2, name: "Focaccia", minutes: 180),
        Recipe(id: 3, name: "Gazpacho", minutes: 15),
    ]

    var body: some View {
        OuroTable("Recipes", columns: [
            OuroTableColumn("Recipe", sortable: true) { (recipe: Recipe) in recipe.name },
            OuroTableColumn("Minutes", align: .end, sortable: true) { (recipe: Recipe) in "\(recipe.minutes)" },
        ], rows: recipes, striped: true)
    }
}
