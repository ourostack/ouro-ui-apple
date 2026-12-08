import OuroHX
import SwiftUI

final class ChatGalleryPage: GalleryComponentPage {
    override class var page: String { "chat" }
    override class var title: String { "Chat" }
    override class var aliases: [String] { ["message", "messagelist", "composer", "reactionbar"] }
    @MainActor override class var content: AnyView { AnyView(ChatPage()) }
}

struct ChatPage: View {
    @State private var draft = ""
    @State private var liked = false
    @State private var sent: [String] = []

    private var reactions: [OuroReaction] {
        [OuroReaction(key: "like", emoji: "👍", name: "Like", count: liked ? 3 : 2, mine: liked)]
    }

    var body: some View {
        VStack(spacing: 0) {
            OuroMessageList("Conversation with Ouro") {
                OuroMessage(role: .system) { Text("Today") }
                OuroMessage(role: .user, name: "Ari", time: "9:41 AM") { Text("How long do I rest the dough?") }
                OuroMessage(role: .assistant, name: "Ouro", time: "9:41 AM") {
                    Text("About thirty minutes, covered.")
                } footer: {
                    OuroReactionBar(reactions: reactions, quick: [OuroReaction(key: "heart", emoji: "❤️", name: "Heart")], onReact: { _ in liked.toggle() }, onMore: {})
                }
                OuroMessage(role: .assistant, name: "Ouro", streaming: true, continued: true) { Text("Then shape it") }
                ForEach(Array(sent.enumerated()), id: \.offset) { _, text in
                    OuroMessage(role: .user, name: "Ari") { Text(text) }
                }
            }
            OuroComposer("Message Ouro", text: $draft, placeholder: "Write a message") { text in
                sent.append(text)
                draft = ""
            }
            .padding(12)
        }
    }
}
