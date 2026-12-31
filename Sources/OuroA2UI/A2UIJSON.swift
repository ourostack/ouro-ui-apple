import Foundation

/// A JSON value that keeps its objects' key order, so what this package writes matches what core's reference resolver
/// writes (JavaScript's `JSON.stringify`) byte for byte, which is how the conformance cases are checked.
///
/// Reading, writing, comparing and walking a value keep their own stack, so a value nested as deep as the reader
/// reads (``maxReadDepth``) can't exhaust a thread's stack.
public enum A2UIJSON: Sendable, Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([A2UIJSON])
    case object(A2UIObject)

    /// How many lists and objects deep the reader reads: twice ``ComposedTree/maxNesting``, as Android's reader reads
    /// (ouro-ui-android `ComposedJson.kt`). The validators refuse a value nested past ``ComposedTree/maxNesting``, and
    /// the reader reads deeper so that they, not the reader, do the refusing (ouro-ui-core#205); text nested past this
    /// is refused as it is read.
    public static let maxReadDepth = 512

    /// Reads JSON text. Throws ``A2UIJSONError`` on anything that isn't one JSON value, or that nests more than
    /// ``maxReadDepth`` lists and objects deep.
    public static func parse(_ data: Data) throws -> A2UIJSON { try parse(data, maxDepth: maxReadDepth) }

    /// The same with another limit, for core's case files, which nest a case's tree inside their own lists and objects.
    static func parse(_ data: Data, maxDepth: Int) throws -> A2UIJSON {
        var p = Parser(bytes: Array(data), maxDepth: maxDepth)
        p.space()
        let v = try p.value()
        p.space()
        guard p.i == p.bytes.count else { throw A2UIJSONError(offset: p.i, reason: "text after the value") }
        return v
    }

    public static func parse(_ text: String) throws -> A2UIJSON { try parse(Data(text.utf8)) }

    /// Compact JSON, as JavaScript's `JSON.stringify(value)` writes it.
    public var serialized: String {
        var out = ""
        write(to: &out)
        return out
    }

    private func write(to out: inout String) {
        // The lists and objects being written, innermost last, each with its next member; `open` says which is which.
        var lists: [(items: [A2UIJSON], next: Int)] = []
        var objects: [(pairs: [(String, A2UIJSON)], next: Int)] = []
        var open: [Bool] = []
        var pending: A2UIJSON? = self
        while true {
            if let v = pending {
                pending = nil
                switch v {
                case .null: out += "null"
                case .bool(let b): out += b ? "true" : "false"
                case .number(let n): out += A2UIJSON.numberText(n)
                case .string(let s): A2UIJSON.quote(s, into: &out)
                case .array(let a):
                    out += "["
                    lists.append((a, 0))
                    open.append(false)
                case .object(let o):
                    out += "{"
                    objects.append((o.pairs, 0))
                    open.append(true)
                }
            }
            guard let object = open.last else { return }
            if object {
                let top = objects.count - 1
                let next = objects[top].next
                if next == objects[top].pairs.count {
                    out += "}"
                    objects.removeLast()
                    open.removeLast()
                    continue
                }
                if next > 0 { out += "," }
                objects[top].next = next + 1
                A2UIJSON.quote(objects[top].pairs[next].0, into: &out)
                out += ":"
                pending = objects[top].pairs[next].1
            } else {
                let top = lists.count - 1
                let next = lists[top].next
                if next == lists[top].items.count {
                    out += "]"
                    lists.removeLast()
                    open.removeLast()
                    continue
                }
                if next > 0 { out += "," }
                lists[top].next = next + 1
                pending = lists[top].items[next]
            }
        }
    }

    /// Whether two values are the same JSON: the same kind, and the same members in the same order. As Array's `==` has
    /// it, two lists that share their storage are equal without comparing their items; numbers compare as `Double`
    /// does, so NaN is unequal to itself.
    public static func == (a: A2UIJSON, b: A2UIJSON) -> Bool {
        // The pairs still to compare, so no depth of value can exhaust the stack.
        var todo = [(a, b)]
        while let pair = todo.popLast() {
            switch pair {
            case (.null, .null): continue
            case let (.bool(x), .bool(y)): if x != y { return false }
            case let (.number(x), .number(y)): if x != y { return false }
            case let (.string(x), .string(y)): if x != y { return false }
            case let (.array(x), .array(y)):
                guard x.count == y.count else { return false }
                if x.withUnsafeBufferPointer({ p in y.withUnsafeBufferPointer { p.baseAddress == $0.baseAddress } }) { continue }
                for i in x.indices { todo.append((x[i], y[i])) }
            case let (.object(x), .object(y)):
                guard x.pairs.count == y.pairs.count else { return false }
                for i in x.pairs.indices {
                    guard x.pairs[i].0 == y.pairs[i].0 else { return false }
                    todo.append((x.pairs[i].1, y.pairs[i].1))
                }
            default: return false
            }
        }
        return true
    }

    /// JavaScript's `String(n)`: 4, not 4.0; 0.5; 1e-7; 1e+21.
    public static func numberText(_ n: Double) -> String {
        if n.isNaN || n.isInfinite { return "null" }
        if n == 0 { return "0" }
        if n.rounded() == n, abs(n) < 1e21 { return String(format: "%.0f", n) }
        let d = "\(n)"
        guard let e = d.firstIndex(where: { $0 == "e" || $0 == "E" }) else { return d }
        var mantissa = String(d[..<e])
        if mantissa.hasSuffix(".0") { mantissa.removeLast(2) }
        var exp = String(d[d.index(after: e)...])
        let negative = exp.hasPrefix("-")
        exp = String(exp.drop(while: { $0 == "-" || $0 == "+" }).drop(while: { $0 == "0" }))
        return "\(mantissa)e\(negative ? "-" : "+")\(exp.isEmpty ? "0" : exp)"
    }

    private static func quote(_ s: String, into out: inout String) {
        out += "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            default:
                if u.value < 0x20 { out += String(format: "\\u%04x", u.value) } else { out.unicodeScalars.append(u) }
            }
        }
        out += "\""
    }

    // MARK: Reading values

    public subscript(key: String) -> A2UIJSON? {
        if case .object(let o) = self { return o[key] }
        return nil
    }

    public var string: String? { if case .string(let s) = self { return s }; return nil }
    public var number: Double? { if case .number(let n) = self { return n }; return nil }
    public var array: [A2UIJSON]? { if case .array(let a) = self { return a }; return nil }
    public var object: A2UIObject? { if case .object(let o) = self { return o }; return nil }
    public var isObject: Bool { object != nil }

    /// Whether it is a list or an object: a value that holds others.
    var holdsValues: Bool {
        switch self {
        case .array, .object: true
        default: false
        }
    }

    /// Calls `visit` with this value and then each value inside it, in the order ``serialized`` writes them, a list or
    /// an object before what it holds. `visit` gets how many lists and objects hold the value, and `route`, which gives
    /// the keys and indexes from this value to it when asked; it returns false to stop the walk. The walk keeps its own
    /// stack, so a value nested as deep as the reader reads is walked on any thread's stack.
    func walk(_ visit: (_ value: A2UIJSON, _ holders: Int, _ route: () -> [String]) -> Bool) {
        guard visit(self, 0, { [] }) else { return }
        // The lists and objects being walked, innermost last, each with its key or index and its next member.
        var open: [(value: A2UIJSON, key: String, next: Int)] = holdsValues ? [(self, "", 0)] : []
        while let top = open.last {
            let member: A2UIJSON, key: String
            switch top.value {
            case .array(let a) where top.next < a.count: (key, member) = (String(top.next), a[top.next])
            case .object(let o) where top.next < o.pairs.count: (key, member) = o.pairs[top.next]
            default:
                open.removeLast()
                continue
            }
            open[open.count - 1].next += 1
            guard visit(member, open.count, { open.dropFirst().map(\.key) + [key] }) else { return }
            if member.holdsValues { open.append((member, key, 0)) }
        }
    }
}

/// A JSON object's members in the order they were written; setting an existing key keeps its place, as in JavaScript.
public struct A2UIObject: Sendable, Equatable, ExpressibleByDictionaryLiteral {
    public private(set) var pairs: [(String, A2UIJSON)] = []

    public init() {}
    public init(dictionaryLiteral elements: (String, A2UIJSON)...) { for (k, v) in elements { self[k] = v } }

    public var keys: [String] { pairs.map(\.0) }
    public var count: Int { pairs.count }
    public var isEmpty: Bool { pairs.isEmpty }

    public subscript(key: String) -> A2UIJSON? {
        get { pairs.first(where: { $0.0 == key })?.1 }
        set {
            if let i = pairs.firstIndex(where: { $0.0 == key }) {
                if let newValue { pairs[i].1 = newValue } else { pairs.remove(at: i) }
            } else if let newValue {
                pairs.append((key, newValue))
            }
        }
    }

    /// The same keys in the same order, each with the same value.
    public static func == (a: A2UIObject, b: A2UIObject) -> Bool { A2UIJSON.object(a) == A2UIJSON.object(b) }
}

public struct A2UIJSONError: Error, Sendable, CustomStringConvertible {
    public let offset: Int
    public let reason: String
    public var description: String { "not JSON at byte \(offset): \(reason)" }
}

private struct Parser {
    let bytes: [UInt8]
    let maxDepth: Int
    var i = 0

    mutating func space() {
        while i < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[i]) { i += 1 }
    }

    func fail(_ reason: String) -> A2UIJSONError { A2UIJSONError(offset: i, reason: reason) }

    mutating func literal(_ word: String, _ v: A2UIJSON) throws -> A2UIJSON {
        let w = Array(word.utf8)
        guard i + w.count <= bytes.count, Array(bytes[i..<i + w.count]) == w else { throw fail("expected \(word)") }
        i += w.count
        return v
    }

    /// One JSON value. It keeps its own stack of the lists and objects it is inside, so no text can exhaust the
    /// thread's stack, and refuses a list or object more than `maxDepth` deep.
    mutating func value() throws -> A2UIJSON {
        // The lists and objects open around the value being read, innermost last: each list with its items so far, each
        // object with its members so far and the key being read. `open` says which is which.
        var lists: [[A2UIJSON]] = []
        var objects: [(members: A2UIObject, key: String)] = []
        var open: [Bool] = []
        while true {
            guard i < bytes.count else { throw fail("unexpected end") }
            var v: A2UIJSON
            switch bytes[i] {
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                let object = bytes[i] == UInt8(ascii: "{")
                guard open.count < maxDepth else { throw fail("more than \(maxDepth) lists and objects deep") }
                i += 1
                space()
                if i < bytes.count, bytes[i] == UInt8(ascii: object ? "}" : "]") {
                    i += 1
                    v = object ? .object(A2UIObject()) : .array([])
                } else {
                    if object { objects.append((A2UIObject(), try key())) } else { lists.append([]) }
                    open.append(object)
                    continue
                }
            case UInt8(ascii: "\""): v = .string(try string())
            case UInt8(ascii: "t"): v = try literal("true", .bool(true))
            case UInt8(ascii: "f"): v = try literal("false", .bool(false))
            case UInt8(ascii: "n"): v = try literal("null", .null)
            default:
                let start = i
                while i < bytes.count, "+-0123456789.eE".utf8.contains(bytes[i]) { i += 1 }
                guard i > start, let n = Double(String(decoding: bytes[start..<i], as: UTF8.self)) else { throw fail("expected a value") }
                v = .number(n)
            }
            // The value joins the list or object around it; a comma means another value follows, and a closing bracket
            // makes that list or object the value, which joins the one around it.
            while let object = open.last {
                space()
                guard i < bytes.count else { throw fail("unexpected end") }
                if object {
                    let top = objects.count - 1
                    objects[top].members[objects[top].key] = v
                    if bytes[i] == UInt8(ascii: ",") {
                        i += 1
                        objects[top].key = try key()
                        break
                    }
                    guard bytes[i] == UInt8(ascii: "}") else { throw fail("expected , or }") }
                    i += 1
                    v = .object(objects.removeLast().members)
                } else {
                    lists[lists.count - 1].append(v)
                    if bytes[i] == UInt8(ascii: ",") {
                        i += 1
                        space()
                        break
                    }
                    guard bytes[i] == UInt8(ascii: "]") else { throw fail("expected , or ]") }
                    i += 1
                    v = .array(lists.removeLast())
                }
                open.removeLast()
            }
            if open.isEmpty { return v }
        }
    }

    /// An object's key and its colon, and the space around them.
    mutating func key() throws -> String {
        space()
        guard i < bytes.count, bytes[i] == UInt8(ascii: "\"") else { throw fail("expected a key") }
        let k = try string()
        space()
        guard i < bytes.count, bytes[i] == UInt8(ascii: ":") else { throw fail("expected :") }
        i += 1
        space()
        return k
    }

    mutating func string() throws -> String {
        i += 1
        var units: [UInt16] = []
        var raw: [UInt8] = []
        func flush() { units.append(contentsOf: String(decoding: raw, as: UTF8.self).utf16); raw.removeAll() }
        while i < bytes.count {
            let b = bytes[i]
            if b == UInt8(ascii: "\"") {
                i += 1
                flush()
                return String(decoding: units, as: UTF16.self)
            }
            if b == UInt8(ascii: "\\") {
                flush()
                i += 1
                guard i < bytes.count else { break }
                let e = bytes[i]
                i += 1
                switch e {
                case UInt8(ascii: "n"): units.append(0x0A)
                case UInt8(ascii: "r"): units.append(0x0D)
                case UInt8(ascii: "t"): units.append(0x09)
                case UInt8(ascii: "b"): units.append(0x08)
                case UInt8(ascii: "f"): units.append(0x0C)
                case UInt8(ascii: "u"):
                    guard i + 4 <= bytes.count, let u = UInt16(String(decoding: bytes[i..<i + 4], as: UTF8.self), radix: 16) else { throw fail("bad \\u escape") }
                    units.append(u)
                    i += 4
                default: units.append(UInt16(e))
                }
                continue
            }
            raw.append(b)
            i += 1
        }
        throw fail("unterminated string")
    }
}
