import OuroA2UI
import OuroApp
import OuroHX
import SwiftUI

@main
struct ExampleApp: App {
    private static let host = makeHost()

    var body: some Scene {
        WindowGroup {
            switch ProcessInfo.processInfo.environment["EXAMPLE_PAGE"] {
            case "device": DevicePage(host: Self.host)
            // As when a person taps a notification to open the app.
            case "device-push": DevicePage(host: Self.host).onAppear { Self.host.push(["tapped": true]) }
            case "device-narrow": InNarrowWindow(host: Self.host)
            default:
                OuroApp(Self.host) { screen in
                    ListScreen(screen: screen)
                } fallback: { page in
                    FallbackPage(page: page)
                }
                .ouroTheme(.pearl)
            }
        }
    }

    private static func makeHost() -> OuroAppHost {
        let name = ProcessInfo.processInfo.environment["EXAMPLE_LIST"] ?? "List"
        let store = OuroAppStore(folder: .applicationSupportDirectory.appending(path: name, directoryHint: .isDirectory), keychainService: "bot.ouro.app-example")
        if ProcessInfo.processInfo.environment["EXAMPLE_PAGE"] != nil {
            let brain = DeviceBrain()
            return OuroAppHost(store: store, rules: AnyRules()) { await brain.reply(to: $0) }
        }
        let brain = ListBrain()
        return OuroAppHost(store: store, rules: ListRules()) { await brain.reply(to: $0) }
    }
}

/// Draws the list the shared code gives.
struct ListScreen: View {
    let screen: OuroAppScreen
    @Environment(\.ouroColors) private var colors

    private var question: ComposedNode? { screen.tree.children.first { $0.component == "App.Question" } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                OuroPageHeader("Shopping list")
                if screen.tree.component == "App.Unreadable" {
                    OuroBanner("Your list can't be opened", description: "It's still on this iPhone. Close the app and open it again."
                        + (screen.tree.props["mayLose"] == .bool(true) ? " What you just changed may not be saved, so look for it then." : ""), tone: .destructive)
                }
                ForEach(screen.tree.children, id: \.id) { part in
                    switch part.component {
                    case "App.Add": AddField(refusals: screen.refusals[part.id, default: 0]) { send(part, "add", ["name": .string($0)]) }
                    case "App.NotSaved":
                        OuroBanner("Your last change isn't saved", tone: .warning) { OuroButton("Try again", size: .sm) { send(part, "retry") } }
                    case "App.Item": ItemRow(name: part.props["name"]?.string ?? "") { send(part, "delete") }
                    default: EmptyView()
                    }
                }
                if screen.tree.children.count == 1 {
                    OuroEmptyState("Nothing to buy", systemImage: "cart", description: "What you add stays here until you delete it.")
                }
            }
            .padding(16)
        }
        .background(colors.background.ignoresSafeArea())
        .foregroundStyle(colors.foreground)
        .modifier(Question(part: question) { send($0, $1) })
    }

    private func send(_ part: ComposedNode, _ name: String, _ value: [String: OuroAppValue]? = nil) {
        screen.send(OuroAppEvent(id: part.id, name, value: value))
    }
}

/// The words stay here until they're added. If the shared code can't take them, they come back.
private struct AddField: View {
    let refusals: Int
    let add: (String) -> Void
    @State private var words = ""
    @State private var sent = ""

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            OuroTextField("What do you need?", text: $words, onSubmit: send)
            OuroButton("Add", action: send)
        }
        .onChange(of: refusals) { if words.isEmpty { words = sent } }
    }

    private func send() {
        guard !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        sent = words
        words = ""
        add(sent)
    }
}

private struct ItemRow: View {
    let name: String
    let delete: () -> Void

    var body: some View {
        HStack {
            Text(name).frame(maxWidth: .infinity, alignment: .leading)
            OuroButton(name: "Delete \(name)", tone: .destructive, variant: .plain, action: delete) { Image(systemName: "trash") }
        }
    }
}

/// The question is up while the shared code says so.
private struct Question: ViewModifier {
    let part: ComposedNode?
    let send: (ComposedNode, String) -> Void
    /// The dialog keeps its words while it leaves.
    @State private var last = ""

    private var name: String { part?.props["name"]?.string ?? last }

    func body(content: Content) -> some View {
        content
            .ouroConfirmDialog("Delete \(name)?", isPresented: Binding { part != nil } set: { if !$0, let part { send(part, "keep") } },
                               confirmLabel: "Delete", tone: .destructive) {
                if let part { send(part, "confirm") }
            }
            .onChange(of: part) { _, now in if let name = now?.props["name"]?.string { last = name } }
    }
}

private struct FallbackPage: View {
    let page: OuroAppFallbackPage
    @Environment(\.ouroColors) private var colors

    private var words: (title: String, description: String) {
        switch page.reason {
        case .storeInUse: ("Your list is open somewhere else", "Changes are saved there. You can carry on here instead.")
        case .version: ("This app needs an update", "Your list is safe. Get the newest version from the App Store.")
        case .brainStopped, .badStarts: ("Something went wrong", "Your list is safe. Close the app and open it again.")
        }
    }

    var body: some View {
        OuroEmptyState(words.title, systemImage: "exclamationmark.triangle", description: words.description) {
            if let carryOn = page.carryOn { OuroButton("Carry on here", action: carryOn) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(colors.background.ignoresSafeArea())
        .foregroundStyle(colors.foreground)
    }
}
