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

    /// A finger's drag: `distance` is the share of the target's visible height it covers, in `durationMs`.
    struct Drag: Decodable, Equatable {
        var target: Target
        var direction: String
        var distance: Double
        var durationMs: Double
        var scroll: String
    }

    struct Input: Decodable, Equatable {
        enum Origin: String, Decodable { case pointer, keyboard, assistiveTechnology = "assistive-technology" }
        var origin: Origin
        var key: String?
        var press: Press?
        var dismiss: Bool?
        var drag: Drag?

        var words: String {
            if let key { return "\(key) on the keyboard" }
            if dismiss != nil { return "an assistive-technology dismiss" }
            if let drag { return "a touch drag down in slot \(drag.target.slot ?? "")" }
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
        /// Whether it takes a finger, which a Mac doesn't have.
        var needsTouch: Bool { steps.contains { $0.input.drag != nil } }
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

    /// Words as JSON writes them, as core's sentences do.
    static func quoted(_ words: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return (try? encoder.encode(words)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\(words)\""
    }
}
