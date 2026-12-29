import Foundation
import OuroA2UI
import OuroApp

/// The example's shared code: a shopping list. It knows no screen, file or clock, only messages. Rules that several platforms share are
/// written the same way, in a language that compiles for each.
actor ListBrain {
    private struct Item {
        var id: String
        var name: String
    }

    private enum Phase { case opening, ready, unreadable }

    static let path = "list.json"

    private var phase = Phase.opening
    /// What a person did before the list was read. It waits, so a save can't replace a list nobody has read.
    private var early: [OuroAppEvent] = []
    private var items: [Item] = []
    private var made: Int64 = 0
    /// The item the question on the screen is about.
    private var asking: String?
    private var notSaved = false
    private var jobs = 0
    private var newestSave = ""

    func reply(to message: OuroAppMessage) -> OuroAppReply {
        switch message.content {
        case .start:
            (phase, early, items, made, asking, notSaved, newestSave) = (.opening, [], [], 0, nil, false, "")
            return OuroAppReply(jobs: [OuroAppJob(id: "read", .fileRead(path: Self.path))])
        case .answer("read", let answer):
            read(answer)
            let jobs = early.flatMap { self.reply(to: $0).jobs }
            early = []
            return OuroAppReply(tree: tree, jobs: jobs)
        case .answer(newestSave, let answer):
            guard notSaved != (answer.failure != nil) else { return OuroAppReply() }
            notSaved.toggle()
            return OuroAppReply(tree: tree)
        case .event(let event):
            return reply(to: event)
        case .errand(let id, _):
            // This list has nothing to do with a link or a push.
            return OuroAppReply(errandsDone: [id])
        default:
            return OuroAppReply()
        }
    }

    private func reply(to event: OuroAppEvent) -> OuroAppReply {
        switch phase {
        case .opening:
            early.append(event)
            return OuroAppReply()
        case .unreadable: return OuroAppReply(tree: tree)
        case .ready: break
        }
        switch event.name {
        case "add":
            let name = event.value?["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !name.isEmpty else { return OuroAppReply() }
            made += 1
            items.append(Item(id: "item-\(made)", name: name))
            return save()
        case "delete":
            asking = event.id
            return OuroAppReply(tree: tree)
        case "keep":
            asking = nil
            return OuroAppReply(tree: tree)
        case "confirm":
            guard let item = items.first(where: { $0.id == asking }) else { return OuroAppReply() }
            items.removeAll { $0.id == item.id }
            asking = nil
            return save(say: "\(item.name) deleted")
        case "retry":
            return save()
        default:
            return OuroAppReply()
        }
    }

    private func read(_ answer: OuroAppAnswer) {
        // No file is a new list. A file that can't be read is left alone, so a save can't replace it with an empty one.
        if answer.failure == .missing { return phase = .ready }
        guard let data = answer.value?.bytes, let saved = try? OuroAppValue(json: data), let list = saved["items"]?.array else { return phase = .unreadable }
        items = list.compactMap { entry in
            guard let id = entry["id"]?.string, let name = entry["name"]?.string else { return nil }
            return Item(id: id, name: name)
        }
        made = saved["made"]?.integer ?? Int64(items.count)
        phase = .ready
    }

    private func save(say: String? = nil) -> OuroAppReply {
        jobs += 1
        newestSave = "save-\(jobs)"
        let list: OuroAppValue = ["made": .integer(made), "items": .array(items.map { ["id": .string($0.id), "name": .string($0.name)] })]
        let data = (try? list.json()) ?? Data()
        return OuroAppReply(tree: tree, jobs: [OuroAppJob(id: newestSave, .fileWrite(path: Self.path, data))], say: say)
    }

    private var tree: ComposedNode {
        guard phase == .ready else { return ComposedNode(id: "list", component: "App.Unreadable", props: [:]) }
        var children = [ComposedNode(id: "add", component: "App.Add", props: [:])]
        if notSaved { children.append(ComposedNode(id: "not-saved", component: "App.NotSaved", props: [:])) }
        children += items.map { ComposedNode(id: $0.id, component: "App.Item", props: ["name": .string($0.name)]) }
        if let item = items.first(where: { $0.id == asking }) {
            children.append(ComposedNode(id: "question", component: "App.Question", props: ["name": .string(item.name)]))
        }
        return ComposedNode(id: "list", component: "App.List", props: [:], children: children)
    }
}

/// What may be on this app's screen, and what a person can do to each part.
struct ListRules: OuroAppScreenRules {
    private static let events: [String: Set<String>] = [
        "App.List": [], "App.Unreadable": [], "App.Add": ["add"], "App.Item": ["delete"], "App.NotSaved": ["retry"], "App.Question": ["confirm", "keep"],
    ]

    func problems(in tree: ComposedNode) -> [String] {
        ([tree] + tree.children).filter { Self.events[$0.component] == nil }.map { "\($0.component) isn't a part of this app" }
    }

    func problems(with event: OuroAppEvent, on tree: ComposedNode, drawn: ComposedNode) -> [String] {
        guard let part = tree.children.first(where: { $0.id == event.id }) else { return ["\(event.id) is no longer on the screen"] }
        guard Self.events[part.component]?.contains(event.name) == true else { return ["\(part.component) has no event \(event.name)"] }
        // An answer counts only for the question the person read, and nothing behind a question counts.
        if let question = tree.children.first(where: { $0.component == "App.Question" }) {
            guard question.id == part.id, drawn.children.contains(question) else { return ["a question is on the screen"] }
        }
        return []
    }
}
