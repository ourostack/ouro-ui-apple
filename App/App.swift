import OuroIdeas
import SwiftUI
#if NEW
import OuroIdeasService
#endif

@main struct ProbeApp: App {
    var body: some Scene {
        WindowGroup {
            if UserDefaults.standard.string(forKey: "page") == "service" { ServicePage() } else { SearchPage() }
        }
    }
}

/// A board that sends its first two ideas. The third is only on the service.
struct SearchPage: View {
    @State private var ideas: Ideas
    @State private var open = false
    init() {
        let sent = [IdeasOther(id: "o1", words: "Sort recipes by what is in my fridge", place: .idea, count: 4),
                    IdeasOther(id: "o2", words: "A bigger font while I cook", place: .building, count: 9)]
        var page = IdeasPage(others: sent, readBy: ["Anthropic"])
        #if NEW
        page.more = true
        #endif
        let answer = page
        var store = IdeasStore(
            load: { answer }, send: { IdeasMine(id: $0.id, words: $0.words) }, yes: { IdeasMine(id: $0, words: "", state: .yes) },
            changeWords: { IdeasMine(id: $0, words: $1) }, takeDown: { _ in }, takeAllBack: {},
            want: { IdeasOther(id: $0, words: "Print my shopping list", wanted: $1, count: 3) }, report: { _ in }, saw: { _ in }, picture: { _ in Data() })
        #if NEW
        store.find = { words in
            IdeasPage(others: words.lowercased().contains("shopping") ? [IdeasOther(id: "o99", words: "Print my shopping list", place: .idea, count: 2)] : [])
        }
        #endif
        _ideas = State(initialValue: Ideas(words: IdeasWords(app: "Suppers", questions: ["is there a step you always miss?"], readBy: ["Anthropic"]), store: store))
    }
    var body: some View {
        NavigationStack {
            Form { IdeasRow(ideas) { open = true } }.navigationDestination(isPresented: $open) { IdeasBoard(ideas) }
        }
    }
}

/// Ouro's own idea service, on its board for made-up ideas.
struct ServicePage: View {
    @State private var lines: [String] = []
    var body: some View {
        Text(lines.joined(separator: "\n")).accessibilityIdentifier("lines").task { await run() }
    }
    private func run() async {
        #if NEW
        let store = IdeasStore.service(board: "rehearsal")
        let kept = URL.applicationSupportDirectory.appending(path: "OuroIdeas/rehearsal.id")
        func has() -> String { FileManager.default.fileExists(atPath: kept.path) ? "the phone has an id" : "no id made" }
        do {
            let page = try await store.load()
            lines.append("opened the board: \(page.yours.count) mine, \(page.others.count) others, \(has())")
        } catch { lines.append("opening failed: \(error)") }
        let id = UUID().uuidString.lowercased()
        do {
            let mine = try await store.send(IdeasDraft(id: id, words: "Made up: a purple teapot timer (ouro-ui-apple#849)"))
            lines.append("sent: '\(mine.words)' \(mine.state), same id \(mine.id == id), \(has())")
            _ = try await store.send(IdeasDraft(id: id, words: "Made up: a purple teapot timer (ouro-ui-apple#849)"))
            lines.append("sent twice: \(try await store.load().yours.count) mine")
            lines.append("changed: '\(try await store.changeWords(id, "Made up: a green teapot timer (ouro-ui-apple#849)").words)'")
            if let find = store.find { lines.append("find answered: \(try await find("teapot timer").others.count) others") }
        } catch { lines.append("failed: \(error)") }
        do {
            try await store.takeAllBack()
            lines.append("took all back: \(try await store.load().yours.count) mine, \(has())")
        } catch { lines.append("TAKING BACK FAILED: \(error)") }
        let wall = IdeasStore.service(board: "rehearsal", at: URL(string: "https://example.com")!)
        do { _ = try await wall.load(); lines.append("another site's page was taken as an answer") } catch { lines.append("another site's page: \(error)") }
        #else
        lines.append("this release has no service store")
        #endif
        lines.append("END")
    }
}
