import OuroHX
import SwiftUI

final class ChatGalleryPage: GalleryComponentPage {
    override class var page: String { "chat" }
    override class var title: String { "Chat" }
    override class var aliases: [String] { ["message", "messagelist", "composer", "reactionbar", "markdown"] }
    @MainActor override class var content: AnyView { AnyView(ChatPage()) }
}

struct ChatPage: View {
    @State private var draft = ""
    @State private var extra = ""
    @State private var liked = false
    @State private var sent: [String] = []
    @State private var retrying = false
    @State private var dropped = false
    @State private var removed = false
    /// `-chatHeight 200` gives the list a height of its own, so it scrolls inside the page and offers "Jump to latest".
    private let height = UserDefaults.standard.double(forKey: "chatHeight")

    private var reactions: [OuroReaction] {
        [OuroReaction(key: "like", emoji: "👍", name: "Like", count: liked ? 3 : 2, mine: liked)]
    }

    var body: some View {
        VStack(spacing: 0) {
            OuroMessageList("Conversation with Ouro", sent: sent.count) {
                OuroMessage(role: .system) { Text("Today") }
                OuroMessage(role: .user, name: "Ari", time: "9:41 AM") { Text("How long do I rest the dough?") }
                OuroMessage(role: .assistant, name: "Ouro", time: "9:41 AM") {
                    OuroMarkdown("About **thirty minutes**, covered:\n\n1. Oil the bowl\n2. Turn the dough in it once\n\n| Room | Rest |\n|---|--:|\n| Warm | 20 min |\n| Cool | 45 min |\n\n```\ntimer 30m\n```\n\nMore in [the bread notes](https://ui.ouroboros.bot).")
                } footer: {
                    OuroReactionBar(reactions: reactions, quick: [OuroReaction(key: "heart", emoji: "❤️", name: "Heart")], onReact: { _ in liked.toggle() }, onMore: {})
                }
                OuroMessage(role: .assistant, name: "Ouro", streaming: true, continued: true) { Text("Then shape it") }
                OuroMessage(role: .user, name: "Ari", time: "9:42 AM") { Text("Can it rest overnight?") }
                    .pending(true, since: .distantPast)
                if !dropped {
                    OuroMessage(role: .user, name: "Ari", continued: true) { Text("In the fridge, I mean.") }
                        .pending(retrying)
                        .failed(!retrying, onRetry: { retrying = true }, onEdit: {
                            draft = "In the fridge, I mean."
                            dropped = true
                        }, onDelete: { dropped = true })
                }
                if !removed {
                    OuroMessage(role: .user, name: "Ari", continued: true) { Text("And bake it cold?") }
                        .unconfirmed(true, actionLabel: "Remove from this phone") { removed = true }
                }
                ForEach(Array(sent.enumerated()), id: \.offset) { _, text in
                    OuroMessage(role: .user, name: "Ari") { Text(text) }
                }
            }
            .frame(height: height > 0 ? height : nil)
            if let kind = UserDefaults.standard.string(forKey: "extraBox") {
                TextField("Extra", text: $extra, axis: kind == "vertical" ? .vertical : .horizontal).textFieldStyle(.plain).accessibilityLabel("Extra").accessibilityIdentifier("extra")
            }
            OuroComposer("Message Ouro", text: $draft, placeholder: "Write a message") { text in
                sent.append(text)
                draft = ""
            }
            .padding(12)
        }
    }
}
