import Foundation
import OuroA2UI
@testable import OuroApp
import Testing

/// Core's `app-host.cases.json`, replayed step by step against ``OuroAppDecisions``. A case that can't pass yet goes in `pending`, by name
/// and with its reason; it fails here again the day it passes.
@Suite struct ReferenceCaseTests {
    static let pending: [String: String] = [:]

    private static func file() throws -> OuroAppValue {
        try CaseJSON.withBytes(OuroAppValue(json: Data(contentsOf: #require(Bundle.module.url(forResource: "app-host.cases", withExtension: "json")))))
    }

    @Test func everyMessageAndReplyTravelsAsCoreSays() throws {
        let packets = try #require(Self.file()["packets"]?.array)
        #expect(packets.count >= 23)
        for packet in packets {
            let why = Comment(rawValue: packet["why"]?.string ?? ""), value = try #require(packet["value"]), json = try #require(packet["json"])
            let bytes = try #require(packet["bytes"]?.array).map { try #require($0.string.flatMap { Data(base64Encoded: $0) }) }
            if packet["to"] == "brain" {
                // Reading a message is the brain's side.
                guard packet["only"] == nil else { continue }
                let packed = try CaseJSON.message(value).packed()
                #expect(try OuroAppValue(json: packed.json) == CaseJSON.tidy(json), why)
                #expect(packed.bytes == bytes, why)
            } else {
                let jobs = try #require(value["jobs"]?.array), asked = OuroAppReply(OuroAppPacket(json: try json.json(), bytes: bytes)).asked
                #expect(asked.count == jobs.count, why)
                #expect(asked.filter { $0.problem != nil }.count == (packet["only"] == "refused" ? 1 : 0), why)
                for (asked, job) in zip(asked, jobs) {
                    if case .job(let read) = asked { #expect(CaseJSON.job(read) == job, why) }
                }
            }
        }
    }

    @Test func bytesAreRefusedWhereJSONGoes() {
        #expect(OuroAppJob.Work.settingWrite(key: "a", ["b": .bytes(Data([1]))]).problem != nil)
        #expect(OuroAppJob.Work.app(kind: "App.Photo", .null).problem(with: .ok(.bytes(Data([1])))) != nil)
        #expect(OuroAppMessage(now: 1, .device(.push(["body": .bytes(Data([1]))]))).problem != nil)
    }

    @Test func everyCasePasses() throws {
        let file = try Self.file()
        #expect(file["version"] == "3.3.0")
        let cases = try #require(file["cases"]?.array)
        #expect(cases.count >= 165)
        var ids: Set<String> = []
        for item in cases {
            let id = try #require(item["id"]?.string)
            ids.insert(id)
            let problems = try Self.replay(item)
            if let reason = Self.pending[id] {
                #expect(!problems.isEmpty, "\(id) passes now, so take it out of pending (\(reason))")
            } else {
                #expect(problems.isEmpty, "\(id): \(problems.joined(separator: "\n"))")
            }
        }
        #expect(ids.count == cases.count)
        #expect(Set(Self.pending.keys).isSubset(of: ids))
    }

    static func replay(_ item: OuroAppValue) throws -> [String] {
        var problems: [String] = []
        var host = OuroAppDecisions(platform: .web, rules: CaseParts())
        for (index, step) in try #require(item["steps"]?.array).enumerated() {
            let input = try #require(step["input"])
            if let platform = input["platform"]?.string { host.platform = platform == "phone" ? .phone : .web }
            let got = try OuroAppValue.array(host.step(CaseJSON.input(input)).map(CaseJSON.effect))
            let expected = CaseJSON.tidy(try #require(step["expect"]?["effects"]))
            if got != expected {
                problems.append("[\(index)] got \(got)\n    expected \(expected)")
            }
            for (key, value) in step["expect"]?["state"]?.object ?? [:] {
                let got = CaseJSON.state(host, key), value = CaseJSON.tidy(value)
                if got != value { problems.append("[\(index)] \(key): got \(got), expected \(value)") }
            }
        }
        return problems
    }
}

/// The cases' own parts, checked as core's screen catalog checks them.
struct CaseParts: OuroAppScreenRules {
    private static let props: [String: Set<String>] = [
        "Screen.Button": ["label", "disabled", "busy", "exact", "@label"], "App.Note": ["label", "text", "edit", "disabled", "@label"],
        "Stack": ["gap", "direction"],
    ]

    func problems(in tree: ComposedNode) -> [String] {
        var seen: Set<String> = [], problems: [String] = []
        func visit(_ node: ComposedNode) {
            if !seen.insert(node.id).inserted { problems.append("\(node.id) is there twice") }
            if let props = Self.props[node.component] {
                problems += node.props.keys.filter { !props.contains($0) }.map { "\(node.component) has no \($0)" }
                if node.component != "Stack", node.text("label").isBlank { problems.append("\(node.id) has no label") }
            } else {
                problems.append("no part \(node.component)")
            }
            node.children.forEach(visit)
        }
        visit(tree)
        return problems
    }

    func problems(with event: OuroAppEvent, on tree: ComposedNode, drawn: ComposedNode) -> [String] {
        guard let node = tree.find(event.id) else { return ["\(event.id) is gone"] }
        let fields: Set<String>
        switch (node.component, event.name) {
        case ("Screen.Button", "press"): fields = []
        case ("App.Note", "submit"), ("App.Note", "change"): fields = ["text", "edit"]
        default: return ["\(node.component) has no event \(event.name)"]
        }
        if event.name != "change" {
            if node.props["disabled"] == .bool(true) || node.props["busy"] == .bool(true) { return ["\(event.id) can't be used"] }
            guard let before = drawn.find(event.id), before.component == node.component else { return ["\(event.id) wasn't there"] }
            if node.props["exact"] == .bool(true) || before.props["exact"] == .bool(true), node != before { return ["\(event.id) changed"] }
        }
        let value = event.value ?? [:]
        guard Set(value.keys) == fields else { return ["the event's fields are \(fields)"] }
        guard fields.isEmpty || (value["text"]?.string != nil && value["edit"]?.number != nil) else { return ["wrong kind of value"] }
        return []
    }
}

extension ComposedNode {
    func find(_ id: String) -> ComposedNode? {
        self.id == id ? self : children.lazy.compactMap { $0.find(id) }.first
    }
}

/// The cases' JSON as the host's own types, and back.
enum CaseJSON {
    /// The file writes bytes as `{"$bytes": "<base64>"}`.
    static func withBytes(_ value: OuroAppValue) throws -> OuroAppValue {
        switch value {
        case .array(let items): return .array(try items.map(withBytes))
        case .object(let members):
            guard let text = members["$bytes"] else { return .object(try members.mapValues(withBytes)) }
            return .bytes(try #require(text.string.flatMap { Data(base64Encoded: $0) }))
        default: return value
        }
    }

    /// The other way round for a reply, which reaches the host with its bytes beside the JSON.
    private static func packet(_ value: OuroAppValue) throws -> OuroAppPacket {
        var bytes: [Data] = []
        func place(_ value: OuroAppValue) -> OuroAppValue {
            switch value {
            case .bytes(let data):
                bytes.append(data)
                return .integer(Int64(bytes.count - 1))
            case .array(let items): return .array(items.map(place))
            case .object(let members): return .object(members.mapValues(place))
            default: return value
            }
        }
        let json = place(value)
        return OuroAppPacket(json: try json.json(), bytes: bytes)
    }

    static func message(_ json: OuroAppValue) throws -> OuroAppMessage {
        let now = try #require(json["now"]?.integer)
        if json["type"] == "start" { return OuroAppMessage(now: now, .start(try start(json))) }
        return OuroAppMessage(now: now, .answer(id: try #require(json["id"]?.string), .ok(try #require(json["result"]?["value"]))))
    }

    static func input(_ json: OuroAppValue) throws -> OuroAppDecisions.Input {
        let now = json["now"]?.integer ?? json["message"]?["now"]?.integer ?? 0
        let generation = Int(json["generation"]?.integer ?? 0)
        let id = json["id"]?.string ?? ""
        switch try #require(json["type"]?.string) {
        case "open":
            let start = try start(json["start"]), inBack = json["inBack"]?.bool ?? false
            return json["lock"] == "busy" ? .openBusy(now: now, start: start, errand: try json["errand"].map(errand), inBack: inBack)
                : .open(now: now, start: start, store: try store(json["store"]), keepAs: json["keepAs"]?.string, inBack: inBack)
        case "lock-busy": return .lockBusy(now: now)
        case "lock-acquired": return .lockAcquired(now: now, store: try store(json["store"]), start: try start(json["start"]))
        case "message": return .message(OuroAppMessage(now: now, try content(#require(json["message"]))), keepAs: json["keepAs"]?.string)
        case "event":
            guard case .event(let event) = try content(#require(json["message"])) else { throw CaseError("not an event") }
            return .event(now: now, event, drawn: try node(json["drawn"]))
        case "reply": return .reply(OuroAppReply(try packet(json["reply"] ?? .null)), generation: generation, now: now)
        case "job-result":
            let answer = try #require(json["answer"])
            let result: OuroAppAnswer = try answer["ok"] == true ? .ok(#require(answer["value"])) : .failed(#require(answer["error"]?.string.flatMap(OuroAppFailure.init)))
            return .jobResult(id: id, generation: generation, result, now: now)
        case "back": return .back(now: now)
        case "job-timeout": return .jobTimeout(id: id, generation: generation, now: now)
        case "inbox-arrived": return .inboxArrived(try errand(#require(json["entry"])), now: now)
        case "brain-fault": return .brainFault(generation: generation, now: now, start: try start(json["start"]))
        case "takeover-asked": return .takeoverAsked(now: now)
        case "carry-on": return .carryOn(now: now)
        case "time-up": return .timeUp(now: now)
        case "clock": return .clock(now: now, ran: try #require(json["ran"]?.integer), start: try start(json["start"]))
        case let type: throw CaseError("unknown input \(type)")
        }
    }

    static func effect(_ effect: OuroAppDecisions.Effect) throws -> OuroAppValue {
        switch effect {
        case .lock(let action): ["type": "lock", "action": .string(action.rawValue)]
        case .inbox(let action, let entry): ["type": "inbox", "action": .string(action.rawValue), "entry": errand(entry)]
        case .send(let message, _): ["type": "send", "message": message.value]
        case .draw(let tree): ["type": "draw", "tree": try node(tree)]
        case .focus(let id): ["type": "focus", "id": .string(id)]
        case .say(let words): ["type": "say", "words": .string(words)]
        case .refuseEvent(let id, let name): ["type": "refuse-event", "id": .string(id), "event": .string(name)]
        case .startJob(let job, _): ["type": "start-job", "job": self.job(job)]
        case .cancelJob(let id, _): ["type": "cancel-job", "id": .string(id)]
        case .fallback(let reason): ["type": "fallback", "reason": .string(reason.rawValue)]
        case .offerTakeover: ["type": "offer-takeover"]
        case .askTakeover: ["type": "ask-takeover"]
        case .backGoesTo(let brain): ["type": "back-goes-to", "to": brain ? "brain" : "platform"]
        case .platformBack: ["type": "platform-back"]
        case .dropBrain: ["type": "drop-brain"]
        case .persistStarts(let count): ["type": "persist-starts", "count": .integer(Int64(count))]
        case .report: ["type": "report"]
        }
    }

    static func state(_ host: OuroAppDecisions, _ key: String) -> OuroAppValue {
        switch key {
        case "phase": .string(host.phase.rawValue)
        case "lock": .string(host.lock.rawValue)
        case "inForeground": .bool(host.inForeground)
        case "revision": .integer(Int64(host.revision))
        case "loadedRevision": host.loadedRevision.map { .integer(Int64($0)) } ?? .null
        case "wakeAt": host.wakeAt.map(OuroAppValue.integer) ?? .null
        case "inbox": .array(host.inbox.map(errand))
        case "generation": .integer(Int64(host.generation))
        case "unprovedStarts": .integer(Int64(host.unprovedStarts))
        case "tree": (try? host.tree.map(node)) ?? .null
        default: .string("a state the test doesn't know")
        }
    }

    /// One way to write what core lets a kit write in two: no tries and no `finish` are left out.
    static func tidy(_ value: OuroAppValue) -> OuroAppValue {
        switch value {
        case .array(let items): .array(items.map(tidy))
        // A device that doesn't say whether it's shut isn't, and this host always says.
        case .object(let members) where members["reducedMotion"] != nil && members["foldedShut"] == nil:
            tidy(.object(members.merging(["foldedShut": false]) { old, _ in old }))
        case .object(let members): .object(members.filter { !($0.key == "tries" && $0.value == 0) && !($0.key == "finish" && $0.value == false) }.mapValues(tidy))
        default: value
        }
    }

    private static func content(_ json: OuroAppValue) throws -> OuroAppMessage.Content {
        switch try #require(json["type"]?.string) {
        case "event": return .event(OuroAppEvent(id: try #require(json["id"]?.string), try #require(json["event"]?.string), value: json["value"]?.object, origin: json["origin"]?.string))
        case "life": return .life(try #require(json["state"]?.string.flatMap(OuroAppMessage.Life.init)))
        case "device":
            let value = json["value"] ?? .null
            switch json["change"]?.string {
            case "link": return .device(.link(try #require(value.string)))
            case "push": return .device(.push(value))
            case "back": return .device(.back)
            case "timeZone": return .device(.timeZone(try timeZone(value)))
            case "firstDayOfWeek": return .device(.firstDayOfWeek(Int(try #require(value.integer))))
            case "language": return .device(.language(try #require(value.string)))
            case "network": return .device(.online(value == "online"))
            case "textSize": return .device(.textSize(try #require(value.number)))
            case "reducedMotion": return .device(.reducedMotion(try #require(value.bool as Bool?)))
            case "foldedShut": return .device(.foldedShut(try #require(value.bool as Bool?)))
            default: throw CaseError("unknown device change")
            }
        case "wake": return .wake
        case let type: throw CaseError("a kit never sends the host \(type)")
        }
    }

    private static func start(_ json: OuroAppValue?) throws -> OuroAppMessage.Start {
        let device = try #require(json?["device"])
        return OuroAppMessage.Start(
            capabilities: try #require(json?["capabilities"]?.array).compactMap(\.string), link: json?["link"]?.string, seed: try #require(json?["seed"]?.bytes),
            device: OuroAppMessage.Device(timeZone: try timeZone(device["timeZone"]),
                                          firstDayOfWeek: Int(try #require(device["firstDayOfWeek"]?.integer)), language: try #require(device["language"]?.string),
                                          isOnline: device["network"] == "online", textSize: try #require(device["textSize"]?.number),
                                          reducedMotion: try #require(device["reducedMotion"]?.bool as Bool?),
                                          foldedShut: device["foldedShut"]?.bool ?? false))
    }

    private static func timeZone(_ json: OuroAppValue?) throws -> OuroAppTimeZone {
        OuroAppTimeZone(name: try #require(json?["name"]?.string), from: try #require(json?["from"]?.integer), until: try #require(json?["until"]?.integer),
                        offsetSeconds: Int(try #require(json?["offsetSeconds"]?.integer)),
                        transitions: try #require(json?["transitions"]?.array).map {
                            .init(at: try #require($0["at"]?.integer), offsetSeconds: Int(try #require($0["offsetSeconds"]?.integer)))
                        })
    }

    private static func store(_ json: OuroAppValue?) throws -> OuroAppDecisions.Store {
        OuroAppDecisions.Store(revision: Int(try #require(json?["revision"]?.integer)), unprovedStarts: Int(try #require(json?["unprovedStarts"]?.integer)),
                               inbox: try #require(json?["inbox"]?.array).map(errand))
    }

    private static func errand(_ json: OuroAppValue) throws -> OuroAppErrand {
        OuroAppErrand(id: try #require(json["id"]?.string), value: json["value"] ?? .null, tries: Int(json["tries"]?.integer ?? 0))
    }

    private static func errand(_ entry: OuroAppErrand) -> OuroAppValue {
        entry.tries == 0 ? ["id": .string(entry.id), "value": entry.value]
            : ["id": .string(entry.id), "value": entry.value, "tries": .integer(Int64(entry.tries))]
    }

    private static func node(_ json: OuroAppValue?) throws -> ComposedNode {
        try ComposedNode(json: A2UIJSON.parse(#require(json).json()))
    }

    private static func node(_ node: ComposedNode) throws -> OuroAppValue { try OuroAppValue(json: Data(node.json.serialized.utf8)) }

    private static func texts(_ fields: [String: String?]) -> OuroAppValue { .object(fields.compactMapValues { $0.map(OuroAppValue.string) }) }

    static func job(_ job: OuroAppJob) -> OuroAppValue {
        let input: OuroAppValue = switch job.work {
        case .request(let request):
            .object(["url": .string(request.url), "method": .string(request.method), "headers": .object(request.headers.mapValues(OuroAppValue.string)),
                     "retryable": .bool(request.retryable)]
                .merging([("body", request.body.map(OuroAppValue.bytes)), ("idempotencyKey", request.idempotencyKey.map(OuroAppValue.string))].compactMap { pair in pair.1.map { (pair.0, $0) } }) { $1 })
        case .fileRead(let path), .fileDelete(let path): ["path": .string(path)]
        case .fileWrite(let path, let bytes): ["path": .string(path), "bytes": .bytes(bytes)]
        case .fileList(let folder): ["folder": .string(folder)]
        case .settingRead(let key), .settingDelete(let key), .keyRead(let key), .keyDelete(let key): ["key": .string(key)]
        case .settingWrite(let key, let value): ["key": .string(key), "value": value]
        case .keyWrite(let key, let bytes): ["key": .string(key), "bytes": .bytes(bytes)]
        case .random(let count): ["count": .integer(Int64(count))]
        case .action(let name, let input): ["name": .string(name), "input": input]
        case .share(let text, let url, let subject): texts(["text": text, "url": url, "subject": subject])
        case .compose(let text, let to, let subject): texts(["text": text, "to": to, "subject": subject])
        case .app(_, let input): input
        }
        var out: [String: OuroAppValue] = ["id": .string(job.id), "kind": .string(job.work.kind), "input": input]
        if job.finish { out["finish"] = true }
        return .object(out)
    }
}

struct CaseError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}
