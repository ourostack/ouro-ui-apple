import Foundation
import OuroA2UI

/// What an app's shared code answers a message with. Leave out whatever doesn't change, except ``wakeAt``. Core's `Reply`.
///
/// Each part stands on its own: one that's wrong is left out and reported, and the rest counts.
public struct OuroAppReply: Sendable, Equatable {
    /// The whole screen. Left out, the screen stays as it is, which is blank until the first one.
    public var tree: ComposedNode?
    /// Jobs whose answers are no longer wanted.
    public var cancel: [String]
    /// When to send ``OuroAppMessage/Content/wake``, in milliseconds since 1970. It replaces the last one, and nil means none: give it in
    /// every reply until it has come.
    public var wakeAt: Int64?
    /// Errands it has finished with. An errand goes once every save running by then has landed.
    public var errandsDone: [String]
    /// The part to move focus to.
    public var focus: String?
    /// Words for a screen reader.
    public var say: String?
    /// Whether the system's own way back does something on this screen, as on Android and in a browser. It's false at every `start`, and nil
    /// leaves it as it was. Apple's systems have no such back, so it changes nothing here: draw a way back on the screen.
    public var canBack: Bool?

    /// The jobs it asks for, in order, and those that couldn't be read.
    var asked: [Asked]
    /// What was wrong with the other parts as they were read.
    var faults: [String] = []
    var treeFault: String?
    var kind = Kind.reply

    public var jobs: [OuroAppJob] {
        get { asked.compactMap { if case .job(let job) = $0 { job } else { nil } } }
        set { asked = newValue.map(Asked.job) }
    }

    public init(tree: ComposedNode? = nil, jobs: [OuroAppJob] = [], cancel: [String] = [], wakeAt: Int64? = nil, errandsDone: [String] = [],
                focus: String? = nil, say: String? = nil, canBack: Bool? = nil) {
        self.tree = tree
        self.cancel = cancel
        self.wakeAt = wakeAt
        self.errandsDone = errandsDone
        self.focus = focus
        self.say = say
        self.canBack = canBack
        asked = jobs.map(Asked.job)
    }

    enum Asked: Sendable, Equatable {
        case job(OuroAppJob)
        case bad(id: String?, String)

        var id: String? {
            switch self {
            case .job(let job): job.id.isBlank ? nil : job.id
            case .bad(let id, _): id
            }
        }

        /// Why it can't run, or nil when it can.
        var problem: String? {
            switch self {
            case .job(let job): job.id.isBlank ? "a job has no id" : job.work.problem.map { "job \(job.id): \($0)" }
            case .bad(_, let problem): problem
            }
        }
    }

    enum Kind: Sendable, Equatable {
        case reply
        /// It has a version, and it isn't this one.
        case otherVersion
        case notAReply
    }

    /// The same reply without the parts that fail their check, each named in `faults`. The jobs and the tree are checked where they're used.
    func checked() -> OuroAppReply {
        var sound = self
        if cancel.contains(where: \.isBlank) || Set(cancel).count != cancel.count {
            sound.faults.append("cancel: each id is there once, and isn't empty")
            sound.cancel = []
        }
        if errandsDone.contains(where: \.isBlank) || Set(errandsDone).count != errandsDone.count {
            sound.faults.append("errandsDone: each id is there once, and isn't empty")
            sound.errandsDone = []
        }
        if focus?.isBlank == true {
            sound.faults.append("focus: expected a non-empty string")
            sound.focus = nil
        }
        if say?.isBlank == true {
            sound.faults.append("say: expected a non-empty string")
            sound.say = nil
        }
        return sound
    }
}

// MARK: JSON

extension OuroAppReply {
    /// Reads what shared code that isn't Swift answered: core's JSON, with its bytes beside it. It never throws: a part that can't be read
    /// is left out and reported, and something that isn't a reply counts as none.
    public init(_ packet: OuroAppPacket) {
        self.init()
        let value = (try? OuroAppValue(json: packet.json)) ?? .null
        guard let parts = value.object, let version = parts["v"] else {
            kind = .notAReply
            return
        }
        guard version == .integer(Int64(OuroAppMessage.version)), parts["unsupportedVersion"] == nil else {
            kind = .otherVersion
            return
        }
        for (name, part) in parts.sorted(by: { $0.key < $1.key }) {
            func fault(_ expected: String) { faults.append("\(name): expected \(expected)") }
            switch name {
            case "v": break
            case "tree":
                do { tree = try Self.node(part) } catch { treeFault = error.description }
            case "jobs":
                if let jobs = part.array {
                    var places = Places(bytes: packet.bytes)
                    asked = jobs.map { Self.job($0, &places) }
                } else { asked = [.bad(id: nil, "jobs: expected a list")] }
            case "cancel", "errandsDone":
                guard let items = part.array, case let ids = items.compactMap(\.string), ids.count == items.count else {
                    fault("a list of ids")
                    break
                }
                if name == "cancel" { cancel = ids } else { errandsDone = ids }
            case "wakeAt": if let time = part.integer { wakeAt = time } else { fault("whole milliseconds in 64 bits") }
            case "focus": if let id = part.string { focus = id } else { fault("text") }
            case "canBack": if let can = part.bool { canBack = can } else { fault("true or false") }
            case "say": if let words = part.string { say = words } else { fault("text") }
            default: faults.append("\(name): unexpected field")
            }
        }
    }

    /// A tree's numbers are plain ones, so it can't hold a whole number too large for one.
    private static func node(_ value: OuroAppValue) throws(OuroAppJSONError) -> ComposedNode {
        guard let json = a2ui(value) else {
            throw OuroAppJSONError(description: "A screen holds no whole number this large. Fix: send it as text.")
        }
        do throws(ComposedTreeProblems) {
            return try ComposedNode(json: json)
        } catch {
            throw OuroAppJSONError(description: error.problems.map { "\($0.path): \($0.message)" }.joined(separator: "; "))
        }
    }

    private static func a2ui(_ value: OuroAppValue) -> A2UIJSON? {
        switch value {
        case .null: return .null
        case .bool(let value): return .bool(value)
        case .integer(let value): return value.magnitude < 1 << 53 ? .number(Double(value)) : nil
        case .number(let value): return .number(value)
        case .string(let value): return .string(value)
        case .bytes: return nil
        case .array(let items):
            let list = items.compactMap(a2ui)
            return list.count == items.count ? .array(list) : nil
        case .object(let members):
            var object = A2UIObject()
            for (key, member) in members.sorted(by: { $0.key < $1.key }) {
                guard let member = a2ui(member) else { return nil }
                object[key] = member
            }
            return .object(object)
        }
    }

    /// The bytes that came beside the JSON. Each goes to the first job that names it, even one that is refused for something else.
    private struct Places {
        let bytes: [Data]
        var taken: Set<Int> = []

        mutating func take(_ value: OuroAppValue?) -> Data? {
            guard let place = value?.integer.flatMap(Int.init(exactly:)), bytes.indices.contains(place), taken.insert(place).inserted else { return nil }
            return bytes[place]
        }
    }

    private static func job(_ value: OuroAppValue, _ places: inout Places) -> Asked {
        let bytes = OuroAppJob.Work.bytesField(of: value["kind"]?.string).flatMap { places.take(value["input"]?[$0]) }
        guard let fields = value.object else { return .bad(id: nil, "a job isn't an object") }
        guard let id = fields["id"]?.string, !id.isBlank else { return .bad(id: nil, "a job has no id") }
        func bad(_ why: String) -> Asked { .bad(id: id, "job \(id): \(why)") }
        guard let kind = fields["kind"]?.string, let input = fields["input"] else { return bad("expected a kind and an input") }
        if let stray = fields.keys.first(where: { !["id", "kind", "input", "finish"].contains($0) }) { return bad("\(stray): unexpected field") }
        guard fields["finish"] == nil || fields["finish"]?.bool != nil else { return bad("finish: expected true or false") }
        guard let work = work(kind, input, bytes) else { return bad("input: not what \(kind) takes") }
        return .job(OuroAppJob(id: id, work, finish: fields["finish"]?.bool ?? false))
    }

    private static func work(_ kind: String, _ input: OuroAppValue, _ bytes: Data?) -> OuroAppJob.Work? {
        guard OuroAppJob.Work.kinds.contains(kind) else { return .app(kind: kind, input) }
        guard let fields = input.object else { return nil }
        func only(_ names: String...) -> Bool { fields.keys.allSatisfy(names.contains) }
        let path = fields["path"]?.string, key = fields["key"]?.string
        switch kind {
        case "request":
            guard only("url", "method", "headers", "body", "retryable", "idempotencyKey"), let url = fields["url"]?.string, let method = fields["method"]?.string,
                  let headers = fields["headers"]?.object, let retryable = fields["retryable"]?.bool else { return nil }
            let texts = headers.compactMapValues(\.string)
            guard texts.count == headers.count, fields["body"] == nil || bytes != nil,
                  fields["idempotencyKey"] == nil || fields["idempotencyKey"]?.string != nil else { return nil }
            var request = OuroAppRequest(method, url, headers: texts, body: bytes)
            request.retryable = retryable
            request.idempotencyKey = fields["idempotencyKey"]?.string
            return .request(request)
        case "file-read":
            guard only("path"), let path else { return nil }
            return .fileRead(path: path)
        case "file-write":
            guard only("path", "bytes"), let path, let bytes else { return nil }
            return .fileWrite(path: path, bytes)
        case "file-delete":
            guard only("path"), let path else { return nil }
            return .fileDelete(path: path)
        case "file-list":
            guard only("folder"), let folder = fields["folder"]?.string else { return nil }
            return .fileList(folder: folder)
        case "setting-read":
            guard only("key"), let key else { return nil }
            return .settingRead(key: key)
        case "setting-write":
            guard only("key", "value"), let key, let value = fields["value"] else { return nil }
            return .settingWrite(key: key, value)
        case "setting-delete":
            guard only("key"), let key else { return nil }
            return .settingDelete(key: key)
        case "key-read":
            guard only("key"), let key else { return nil }
            return .keyRead(key: key)
        case "key-write":
            guard only("key", "bytes"), let key, let bytes else { return nil }
            return .keyWrite(key: key, bytes)
        case "key-delete":
            guard only("key"), let key else { return nil }
            return .keyDelete(key: key)
        case "random":
            guard only("count"), let count = fields["count"]?.integer else { return nil }
            return .random(count: Int(count))
        case "action":
            guard only("name", "input"), let name = fields["name"]?.string, let input = fields["input"] else { return nil }
            return .action(name: name, input)
        case "share", "compose":
            // A field that's there must be text.
            let texts = fields.compactMapValues(\.string)
            guard texts.count == fields.count else { return nil }
            if kind == "share" { return only("text", "url", "subject") ? .share(text: texts["text"], url: texts["url"], subject: texts["subject"]) : nil }
            guard only("text", "to", "subject"), let text = texts["text"] else { return nil }
            return .compose(text: text, to: texts["to"], subject: texts["subject"])
        default: return nil
        }
    }
}
