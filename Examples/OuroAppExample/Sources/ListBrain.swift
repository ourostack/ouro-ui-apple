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

    /// Something a person did to the list, and the first save it went into.
    private struct Change {
        enum What { case add(Item), delete(id: String) }
        var what: What
        var save: Int
    }

    private enum Phase { case opening, ready, unreadable }

    static let path = "list.json"

    private var phase = Phase.opening
    /// What a person did before the list was read. It waits, so a save can't replace a list nobody has read.
    private var early: [OuroAppEvent] = []
    private var items: [Item] = []
    /// What no save is known to hold yet. A new start reads the list again, and these go on top of it.
    private var unsaved: [Change] = []
    /// New at each start, so no two copies of the app give an item the same id.
    private var seed = ""
    private var made = 0
    /// The id of the item the question on the screen is about.
    private var asking: String?
    private var notSaved = false
    private var saves = 0

    func reply(to message: OuroAppMessage) -> OuroAppReply {
        switch message.content {
        case .start(let start):
            (phase, items, made) = (.opening, [], 0)
            seed = start.seed.map { String(format: "%02x", $0) }.joined()
            return OuroAppReply(jobs: [OuroAppJob(id: "read", .fileRead(path: Self.path))])
        case .answer("read", let answer):
            read(answer)
            guard phase == .ready else { return OuroAppReply(tree: tree) }
            for change in unsaved { put(change.what) }
            var jobs = unsaved.isEmpty ? [] : save().jobs
            jobs += early.flatMap { self.reply(to: $0).jobs }
            early = []
            return OuroAppReply(tree: tree, jobs: jobs)
        case .answer(let id, let answer) where id.hasPrefix("save-"):
            guard let number = Int(id.dropFirst(5)) else { return OuroAppReply() }
            // Saves land in order, so this one holds everything the ones before it held.
            if answer.failure == nil { unsaved.removeAll { $0.save <= number } }
            let before = notSaved
            if number == saves { notSaved = answer.failure != nil }
            if unsaved.isEmpty { notSaved = false }
            return OuroAppReply(tree: notSaved == before ? nil : tree)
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
        guard phase == .ready else {
            early.append(event)
            return OuroAppReply(tree: phase == .unreadable ? tree : nil)
        }
        switch event.name {
        case "add":
            guard let name = Self.name(in: event) else { return OuroAppReply() }
            made += 1
            return change(.add(Item(id: "item-\(seed)-\(made)", name: name)))
        case "delete":
            asking = event.id
            return OuroAppReply(tree: tree)
        case "keep":
            asking = nil
            return OuroAppReply(tree: tree)
        case "confirm":
            guard let item = items.first(where: { $0.id == asking }) else { return OuroAppReply() }
            asking = nil
            return change(.delete(id: item.id), say: "\(item.name) deleted")
        case "retry":
            return save()
        default:
            return OuroAppReply()
        }
    }

    private static func name(in event: OuroAppEvent) -> String? {
        let name = event.value?["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? nil : name
    }

    private func read(_ answer: OuroAppAnswer) {
        // No file is a new list. A file that can't be read is left alone, so a save can't replace it with an empty one.
        if answer.failure == .missing { return phase = .ready }
        guard let data = answer.value?.bytes, let saved = try? OuroAppValue(json: data), let list = saved["items"]?.array else { return phase = .unreadable }
        items = list.compactMap { entry in
            guard let id = entry["id"]?.string, let name = entry["name"]?.string else { return nil }
            return Item(id: id, name: name)
        }
        phase = .ready
    }

    private func put(_ what: Change.What) {
        switch what {
        // A save can have landed unheard, so the item may be there already.
        case .add(let item): if !items.contains(where: { $0.id == item.id }) { items.append(item) }
        case .delete(let id): items.removeAll { $0.id == id }
        }
    }

    private func change(_ what: Change.What, say: String? = nil) -> OuroAppReply {
        put(what)
        unsaved.append(Change(what: what, save: saves + 1))
        return save(say: say)
    }

    private func save(say: String? = nil) -> OuroAppReply {
        saves += 1
        let list: OuroAppValue = ["items": .array(items.map { ["id": .string($0.id), "name": .string($0.name)] })]
        let data = (try? list.json()) ?? Data()
        return OuroAppReply(tree: tree, jobs: [OuroAppJob(id: "save-\(saves)", .fileWrite(path: Self.path, data))], say: say)
    }

    private var tree: ComposedNode {
        guard phase == .ready else {
            // Closing the app can lose these, so the page says so.
            let mayLose = !unsaved.isEmpty || early.contains { $0.name == "confirm" || $0.name == "add" && Self.name(in: $0) != nil }
            return ComposedNode(id: "list", component: "App.Unreadable", props: ["mayLose": .bool(mayLose)])
        }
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
