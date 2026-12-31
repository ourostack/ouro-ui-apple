import OuroA2UI
import OuroHX
import SwiftUI

final class ReactionRingGalleryPage: GalleryComponentPage {
    override class var page: String { "reactions" }
    override class var title: String { "Reaction ring (preview)" }
    @MainActor override class var content: AnyView { AnyView(ReactionRingPage()) }
}

private struct ReactionRingPage: View {
    @State private var many = false
    @State private var mine: Set<String> = ["fire"]
    @State private var presses = 0
    @State private var result = "Choose a reaction."
    @State private var problems: [String] = []

    private let choices = [
        ("hands", "Raised hands", "🙌"), ("fire", "Fire", "🔥"), ("heart", "Heart", "❤️"),
        ("clap", "Applause", "👏"), ("laugh", "Laughter", "😂"), ("party", "Celebration", "🎉"),
        ("like", "Thumbs up", "👍"), ("surprise", "Surprise", "😮"), ("sad", "Sadness", "😢"),
        ("thanks", "Thanks", "🙏"), ("eyes", "Watching", "👀"), ("hundred", "Full marks", "💯"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            OuroSwitch("Show all reactions", isOn: $many)
            OuroScreen(tree) { event in
                if let choice = choices.first(where: { $0.0 == event.id }) {
                    let removed = mine.remove(choice.0) != nil
                    if !removed { mine.insert(choice.0) }
                    presses += 1
                    result = "\(choice.1) \(removed ? "removed" : "sent")."
                }
                return tree
            } onProblems: { problems = $0.map(\.message) }
            Text(result)
            Text("Reaction presses: \(presses)")
            ForEach(problems, id: \.self) { Text($0) }
        }
    }

    private var tree: ComposedNode {
        ComposedNode(id: "reactions", component: "Screen.ReactionRing", props: [
            "label": .string("React"), "closeLabel": .string("Close reactions"), "centre": .string("pals"),
        ], children: [
            ComposedNode(id: "pals", component: "Text", props: ["text": .string("🐾")]),
        ] + choices.prefix(many ? choices.count : 2).map { id, label, emoji in
            ComposedNode(id: id, component: "Screen.Reaction", props: [
                "label": .string(label), "emoji": .string(emoji), "mine": .bool(mine.contains(id)),
            ])
        })
    }
}
