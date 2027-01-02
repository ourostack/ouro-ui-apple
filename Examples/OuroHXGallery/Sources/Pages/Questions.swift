import OuroA2UI
import OuroHX
import SwiftUI

/// A question over an app's own screen: `Screen.ConfirmDialog` in a tree that `OuroScreen` draws. `-open 1` opens it asking, and
/// `-busy 1` with it already deleting, for good.
final class QuestionsGalleryPage: GalleryComponentPage {
    override class var page: String { "question" }
    override class var title: String { "App question (preview)" }
    @MainActor override class var content: AnyView { AnyView(QuestionsPage()) }
}

private struct QuestionsPage: View {
    @State private var open = UserDefaults.standard.bool(forKey: "open")

    var body: some View {
        OuroButton("Open the recipes") { open = true }
            #if os(macOS)
            .sheet(isPresented: $open) { RecipesPage().frame(width: 420, height: 560) }
            #else
            .fullScreenCover(isPresented: $open) { RecipesPage() }
            #endif
    }
}

private struct RecipesPage: View {
    private enum Question { case asking, deleting }
    @State private var recipes = ["Lemon orzo", "Miso squash", "Plum cake"]
    @State private var question: Question? = UserDefaults.standard.bool(forKey: "busy") ? .deleting : UserDefaults.standard.bool(forKey: "open") ? .asking : nil
    @State private var chosen = 0
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        OuroScreen(tree) { event in
            switch (event.id, event.event) {
            case ("close", _): dismiss()
            case ("sure", "close"): question = nil
            case ("sure", _):
                question = .deleting
                let recipe = recipes[chosen]
                Task {
                    try? await Task.sleep(for: .seconds(4))
                    // Cancel leaves the recipe where it is.
                    guard question == .deleting else { return }
                    recipes.removeAll { $0 == recipe }
                    question = nil
                }
            default:
                chosen = recipes.firstIndex(of: event.id) ?? 0
                question = .asking
            }
            return tree
        } onProblems: { assertionFailure($0.map(\.message).joined(separator: "\n")) }
        .overlay(alignment: .bottomLeading) { GallerySettingMarker().allowsHitTesting(false) }
    }

    private var tree: ComposedNode {
        var parts = recipes.map { recipe in
            ComposedNode(id: recipe, component: "Screen.Item", props: ["title": .string(recipe), "description": .string("Press to delete it"), "pressable": .bool(true)])
        }
        parts.append(ComposedNode(id: "close", component: "Screen.Item", props: ["title": .string("Close"), "pressable": .bool(true)]))
        if let question {
            parts.append(ComposedNode(id: "sure", component: "Screen.ConfirmDialog", props: [
                "title": .string("Delete \(recipes[chosen])?"), "description": .string("This can't be undone."), "confirmLabel": .string("Delete"),
                "tone": .string("destructive"), "busy": .bool(question == .deleting),
            ]))
        }
        return ComposedNode(id: "page", component: "Screen.Page", props: ["title": .string("Recipes"), "layout": .string("edge")], children: parts)
    }
}
