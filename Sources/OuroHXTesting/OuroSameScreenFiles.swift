public import Foundation

// Journeys and readings as files: JSON that keeps its keys in order, what a well-formed journey and reading hold (core's
// journeyProblems and readingProblems, word for word), and the journeys vendored in OuroHXTesting's resources.

extension OuroSameScreen {
    /// A JSON value whose objects keep their keys in the order they were written, as a JavaScript object does: a reading's
    /// steps are in the journey's order, and a duplicate key keeps its first place and its last value.
    public enum JSON: Sendable, Hashable, ExpressibleByDictionaryLiteral, ExpressibleByArrayLiteral, ExpressibleByStringLiteral,
        ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral {
        case null
        case bool(Bool)
        case number(Double)
        case string(String)
        case array([JSON])
        case object([Member])

        public struct Member: Sendable, Hashable {
            public var key: String
            public var value: JSON

            public init(_ key: String, _ value: JSON) {
                self.key = key
                self.value = value
            }
        }

        public init(dictionaryLiteral elements: (String, JSON)...) {
            var members: [Member] = []
            for (key, value) in elements { Self.put(key, value, in: &members) }
            self = .object(members)
        }

        public init(arrayLiteral elements: JSON...) { self = .array(elements) }
        public init(stringLiteral value: String) { self = .string(value) }
        public init(floatLiteral value: Double) { self = .number(value) }
        public init(integerLiteral value: Int) { self = .number(Double(value)) }
        public init(booleanLiteral value: Bool) { self = .bool(value) }

        /// Sets `key`, in place when the object has it already.
        static func put(_ key: String, _ value: JSON, in members: inout [Member]) {
            if let at = members.firstIndex(where: { $0.key == key }) { members[at].value = value } else { members.append(Member(key, value)) }
        }

        /// A member's value; nil when this isn't an object or has no such key.
        public subscript(key: String) -> JSON? {
            get {
                guard case .object(let members) = self else { return nil }
                return members.first { $0.key == key }?.value
            }
            set {
                guard case .object(var members) = self else { return }
                if let newValue { Self.put(key, newValue, in: &members) } else { members.removeAll { $0.key == key } }
                self = .object(members)
            }
        }

        /// A list's item; nil when this isn't a list or has no such item. Setting one past the end does nothing.
        public subscript(index: Int) -> JSON? {
            get {
                guard case .array(let items) = self, items.indices.contains(index) else { return nil }
                return items[index]
            }
            set {
                guard case .array(var items) = self, items.indices.contains(index), let newValue else { return }
                items[index] = newValue
                self = .array(items)
            }
        }

        /// An object's keys, in order; none for any other value.
        public var keys: [String] {
            if case .object(let members) = self { members.map(\.key) } else { [] }
        }

        public var string: String? { if case .string(let s) = self { s } else { nil } }
        public var number: Double? { if case .number(let n) = self { n } else { nil } }
        public var array: [JSON]? { if case .array(let a) = self { a } else { nil } }
        public var isObject: Bool { if case .object = self { true } else { false } }

        /// Reads JSON text. Throws ``OuroSameScreen/Unreadable`` on anything that isn't one JSON value.
        public static func parse(_ data: Data) throws -> JSON {
            var parser = Parser(bytes: Array(data))
            parser.space()
            let value = try parser.value()
            parser.space()
            guard parser.at == parser.bytes.count else { throw parser.fail("text after the value") }
            return value
        }

        public static func parse(_ text: String) throws -> JSON { try parse(Data(text.utf8)) }

        /// The value as JSON text, as JavaScript's `JSON.stringify(value, null, indent)` writes it: compact with no
        /// indent, and otherwise one member or item a line.
        public func text(indent: Int = 0) -> String {
            var out = ""
            write(to: &out, indent: indent, depth: 0)
            return out
        }

        private func write(to out: inout String, indent: Int, depth: Int) {
            let gap = indent > 0 ? "\n" + String(repeating: " ", count: indent * (depth + 1)) : ""
            let close = indent > 0 ? "\n" + String(repeating: " ", count: indent * depth) : ""
            switch self {
            case .null: out += "null"
            case .bool(let b): out += b ? "true" : "false"
            case .number(let n): out += OuroSameScreen.numberText(n)
            case .string(let s): out += OuroSameTree.json(s)
            case .array(let items):
                guard !items.isEmpty else { out += "[]"; return }
                out += "["
                for (k, item) in items.enumerated() {
                    out += (k > 0 ? "," : "") + gap
                    item.write(to: &out, indent: indent, depth: depth + 1)
                }
                out += close + "]"
            case .object(let members):
                guard !members.isEmpty else { out += "{}"; return }
                out += "{"
                for (k, member) in members.enumerated() {
                    out += (k > 0 ? "," : "") + gap + OuroSameTree.json(member.key) + (indent > 0 ? ": " : ":")
                    member.value.write(to: &out, indent: indent, depth: depth + 1)
                }
                out += close + "}"
            }
        }
    }

    /// A file that can't be read as a journey, a reading or core's cases.
    public struct Unreadable: Error, CustomStringConvertible {
        public let description: String
    }

    /// Reads JSON text: RFC 8259, objects keeping their key order. A reading is flat and a journey nests a few levels,
    /// so it reads no deeper than 64.
    private struct Parser {
        let bytes: [UInt8]
        var at = 0
        var depth = 0

        func fail(_ reason: String) -> Unreadable { Unreadable(description: "JSON at byte \(at): \(reason)") }

        mutating func space() {
            while at < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[at]) { at += 1 }
        }

        mutating func literal(_ word: String, _ value: JSON) throws -> JSON {
            let w = Array(word.utf8)
            guard bytes.count - at >= w.count, Array(bytes[at..<at + w.count]) == w else { throw fail("expected \(word)") }
            at += w.count
            return value
        }

        mutating func value() throws -> JSON {
            guard at < bytes.count else { throw fail("the text ends before its value") }
            switch bytes[at] {
            case UInt8(ascii: "{"):
                depth += 1
                guard depth <= 64 else { throw fail("nested more than 64 deep") }
                defer { depth -= 1 }
                at += 1
                space()
                var members: [JSON.Member] = []
                if at < bytes.count, bytes[at] == UInt8(ascii: "}") { at += 1; return .object(members) }
                while true {
                    space()
                    guard at < bytes.count, bytes[at] == UInt8(ascii: "\"") else { throw fail("expected a key") }
                    let key = try string()
                    space()
                    guard at < bytes.count, bytes[at] == UInt8(ascii: ":") else { throw fail("expected a colon") }
                    at += 1
                    space()
                    JSON.put(key, try value(), in: &members)
                    space()
                    guard at < bytes.count else { throw fail("the object never ends") }
                    if bytes[at] == UInt8(ascii: ",") { at += 1; continue }
                    guard bytes[at] == UInt8(ascii: "}") else { throw fail("expected a comma or a closing brace") }
                    at += 1
                    return .object(members)
                }
            case UInt8(ascii: "["):
                depth += 1
                guard depth <= 64 else { throw fail("nested more than 64 deep") }
                defer { depth -= 1 }
                at += 1
                space()
                var items: [JSON] = []
                if at < bytes.count, bytes[at] == UInt8(ascii: "]") { at += 1; return .array(items) }
                while true {
                    space()
                    items.append(try value())
                    space()
                    guard at < bytes.count else { throw fail("the list never ends") }
                    if bytes[at] == UInt8(ascii: ",") { at += 1; continue }
                    guard bytes[at] == UInt8(ascii: "]") else { throw fail("expected a comma or a closing bracket") }
                    at += 1
                    return .array(items)
                }
            case UInt8(ascii: "\""): return .string(try string())
            case UInt8(ascii: "t"): return try literal("true", .bool(true))
            case UInt8(ascii: "f"): return try literal("false", .bool(false))
            case UInt8(ascii: "n"): return try literal("null", .null)
            default: return .number(try number())
            }
        }

        mutating func number() throws -> Double {
            let start = at
            func digits() -> Int {
                let from = at
                while at < bytes.count, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(bytes[at]) { at += 1 }
                return at - from
            }
            if at < bytes.count, bytes[at] == UInt8(ascii: "-") { at += 1 }
            let whole = at
            guard digits() > 0 else { throw fail("expected a value") }
            guard bytes[whole] != UInt8(ascii: "0") || at - whole == 1 else { throw fail("a number starts with 0") }
            if at < bytes.count, bytes[at] == UInt8(ascii: ".") {
                at += 1
                guard digits() > 0 else { throw fail("expected digits after a decimal point") }
            }
            if at < bytes.count, bytes[at] == UInt8(ascii: "e") || bytes[at] == UInt8(ascii: "E") {
                at += 1
                if at < bytes.count, bytes[at] == UInt8(ascii: "+") || bytes[at] == UInt8(ascii: "-") { at += 1 }
                guard digits() > 0 else { throw fail("expected an exponent") }
            }
            guard let n = Double(String(decoding: bytes[start..<at], as: UTF8.self)), n.isFinite else { throw fail("a number out of range") }
            return n
        }

        mutating func hex4() throws -> UInt32 {
            guard bytes.count - at >= 4, let n = UInt32(String(decoding: bytes[at..<at + 4], as: UTF8.self), radix: 16) else { throw fail("expected four hex digits") }
            at += 4
            return n
        }

        mutating func string() throws -> String {
            at += 1
            var out: [UInt8] = []
            while true {
                guard at < bytes.count else { throw fail("the text never ends") }
                let b = bytes[at]
                at += 1
                switch b {
                case UInt8(ascii: "\""): return String(decoding: out, as: UTF8.self)
                case UInt8(ascii: "\\"):
                    guard at < bytes.count else { throw fail("the text never ends") }
                    let e = bytes[at]
                    at += 1
                    switch e {
                    case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"): out.append(e)
                    case UInt8(ascii: "b"): out.append(0x08)
                    case UInt8(ascii: "f"): out.append(0x0C)
                    case UInt8(ascii: "n"): out.append(0x0A)
                    case UInt8(ascii: "r"): out.append(0x0D)
                    case UInt8(ascii: "t"): out.append(0x09)
                    case UInt8(ascii: "u"):
                        var code = try hex4()
                        // A surrogate pair is one character; a lone surrogate, which Swift's text can't hold, is U+FFFD.
                        if (0xD800...0xDBFF).contains(code), bytes.count - at >= 6, bytes[at] == UInt8(ascii: "\\"), bytes[at + 1] == UInt8(ascii: "u") {
                            let mark = at
                            at += 2
                            let low = try hex4()
                            if (0xDC00...0xDFFF).contains(low) { code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00) } else { at = mark }
                        }
                        out.append(contentsOf: Array(String(Unicode.Scalar(code).map(Character.init) ?? "\u{FFFD}").utf8))
                    default: throw fail("an unknown escape")
                    }
                default:
                    guard b >= 0x20 else { throw fail("a control character in text") }
                    out.append(b)
                }
            }
        }
    }

    // MARK: Reading journeys, readings and cases

    private static func unreadable(_ what: String) -> Unreadable { Unreadable(description: "\(what). Fix: check it with journeyProblems or readingProblems first.") }

    private static func strings(_ json: JSON?) -> [String]? {
        guard let items = json?.array else { return nil }
        let out = items.compactMap(\.string)
        return out.count == items.count ? out : nil
    }

    /// `value`, or a throw saying `what` is wrong when there is none.
    static func need<T>(_ value: T?, _ what: String) throws -> T {
        guard let value else { throw Unreadable(description: what) }
        return value
    }

    private static func int(_ json: JSON?) -> Int? {
        guard let n = json?.number, n.rounded() == n, abs(n) < 1e15 else { return nil }
        return Int(n)
    }

    /// Core's journey `name` (`<name>.journey.json`), vendored in OuroHXTesting's `Resources/Journeys` and pinned in
    /// core-provenance.json.
    public static func journeyFile(named name: String) throws -> JSON {
        guard let url = Bundle.module.url(forResource: "\(name).journey", withExtension: "json", subdirectory: "Journeys") else {
            throw Unreadable(description: "\(name).journey.json is missing from OuroHXTesting's Resources/Journeys. Fix: vendor it from ouro-ui-core's standard/hx/journeys and pin it in core-provenance.json.")
        }
        return try JSON.parse(Data(contentsOf: url))
    }

    /// Web's recorded reading of the journey `name` (`<name>.web.json`), vendored beside the journey; nil when
    /// it isn't, because web hasn't recorded that journey in core.
    public static func webReadingFile(named name: String) throws -> JSON? {
        guard let url = Bundle.module.url(forResource: "\(name).web", withExtension: "json", subdirectory: "Journeys") else { return nil }
        return try JSON.parse(Data(contentsOf: url))
    }
}

extension OuroSameScreen.Box {
    public init(json: OuroSameScreen.JSON) throws {
        guard let x = json["x"]?.number, let y = json["y"]?.number, let width = json["width"]?.number, let height = json["height"]?.number else {
            throw OuroSameScreen.Unreadable(description: "a box isn't { x, y, width, height }")
        }
        self.init(x: x, y: y, width: width, height: height)
    }

    public var json: OuroSameScreen.JSON { ["x": .number(x), "y": .number(y), "width": .number(width), "height": .number(height)] }
}

extension OuroSameScreen.Node {
    public init(json: OuroSameScreen.JSON) throws {
        guard let role = json["role"]?.string, let name = json["name"]?.string, let box = json["box"] else {
            throw OuroSameScreen.Unreadable(description: "a node has no role, name or box")
        }
        let states = try json["states"].map { try OuroSameScreen.need(OuroSameScreen.strings($0), "a node's states aren't a list of text") }
        let focus = try json["focus"].map { try OuroSameScreen.need(OuroSameScreen.int($0), "a node's focus isn't a whole number") }
        self.init(role: role, name: name, states: states, value: json["value"]?.string, focus: focus, box: try OuroSameScreen.Box(json: box))
    }

    /// The node as a reading writes it: role, name, states, value, focus and box, leaving out what it hasn't.
    public var json: OuroSameScreen.JSON {
        var out: OuroSameScreen.JSON = ["role": .string(role), "name": .string(name)]
        if let states { out["states"] = .array(states.map(OuroSameScreen.JSON.string)) }
        if let value { out["value"] = .string(value) }
        if let focus { out["focus"] = .number(Double(focus)) }
        out["box"] = box.json
        return out
    }
}

extension OuroSameScreen.Steps {
    /// Each step's nodes, keyed by step id, in the order the object lists them.
    public init(json: OuroSameScreen.JSON) throws {
        guard case .object(let members) = json else { throw OuroSameScreen.Unreadable(description: "steps aren't an object") }
        self.init()
        for member in members {
            guard let nodes = member.value.array else { throw OuroSameScreen.Unreadable(description: "step \(member.key) isn't a list of nodes") }
            self[member.key] = try nodes.map(OuroSameScreen.Node.init(json:))
        }
    }

    public var json: OuroSameScreen.JSON { .object(ids.map { OuroSameScreen.JSON.Member($0, .array((self[$0] ?? []).map(\.json))) }) }
}

extension OuroSameScreen.Reading {
    /// A reading from its JSON; check it with ``OuroSameScreen/readingProblems(_:_:)`` first.
    public init(json: OuroSameScreen.JSON) throws {
        guard let journey = json["journey"]?.string, let version = json["version"]?.string, let platform = json["platform"]?.string,
              let width = json["screen"]?["width"]?.number, let height = json["screen"]?["height"]?.number, let steps = json["steps"] else {
            throw OuroSameScreen.Unreadable(description: "a reading isn't { journey, version, platform, screen, steps }")
        }
        self.init(journey: journey, version: version, platform: platform, screen: .init(width: width, height: height), steps: try .init(json: steps))
    }

    /// The reading as core's rule writes it: journey, version, platform, screen and steps.
    public var json: OuroSameScreen.JSON {
        ["journey": .string(journey), "version": .string(version), "platform": .string(platform),
         "screen": ["width": .number(screen.width), "height": .number(screen.height)], "steps": steps.json]
    }
}

extension OuroSameScreen.Allowance {
    public init(json: OuroSameScreen.JSON) throws {
        guard let field = json["field"]?.string.flatMap(OuroSameScreen.Field.init(rawValue:)), let why = json["why"]?.string else {
            throw OuroSameScreen.Unreadable(description: "an allowance has no field or why")
        }
        let node = json["node"].map { OuroSameScreen.NodeRef(role: $0["role"]?.string, name: $0["name"]?.string) }
        let edges = try json["edges"].map { list in
            try OuroSameScreen.need(OuroSameScreen.strings(list), "an allowance's edges aren't a list of text").map { try OuroSameScreen.need(OuroSameScreen.Edge(rawValue: $0), "an allowance's edge is \($0)") }
        }
        self.init(step: json["step"]?.string, node: node, field: field, edges: edges, why: why, until: json["until"]?.string, issue: json["issue"]?.string)
    }
}

extension OuroSameScreen.Allowances {
    public init(json: OuroSameScreen.JSON) throws {
        guard let conventions = json["conventions"]?.array, let gaps = json["gaps"]?.array else {
            throw OuroSameScreen.Unreadable(description: "a platform's allowances aren't { conventions, gaps }")
        }
        self.init(conventions: try conventions.map(OuroSameScreen.Allowance.init(json:)), gaps: try gaps.map(OuroSameScreen.Allowance.init(json:)))
    }
}

extension OuroSameScreen.Journey {
    /// A journey from its JSON; check it with ``OuroSameScreen/journeyProblems(_:)`` first.
    public init(json: OuroSameScreen.JSON) throws {
        guard let name = json["name"]?.string, let version = json["version"]?.string, let summary = json["summary"]?.string,
              let width = json["screen"]?["width"]?.number, let height = json["screen"]?["height"]?.number, let steps = json["steps"]?.array,
              case .object(let platforms) = json["platforms"] ?? .null else {
            throw OuroSameScreen.Unreadable(description: "a journey isn't { name, version, summary, screen, steps, platforms }")
        }
        self.name = name
        self.version = version
        self.summary = summary
        screen = .init(width: width, height: height)
        self.steps = try steps.map { step in
            guard let id = step["id"]?.string, let person = step["person"]?.string else { throw OuroSameScreen.Unreadable(description: "a journey's step has no id or person") }
            let press = step["press"].map { OuroSameScreen.NodeRef(role: $0["role"]?.string, name: $0["name"]?.string) }
            return Step(id: id, key: step["key"]?.string, press: press, person: person)
        }
        var allowances: [String: OuroSameScreen.Allowances] = [:]
        for member in platforms { allowances[member.key] = try .init(json: member.value) }
        self.platforms = allowances
    }
}

extension OuroSameScreen.AllowanceRef {
    /// `{ "convention": i }` or `{ "gap": i }`, as core's cases write it.
    init(json: OuroSameScreen.JSON) throws {
        if let i = OuroSameScreen.int(json["convention"]) { self = .convention(i) } else if let i = OuroSameScreen.int(json["gap"]) { self = .gap(i) } else {
            throw OuroSameScreen.Unreadable(description: "an allowance reference isn't { convention } or { gap }")
        }
    }
}

extension OuroSameScreen.Difference {
    /// A difference as core's cases write it.
    init(json: OuroSameScreen.JSON) throws {
        guard let step = json["step"]?.string, let field = json["field"]?.string.flatMap(OuroSameScreen.Field.init(rawValue:)) else {
            throw OuroSameScreen.Unreadable(description: "a difference has no step or field")
        }
        let edges = try json["edges"].map { list in
            try OuroSameScreen.need(OuroSameScreen.strings(list), "a difference's edges aren't a list of text").map { try OuroSameScreen.need(OuroSameScreen.Edge(rawValue: $0), "a difference's edge is \($0)") }
        }
        self.init(step: step, field: field, web: OuroSameScreen.int(json["web"]), native: OuroSameScreen.int(json["native"]), edges: edges,
                  allowedBy: try json["allowedBy"].map(OuroSameScreen.AllowanceRef.init(json:)), endedGap: OuroSameScreen.int(json["endedGap"]))
    }
}

// MARK: What a well-formed journey and reading hold

extension OuroSameScreen {
    private static func isRecord(_ v: JSON?) -> Bool { v?.isObject == true }
    private static func isNumber(_ v: JSON?) -> Bool { v?.number?.isFinite == true }
    private static func isInteger(_ v: JSON?) -> Bool { v?.number.map { $0.isFinite && $0.rounded() == $0 } == true }
    private static func includes(_ list: [String], _ v: JSON?) -> Bool { v?.string.map(list.contains) == true }
    private static func extraKeys(_ v: JSON, _ allowed: [String]) -> [String] { v.keys.filter { !allowed.contains($0) } }
    /// JavaScript's `JSON.stringify(v)`, and `undefined` for a value that isn't there.
    private static func stringify(_ v: JSON?) -> String { v?.text() ?? "undefined" }

    /// JavaScript's white space and line terminators, which its `trim` removes and its `\S` doesn't match.
    private static func isSpace(_ s: Unicode.Scalar) -> Bool {
        [0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x20, 0xA0, 0x1680, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF].contains(s.value) || (0x2000...0x200A).contains(s.value)
    }

    private static func trimmed(_ s: String) -> String {
        let scalars = Array(s.unicodeScalars)
        guard let first = scalars.firstIndex(where: { !isSpace($0) }), let last = scalars.lastIndex(where: { !isSpace($0) }) else { return "" }
        var out = String.UnicodeScalarView()
        out.append(contentsOf: scalars[first...last])
        return String(out)
    }

    private static func isSentence(_ v: JSON?) -> Bool {
        guard let s = v?.string else { return false }
        let t = trimmed(s)
        return t.utf16.count > 1 && t.hasSuffix(".")
    }

    private static func isDigit(_ s: Unicode.Scalar) -> Bool { ("0"..."9").contains(s) }

    /// A real day written yyyy-mm-dd, as core's `isDay` reads one.
    static func isDay(_ v: JSON?) -> Bool {
        guard let s = v?.string else { return false }
        let parts = s.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.map(\.count) == [4, 2, 2], parts.allSatisfy({ $0.unicodeScalars.allSatisfy(isDigit) }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]), (1...12).contains(month) else { return false }
        let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
        return (1...[31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1]).contains(day)
    }

    /// Lowercase words joined by hyphens: core's ID, `^[a-z][a-z0-9]*(-[a-z0-9]+)*$`.
    private static func isID(_ v: JSON?) -> Bool {
        guard let s = v?.string, let first = s.unicodeScalars.first, ("a"..."z").contains(first) else { return false }
        return s.split(separator: "-", omittingEmptySubsequences: false).allSatisfy { part in
            !part.isEmpty && part.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || isDigit($0) }
        }
    }

    private static func isSemver(_ v: JSON?) -> Bool {
        guard let parts = v?.string?.split(separator: ".", omittingEmptySubsequences: false), parts.count == 3 else { return false }
        return parts.allSatisfy { !$0.isEmpty && $0.unicodeScalars.allSatisfy(isDigit) }
    }

    private static func isIssue(_ v: JSON?) -> Bool {
        guard let s = v?.string, s.hasPrefix("https://") else { return false }
        let rest = s.unicodeScalars.dropFirst(8)
        return !rest.isEmpty && !rest.contains(where: isSpace)
    }

    private static func componentProblems(_ c: JSON, _ at: String) -> [String] {
        guard c.isObject, isID(c["component"]) else { return ["\(at) isn't a component. Fix: write { component, props, slots, events }, with a spec's name as component."] }
        var problems = extraKeys(c, ["component", "props", "slots", "events"]).map { "\(at) has \"\($0)\", which a component doesn't. Fix: remove it." }
        if let props = c["props"] {
            let values: [JSON] = if case .object(let members) = props { members.map(\.value) } else { [] }
            let simple = values.allSatisfy { if case .string = $0 { true } else if case .number = $0 { true } else if case .bool = $0 { true } else { false } }
            if !props.isObject || !simple { problems.append("\(at)'s props aren't an object of strings, numbers and booleans. Fix: give each prop one of those.") }
        }
        if let events = c["events"], strings(events) == nil { problems.append("\(at)'s events aren't a list of event names. Fix: list the spec's events the app handles.") }
        if let slots = c["slots"] {
            if case .object(let members) = slots {
                for member in members {
                    guard let kids = member.value.array else {
                        problems.append("\(at)'s slot \"\(member.key)\" isn't a list. Fix: list the components it holds.")
                        continue
                    }
                    for (i, kid) in kids.enumerated() { problems += componentProblems(kid, "\(at).slots.\(member.key)[\(i)]") }
                }
            } else {
                problems.append("\(at)'s slots aren't an object. Fix: key each slot's components by the slot's name.")
            }
        }
        return problems
    }

    private static func allowanceProblems(_ a: JSON, _ at: String, gap: Bool, steps: [String]) -> [String] {
        guard a.isObject else { return ["\(at) isn't an object. Fix: write { field, why }, with step and node to narrow it."] }
        let allowed = gap ? ["step", "node", "field", "edges", "why", "until", "issue"] : ["step", "node", "field", "edges", "why"]
        var problems = extraKeys(a, allowed).map { k in
            k == "until" || k == "issue"
                ? "\(at) is a convention with \(k). Fix: a convention is meant and has no end; make it a gap if it's owed a fix."
                : "\(at) has \"\(k)\", which an allowance doesn't. Fix: remove it."
        }
        let fields = Field.allCases.filter { $0 != .step }.map(\.rawValue)
        if !includes(fields, a["field"]) { problems.append("\(at)'s field is \(stringify(a["field"])). Fix: one of \(fields.joined(separator: ", ")).") }
        if let step = a["step"], !includes(steps, step) {
            problems.append("\(at)'s step \(stringify(step)) isn't one of the journey's. Fix: name a step's id, or leave step out for every step.")
        }
        if let node = a["node"] {
            if !node.isObject || !extraKeys(node, ["role", "name"]).isEmpty || (node["role"] == nil && node["name"] == nil) {
                problems.append("\(at)'s node isn't { role, name }. Fix: give its role, its name or both, or leave node out for every node.")
            } else {
                if let role = node["role"], !includes(roles, role) { problems.append("\(at)'s node role \(stringify(role)) isn't a role. Fix: one of \(roles.joined(separator: ", ")).") }
                if let name = node["name"], name.string == nil { problems.append("\(at)'s node name isn't text. Fix: write the name as the reading has it.") }
            }
        }
        if let edges = a["edges"] {
            let names = strings(edges)
            let edgeNames = Edge.allCases.map(\.rawValue)
            if a["field"]?.string != "box" || names == nil || names?.isEmpty == true || names?.allSatisfy(edgeNames.contains) != true || Set(names ?? []).count != names?.count {
                problems.append("\(at)'s edges are \(stringify(edges)). Fix: only a box allowance lists edges, each of \(edgeNames.joined(separator: ", ")) once.")
            }
        }
        if !isSentence(a["why"]) { problems.append("\(at) doesn't say why. Fix: say why in a sentence.") }
        if gap {
            if !isDay(a["until"]) { problems.append("\(at) has no last day. Fix: give until as yyyy-mm-dd, the last day it allows the difference.") }
            if !isIssue(a["issue"]) { problems.append("\(at) names no issue. Fix: link the issue that tracks its fix, as an https URL.") }
        }
        return problems
    }

    /// Every way a journey is malformed, each with its fix; empty when it is well formed. It doesn't check the screen's
    /// components against their specs; core's tests do.
    public static func journeyProblems(_ journey: JSON) -> [String] {
        guard journey.isObject else { return ["The journey isn't a JSON object. Fix: write { name, version, summary, screen, steps, platforms }."] }
        let j = journey
        var problems = extraKeys(j, ["name", "version", "summary", "screen", "steps", "platforms"]).map { "The journey has \"\($0)\", which a journey doesn't. Fix: remove it." }
        if !isID(j["name"]) { problems.append("The journey's name is \(stringify(j["name"])). Fix: lowercase words joined by hyphens, such as \"list\".") }
        if !isSemver(j["version"]) { problems.append("The journey's version is \(stringify(j["version"])). Fix: semver, such as \"1.0.0\".") }
        if !isSentence(j["summary"]) { problems.append("The journey has no summary. Fix: say in a sentence what a person does on the screen.") }
        let screen: JSON = j["screen"].flatMap { $0.isObject ? $0 : nil } ?? [:]
        let width = screen["width"]?.number, height = screen["height"]?.number
        if !isNumber(screen["width"]) || !isNumber(screen["height"]) || (width ?? 0) <= 0 || (height ?? 0) <= 0 {
            problems.append("The journey's screen has no size. Fix: give width and height in points.")
        }
        if let content = screen["content"]?.array, !content.isEmpty {
            for (i, c) in content.enumerated() { problems += componentProblems(c, "screen.content[\(i)]") }
        } else {
            problems.append("The journey's screen holds nothing. Fix: list its components in screen.content, top to bottom.")
        }
        let steps = j["steps"]?.array ?? []
        if steps.isEmpty { problems.append("The journey has no steps. Fix: start with a step that opens the screen.") }
        var ids: [String] = []
        for (i, s) in steps.enumerated() {
            let at = "steps[\(i)]"
            guard s.isObject else {
                problems.append("\(at) isn't an object. Fix: write { id, key or press, person }.")
                continue
            }
            problems += extraKeys(s, ["id", "key", "press", "person"]).map { "\(at) has \"\($0)\", which a step doesn't. Fix: remove it." }
            if !isID(s["id"]) {
                problems.append("\(at)'s id is \(stringify(s["id"])). Fix: lowercase words joined by hyphens, such as \"tab-to-first-recipe\".")
            } else if let id = s["id"]?.string {
                if ids.contains(id) { problems.append("\(at)'s id \"\(id)\" is used twice. Fix: give each step its own id.") } else { ids.append(id) }
            }
            let acts = (s["key"] != nil ? 1 : 0) + (s["press"] != nil ? 1 : 0)
            if i == 0 && acts > 0 { problems.append("\(at) opens the screen, so it presses nothing. Fix: move the key or the press to a step of its own.") }
            if i > 0 && acts != 1 { problems.append("\(at) \(acts > 0 ? "presses a key and a node" : "does nothing"). Fix: give it one key or one press.") }
            if let key = s["key"], !includes(keys, key) { problems.append("\(at)'s key is \(stringify(key)). Fix: one of \(keys.joined(separator: ", ")).") }
            if let press = s["press"] {
                if !press.isObject || !extraKeys(press, ["role", "name"]).isEmpty || !includes(roles, press["role"]) || (press["name"]?.string ?? "").isEmpty {
                    problems.append("\(at)'s press isn't { role, name }. Fix: name the node it presses by a role from SCREEN_ROLES and its name.")
                }
            }
            if !isSentence(s["person"]) { problems.append("\(at) doesn't say what a person sees. Fix: say it in a sentence.") }
        }
        if case .object(let platforms) = j["platforms"] ?? .null {
            for member in platforms {
                let platform = member.key, allow = member.value
                if !nativePlatforms.contains(platform) {
                    problems.append("platforms.\(platform) isn't a native platform. Fix: one of \(nativePlatforms.joined(separator: ", ")); web is what each is compared with.")
                }
                guard allow.isObject, let conventions = allow["conventions"]?.array, let gaps = allow["gaps"]?.array, extraKeys(allow, ["conventions", "gaps"]).isEmpty else {
                    problems.append("platforms.\(platform) isn't { conventions, gaps }. Fix: give both lists, empty when there are none.")
                    continue
                }
                for (i, a) in conventions.enumerated() { problems += allowanceProblems(a, "platforms.\(platform).conventions[\(i)]", gap: false, steps: ids) }
                for (i, a) in gaps.enumerated() { problems += allowanceProblems(a, "platforms.\(platform).gaps[\(i)]", gap: true, steps: ids) }
            }
        } else {
            problems.append("The journey has no platforms. Fix: give each native platform { conventions: [], gaps: [] }.")
        }
        return problems
    }

    private static func nodeProblems(_ node: JSON, _ at: String) -> [String] {
        guard node.isObject else { return ["\(at) isn't an object. Fix: write { role, name, states, value, focus, box }."] }
        var problems = extraKeys(node, ["role", "name", "states", "value", "focus", "box"]).map { k in
            k == "children"
                ? "\(at) has children. Fix: a reading is flat; list each node after the one before it in reading order."
                : "\(at) has \"\(k)\", which a node doesn't. Fix: remove it."
        }
        if !includes(roles, node["role"]) { problems.append("\(at)'s role is \(stringify(node["role"])). Fix: map the platform's role to one of \(roles.joined(separator: ", ")).") }
        if node["name"]?.string == nil { problems.append("\(at) has no name. Fix: write its accessible name, or \"\" when it has none.") }
        if let list = node["states"] {
            let names = strings(list)
            if names == nil || names?.allSatisfy(states.contains) != true || Set(names ?? []).count != names?.count {
                problems.append("\(at)'s states are \(stringify(list)). Fix: list each that holds once, from \(states.joined(separator: ", ")).")
            }
        }
        if let value = node["value"], value.string == nil { problems.append("\(at)'s value isn't text. Fix: write it as text, as assistive technology reads it.") }
        if let focus = node["focus"], !isInteger(focus) || (focus.number ?? 0) < 1 {
            problems.append("\(at)'s focus is \(stringify(focus)). Fix: its place in the focus order, from 1, or no focus when Tab can't reach it.")
        }
        let box = node["box"] ?? .null
        let sizes = [box["width"]?.number, box["height"]?.number]
        if !box.isObject || !["x", "y", "width", "height"].allSatisfy({ isNumber(box[$0]) }) || sizes.contains(where: { ($0 ?? 0) < 0 }) || !extraKeys(box, ["x", "y", "width", "height"]).isEmpty {
            problems.append("\(at)'s box isn't { x, y, width, height }. Fix: give its frame in points from the screen's top-left corner, with no negative size.")
        }
        return problems
    }

    /// Every way a kit's reading of a journey is malformed, each with its fix; empty when it can be compared.
    public static func readingProblems(_ journey: Journey, _ reading: JSON) -> [String] {
        guard reading.isObject else { return ["The reading isn't a JSON object. Fix: write { journey, version, platform, screen, steps }."] }
        let r = reading
        var problems = extraKeys(r, ["journey", "version", "platform", "screen", "steps"]).map { "The reading has \"\($0)\", which a reading doesn't. Fix: remove it." }
        if r["journey"]?.string != journey.name {
            problems.append("The reading is of the journey \(stringify(r["journey"])), not \"\(journey.name)\". Fix: compare readings of one journey.")
        } else if r["version"]?.string != journey.version {
            problems.append("The reading ran version \(stringify(r["version"])) of the journey, which is now \(journey.version). Fix: run the journey again and write its reading.")
        }
        if !includes(["web"] + nativePlatforms, r["platform"]) {
            problems.append("The reading's platform is \(stringify(r["platform"])). Fix: one of web, \(nativePlatforms.joined(separator: ", ")).")
        }
        let screen = r["screen"] ?? .null
        if !screen.isObject || !isNumber(screen["width"]) || !isNumber(screen["height"]) {
            problems.append("The reading has no screen size. Fix: write screen: { width, height }, in points.")
        } else if let width = screen["width"]?.number, let height = screen["height"]?.number,
                  abs(width - journey.screen.width) > boxTolerance + boxSlack || abs(height - journey.screen.height) > boxTolerance + boxSlack {
            problems.append("The reading's screen is \(points(width)) × \(points(height)), and the journey's is \(numberText(journey.screen.width)) × \(numberText(journey.screen.height)). Fix: lay the screen out at the journey's size.")
        }
        guard case .object(let steps) = r["steps"] ?? .null else { return problems + ["The reading has no steps. Fix: key each step's nodes by the step's id."] }
        let ids = journey.steps.map(\.id)
        let read = steps.map(\.key)
        if read != ids {
            problems.append("The reading's steps are \(read.isEmpty ? "none" : read.joined(separator: ", ")), and the journey's are \(ids.joined(separator: ", ")). Fix: read the screen after every step, in the journey's order, keyed by the step's id.")
        }
        for step in steps {
            let id = step.key
            guard let nodes = step.value.array else {
                problems.append("Step \"\(id)\" isn't a list of nodes. Fix: list the screen's nodes in the order a screen reader reads them.")
                continue
            }
            for (i, node) in nodes.enumerated() { problems += nodeProblems(node, "Step \"\(id)\", node \(i)") }
            let focus = nodes.compactMap { $0.isObject && isInteger($0["focus"]) ? $0["focus"]?.number : nil }.sorted()
            if !focus.enumerated().allSatisfy({ $0.element == Double($0.offset + 1) }) {
                problems.append("Step \"\(id)\"'s focus order is \(listed(focus.map(numberText))). Fix: number the stops Tab reaches 1, 2, 3 and on, each once.")
            }
            if nodes.filter({ $0["states"]?.array?.contains(.string("focused")) == true }).count > 1 {
                problems.append("Step \"\(id)\" has more than one focused node. Fix: mark only the node that has keyboard focus.")
            }
        }
        return problems
    }
}
