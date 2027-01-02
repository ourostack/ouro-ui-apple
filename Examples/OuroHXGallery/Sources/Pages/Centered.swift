import OuroA2UI
import OuroHX
import SwiftUI

/// A welcome page's picture, title and words in the middle, with a card under them. `-direction rtl` draws it in Arabic.
final class CenteredGalleryPage: GalleryComponentPage {
    override class var page: String { "centered" }
    override class var title: String { "Centered (preview)" }
    @MainActor override class var content: AnyView { AnyView(CenteredPage()) }
}

private struct CenteredPage: View {
    @State private var problems: [String] = []
    private let isArabic = UserDefaults.standard.string(forKey: "direction") == "rtl"

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch Self.catalog {
            case .success(let catalog):
                OuroScreen(tree, catalog: catalog, components: ["App.Hand": OuroScreenComponent { Hand(label: $0.node.props["label"]?.string ?? "") }]) { _ in
                    tree
                } onProblems: { problems = $0.map(\.message) }
            case .failure(let error): Text(String(describing: error))
            }
            ForEach(problems, id: \.self) { Text($0) }
        }
        .environment(\.layoutDirection, isArabic ? .rightToLeft : .leftToRight)
    }

    private static let catalog = Result {
        try OuroScreenCatalog(parts: .parse(Data("""
            {"App.Hand": {"description": "A waving hand.", "namedBy": "label",
              "props": {"label": {"description": "What it shows.", "required": true, "type": {"kind": "string"}}}}}
            """.utf8)))
    }

    private var tree: ComposedNode {
        part("welcome", "Stack", [:], [
            part("intro", "Screen.Centered", [:], [
                part("hand", "App.Hand", ["label": .string(isArabic ? "يد تلوّح" : "A waving hand")]),
                text("title", "Heading", isArabic ? "كيف تحب أن نذكرك بتحضير العشاء كل يوم في البيت؟" : "How would you like to be reminded to cook dinner?"),
                text("words", "Text", isArabic ? "يمكنك تغيير هذا لاحقاً." : "You can change this later in Settings."),
                part("choices", "Stack", ["direction": .string("horizontal")], [
                    button("daily", isArabic ? "ذكّرني كل مساء" : "Remind me every evening", "solid"),
                    button("weekend", isArabic ? "يومي السبت والأحد فقط" : "Only on Saturday and Sunday", "soft"),
                ]),
                button("later", isArabic ? "ليس الآن" : "Not now", "plain"),
            ]),
            part("card", "Card", [:], [text("why", "Text", isArabic ? "يفضّل معظم الناس المساء." : "Most people like the evening.")]),
            text("note", "Text", isArabic ? "يستغرق الأمر دقيقة." : "It takes a minute."),
        ])
    }

    private func part(_ id: String, _ component: String, _ props: A2UIObject, _ children: [ComposedNode] = []) -> ComposedNode {
        ComposedNode(id: id, component: component, props: props, children: children)
    }

    private func text(_ id: String, _ component: String, _ words: String) -> ComposedNode { part(id, component, ["text": .string(words)]) }

    private func button(_ id: String, _ label: String, _ variant: String) -> ComposedNode {
        part(id, "Screen.Button", ["label": .string(label), "variant": .string(variant)])
    }
}

private struct Hand: View {
    let label: String
    @Environment(\.ouroColors) private var colors

    var body: some View {
        Image(systemName: "hand.wave.fill")
            .resizable()
            .scaledToFit()
            .foregroundStyle(colors.primary)
            .frame(width: 96, height: 96)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isImage)
    }
}
