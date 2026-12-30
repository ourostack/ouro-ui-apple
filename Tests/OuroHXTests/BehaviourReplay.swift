import Foundation

/// The Swift port of core's behaviour comparison, `dist/hx/ouro-replay.mts` (its page is `standard/hx/behaviour.md`): a
/// spec's `behaviour` cases, what a kit observed after each step, and what differs, in core's words.
/// `BehaviourReplayTests` runs core's own cases for it, `Specs/replay.cases.json`.
enum BehaviourReplay {
    /// A node by role and name, or something in a slot: the item `name` names, or with no name the slot's first stop.
    struct Target: Codable, Equatable {
        var role: String?
        var name: String?
        var slot: String?

        static func node(_ role: String, _ name: String) -> Target { Target(role: role, name: name) }
        static func slot(_ slot: String, _ name: String? = nil) -> Target { Target(name: name, slot: slot) }

        var words: String {
            guard let slot else { return "the \(role ?? "") \(quoted(name ?? ""))" }
            return name.map { "\(quoted($0)) in slot \(slot)" } ?? "the first stop in slot \(slot)"
        }
    }

    /// Words or a yes and no: what a state or an event carries.
    enum Value: Codable, Equatable {
        case bool(Bool)
        case words(String)

        init(from decoder: any Decoder) throws {
            let box = try decoder.singleValueContainer()
            self = if let bool = try? box.decode(Bool.self) { .bool(bool) } else { .words(try box.decode(String.self)) }
        }

        func encode(to encoder: any Encoder) throws {
            var box = encoder.singleValueContainer()
            switch self {
            case .bool(let bool): try box.encode(bool)
            case .words(let words): try box.encode(words)
            }
        }

        var said: String {
            switch self {
            case .bool(let bool): "\(bool)"
            case .words(let words): quoted(words)
            }
        }
    }

    enum Press: Decodable, Equatable {
        case target(Target)
        case outside

        init(from decoder: any Decoder) throws {
            self = if let word = try? decoder.singleValueContainer().decode(String.self), word == "outside" { .outside } else { .target(try Target(from: decoder)) }
        }
    }

    struct Input: Decodable, Equatable {
        enum Origin: String, Decodable { case pointer, keyboard, assistiveTechnology = "assistive-technology" }
        var origin: Origin
        var key: String?
        var press: Press?
        var dismiss: Bool?

        var words: String {
            if let key { return "\(key) on the keyboard" }
            if dismiss != nil { return "an assistive-technology dismiss" }
            guard case .target(let target) = press else { return "a pointer press outside the component" }
            return "\(origin == .pointer ? "a pointer" : "an assistive-technology") press on \(target.words)"
        }
    }

    /// What an agent reads, by core's keys: `checked`, `expanded`, `open` and `value`.
    typealias State = [String: Value]
    static let stateKeys = ["checked", "expanded", "open", "value"]

    struct Fired: Codable, Equatable {
        var event: String
        var value: Value?
        var reason: String?
        var origin: String?

        /// Whether `got` is this event and carries all this one says; what this one leaves out isn't compared.
        func matches(_ got: Fired) -> Bool {
            event == got.event && (value == nil || value == got.value) && (reason == nil || reason == got.reason) && (origin == nil || origin == got.origin)
        }

        var words: String {
            let carries = [value.map { "value \($0.said)" }, reason.map { "reason \(quoted($0))" }, origin.map { "origin \(quoted($0))" }].compactMap(\.self)
            return carries.isEmpty ? event : "\(event) with \(carries.joined(separator: " and "))"
        }
    }

    struct Then: Decodable {
        var state: State?
        var fires: [Fired]
        var focus: Target?
        var announce: [String]
    }

    struct Step: Decodable {
        var input: Input
        var then: Then
    }

    struct Case: Decodable {
        struct Start: Decodable {
            var `case`: String
            var opener: Target?
            var state: State?
            var focus: Target?
        }
        var id: String
        var start: Start
        var steps: [Step]
    }

    struct Observation: Decodable {
        var state: State
        var fires: [Fired]
        var focus: Target?
        var announce: [String]
    }

    struct Difference: Codable, Equatable {
        var step: Int
        var field: String
        var key: String?
    }

    /// What differs, step by step, each step's in core's order. A step with no observation, or the other way round, is
    /// a `step` difference.
    static func differences(_ steps: [Step], _ observed: [Observation]) -> [Difference] {
        (0..<max(steps.count, observed.count)).flatMap { i -> [Difference] in
            guard i < steps.count, i < observed.count else { return [Difference(step: i + 1, field: "step")] }
            let want = steps[i].then, got = observed[i]
            var out = stateKeys.filter { want.state?[$0] != nil && want.state?[$0] != got.state[$0] }.map { Difference(step: i + 1, field: "state", key: $0) }
            if want.fires.count != got.fires.count || !zip(want.fires, got.fires).allSatisfy({ $0.matches($1) }) { out.append(Difference(step: i + 1, field: "fires")) }
            if let focus = want.focus, focus != got.focus { out.append(Difference(step: i + 1, field: "focus")) }
            if want.announce != got.announce { out.append(Difference(step: i + 1, field: "announce")) }
            return out
        }
    }

    /// What differs, as sentences with their fix, in core's words.
    static func problems(_ steps: [Step], _ observed: [Observation]) -> [String] {
        differences(steps, observed).map { d in
            guard d.step <= steps.count else {
                return "Step \(d.step) was observed, but the case has \(steps.count) \(steps.count == 1 ? "step" : "steps"). Fix: replay only the case's steps."
            }
            let want = steps[d.step - 1]
            guard d.step <= observed.count else {
                return "Step \(d.step) (\(want.input.words)) has no observation. Fix: replay every step of the case, in order, and observe after each."
            }
            let got = observed[d.step - 1], after = "After step \(d.step) (\(want.input.words))"
            switch d.field {
            case "state":
                let key = d.key ?? ""
                func said(_ state: State?) -> String { state?[key].map { "\(key) \($0.said)" } ?? "no \(key)" }
                return "\(after), an agent reads \(said(got.state)), where the case wants \(said(want.then.state)). Fix: make the input change what the component reports to assistive technology as the spec says."
            case "fires":
                func said(_ fires: [Fired]) -> String { fires.isEmpty ? "nothing" : fires.map(\.words).joined(separator: ", then ") }
                return "\(after), the app hears \(said(got.fires)), where the case wants \(said(want.then.fires)). Fix: report exactly these events to the app, in order, with what each carries."
            case "focus":
                return "\(after), focus is on \(got.focus?.words ?? "nothing"), where the case wants \(want.then.focus?.words ?? "nothing"). Fix: move focus as the spec's accessibility.keyboard says (claims focus.order and focus.returns)."
            default:
                func said(_ words: [String]) -> String { words.isEmpty ? "nothing" : words.map(quoted).joined(separator: ", then ") }
                return "\(after), it announced \(said(got.announce)), where the case wants \(said(want.then.announce)). Fix: announce a panel's title and description as it opens, and otherwise only what the case says."
            }
        }
    }

    /// The line web's cross-kit grid reads from the CI log (ourostack/ouro-ui#6207).
    static func line(_ spec: String, _ id: String, _ problems: [String]) -> String {
        guard let first = problems.first else { return "behaviour \(spec)/\(id): pass" }
        return "behaviour \(spec)/\(id): FAIL: \(first)\(problems.count > 1 ? " (\(problems.count - 1) more)" : "")"
    }

    /// The line for a case that waits. The grid reads only `pass` and `FAIL`, so it never counts this one.
    static func waitingLine(_ spec: String, _ id: String, _ why: String) -> String { "behaviour \(spec)/\(id): not run, \(why)" }

    /// The keys a replay can press, alone or with `Shift+` before them: each one's code on a Mac and what it types.
    static let keys: [String: (code: UInt16, characters: String)] = [
        "Tab": (48, "\t"), "Space": (49, " "), "Enter": (36, "\r"), "Escape": (53, "\u{1b}"),
        "ArrowDown": (125, "\u{F701}"), "ArrowUp": (126, "\u{F700}"),
    ]

    /// A case from core's JSON, or why this replay can't do all of it: `Case` drops a key it doesn't know, so a case is never
    /// replayed with a part of it left out.
    static func read(_ data: Data) -> (one: Case?, unknown: [String]) {
        let json = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
        let unknown = Self.unknown(json as Any)
        guard unknown.isEmpty else { return (nil, unknown) }
        do {
            return (try JSONDecoder().decode(Case.self, from: data), [])
        } catch let error as DecodingError {
            let at: DecodingError.Context? = switch error {
            case .typeMismatch(_, let context), .valueNotFound(_, let context), .keyNotFound(_, let context), .dataCorrupted(let context): context
            @unknown default: nil
            }
            let path = (at?.codingPath ?? []).map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".")
            return (nil, ["\(path.isEmpty ? "case" : path): \(at?.debugDescription ?? "it can't be read")"])
        } catch {
            return (nil, ["case: it can't be read"])
        }
    }

    /// What a case says that this replay can't do or compare, each by where it is. A value of the wrong type is `read`'s to find.
    private static func unknown(_ json: Any) -> [String] {
        typealias Object = [String: Any]
        var found: [String] = []
        func said(_ value: Any?) -> String {
            guard let value, let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys, .withoutEscapingSlashes]) else { return "is missing" }
            return String(decoding: data, as: UTF8.self)
        }
        @discardableResult func object(_ at: String, _ value: Any?, _ known: [String]) -> Object {
            guard let object = value as? Object else { found.append("\(at) \(said(value))"); return [:] }
            for key in object.keys.sorted() where !known.contains(key) || object[key] is NSNull {
                found.append(known.contains(key) ? "\(at).\(key) null" : "\(at).\(key)")
            }
            return object
        }
        func target(_ at: String, _ value: Any?) {
            let target = object(at, value, ["role", "name", "slot"])
            if !target.isEmpty, target["slot"] == nil, target["role"] == nil || target["name"] == nil { found.append("\(at) \(said(value))") }
        }
        func canPress(_ key: String) -> Bool {
            let parts = key.split(separator: "+").map(String.init)
            return parts.last.map { keys[$0] != nil } == true && (parts.count == 1 || parts.dropLast() == ["Shift"])
        }

        let one = object("case", json, ["id", "start", "steps"])
        let start = object("start", one["start"], ["case", "opener", "state", "focus"])
        if let state = start["state"] { object("start.state", state, stateKeys) }
        for key in ["opener", "focus"] where start[key] != nil { target("start.\(key)", start[key]) }
        for value in one["steps"] as? [Any] ?? [] {
            let step = object("step", value, ["input", "then"])
            let input = object("input", step["input"], ["origin", "key", "press", "dismiss"])
            if input.count != 2 || input["origin"] == nil { found.append("input \(said(step["input"]))") }
            var origins = ["pointer", "assistive-technology"]
            if let key = input["key"] {
                origins = ["keyboard"]
                if let key = key as? String, !canPress(key) { found.append("input.key \(said(key))") }
            }
            if let press = input["press"] {
                if press as? String == "outside" { origins = ["pointer"] } else { target("input.press", press) }
            }
            if let dismiss = input["dismiss"] {
                origins = ["assistive-technology"]
                if dismiss as? Bool != true { found.append("input.dismiss \(said(dismiss))") }
            }
            if let origin = input["origin"] as? String, !origins.contains(origin) { found.append("input.origin \(said(origin))") }
            let then = object("then", step["then"], ["state", "fires", "focus", "announce"])
            if let state = then["state"] { object("then.state", state, stateKeys) }
            if let focus = then["focus"] { target("then.focus", focus) }
            for fired in then["fires"] as? [Any] ?? [] { object("then.fires", fired, ["event", "value", "reason", "origin"]) }
        }
        return found
    }

    /// Words as JSON writes them, as core's sentences do.
    static func quoted(_ words: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return (try? encoder.encode(words)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\(words)\""
    }
}
