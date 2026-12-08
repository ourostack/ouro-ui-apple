import OuroHX
import SwiftUI

final class NavigationGalleryPage: GalleryComponentPage {
    override class var page: String { "navigation" }
    override class var title: String { "Navigation" }
    override class var aliases: [String] { ["sidebar", "conversationlist"] }
    @MainActor override class var content: AnyView { AnyView(NavigationPage()) }
}

struct NavigationPage: View {
    @State private var page: String? = "inbox"
    @State private var chat: String? = "ana"
    @State private var collapsed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            OuroSidebar("Main", selection: $page, sections: [
                OuroSidebarSection(items: [
                    OuroSidebarItem("Inbox", id: "inbox", systemImage: "tray", badge: "12"),
                    OuroSidebarItem("Drafts", id: "drafts", systemImage: "pencil"),
                ]),
                OuroSidebarSection("Library", items: [OuroSidebarItem("Archive", id: "archive", systemImage: "archivebox")]),
            ], collapsed: $collapsed)
            .frame(height: 260)
            OuroConversationList("Conversations", items: [
                OuroConversation("Ana Lind", id: "ana", preview: "Lunch?", time: "9:41 AM", unread: true),
                OuroConversation("Ben Okoye", id: "ben", preview: "See you then", time: "Yesterday", section: "pinned"),
                OuroConversation("Cy Park", id: "cy", time: "Mon", draft: "On my way"),
            ], sections: [OuroConversationSection(id: "pinned", title: "Pinned")], selection: $chat)
        }
    }
}
