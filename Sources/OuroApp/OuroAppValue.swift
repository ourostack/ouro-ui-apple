import Foundation

/// A JSON value: what an app's shared code keeps in a setting, reads from a push, or gives an action.
///
/// Whole numbers stay exact to 64 bits, so an id from a server is never rounded.
public enum OuroAppValue: Sendable, Hashable {
    case null
    case bool(Bool)
    case integer(Int64)
    case number(Double)
    case string(String)
    /// Bytes, which are base64 text in JSON.
    case bytes(Data)
    case array([OuroAppValue])
    case object([String: OuroAppValue])

    /// How many lists and objects deep a value may nest, as core's `app-host.mts` has it.
    static let maxNesting = 100

    public var bool: Bool? { if case .bool(let value) = self { value } else { nil } }
    public var string: String? { if case .string(let value) = self { value } else { nil } }
    public var array: [OuroAppValue]? { if case .array(let value) = self { value } else { nil } }
    public var object: [String: OuroAppValue]? { if case .object(let value) = self { value } else { nil } }
    public var integer: Int64? { if case .integer(let value) = self { value } else { nil } }

    public var number: Double? {
        switch self {
        case .integer(let value): Double(value)
        case .number(let value): value
        default: nil
        }
    }

    /// The bytes, also when they arrived as base64 text.
    public var bytes: Data? {
        switch self {
        case .bytes(let value): value
        case .string(let value): Self.canonicalBase64(value)
        default: nil
        }
    }

    public subscript(key: String) -> OuroAppValue? { object?[key] }

    /// JSON has one kind of number, so 1.0 and 1 are the same value.
    static func plain(_ value: Double) -> OuroAppValue {
        if let whole = Int64(exactly: value), whole.magnitude < 1 << 53 { .integer(whole) } else { .number(value) }
    }

    /// Base64 with its padding and no stray bits, so two texts never mean the same bytes.
    private static func canonicalBase64(_ text: String) -> Data? {
        guard let data = Data(base64Encoded: text), data.base64EncodedString() == text else { return nil }
        return data
    }
}

extension OuroAppValue: ExpressibleByStringLiteral, ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral,
    ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral, ExpressibleByNilLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(integerLiteral value: Int64) { self = .integer(value) }
    public init(floatLiteral value: Double) { self = .plain(value) }
    public init(arrayLiteral elements: OuroAppValue...) { self = .array(elements) }
    public init(dictionaryLiteral elements: (String, OuroAppValue)...) { self = .object(Dictionary(elements) { _, last in last }) }
    public init(nilLiteral: ()) { self = .null }
}

// MARK: JSON

/// Why something can't be read or written as JSON.
public struct OuroAppJSONError: Error, Sendable, CustomStringConvertible {
    public let description: String
}

extension OuroAppValue {
    /// Reads JSON text. It throws on anything that isn't one JSON value.
    public init(json: Data) throws {
        self = try Self.read(JSONSerialization.jsonObject(with: json, options: .fragmentsAllowed), depth: 0)
    }

    /// Reads what a push payload or a property list holds. It throws on anything JSON can't hold.
    public init(foundation: Any) throws { self = try Self.read(foundation, depth: 0) }

    /// The value as JSON text, its keys in alphabetical order. It throws when a number isn't finite, or when the value nests more than
    /// 100 lists and objects deep.
    public func json() throws -> Data {
        if let problem { throw OuroAppJSONError(description: problem) }
        return try JSONSerialization.data(withJSONObject: foundation, options: [.fragmentsAllowed, .sortedKeys, .withoutEscapingSlashes])
    }

    private static func read(_ any: Any, depth: Int) throws -> OuroAppValue {
        // Twice the limit: `problem` does the refusing, so a part that's too deep is refused alone.
        guard depth <= 2 * maxNesting + 100 else { throw OuroAppJSONError(description: "too many lists and objects deep") }
        switch any {
        case is NSNull: return .null
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return .bool(number.boolValue) }
            if !CFNumberIsFloatType(number), let exact = Int64(number.stringValue) { return .integer(exact) }
            return .plain(number.doubleValue)
        case let text as String: return .string(text)
        case let data as Data: return .bytes(data)
        case let list as [Any]: return .array(try list.map { try read($0, depth: depth + 1) })
        case let object as [String: Any]: return .object(try object.mapValues { try read($0, depth: depth + 1) })
        default: throw OuroAppJSONError(description: "\(type(of: any)) isn't JSON")
        }
    }

    private var foundation: Any {
        switch self {
        case .null: NSNull()
        case .bool(let value): value
        case .integer(let value): value
        case .number(let value): value
        case .string(let value): value
        case .bytes(let value): value.base64EncodedString()
        case .array(let value): value.map(\.foundation)
        case .object(let value): value.mapValues(\.foundation)
        }
    }

    /// Why this can't be sent as JSON, or nil when it can.
    var problem: String? {
        var todo: [(value: OuroAppValue, depth: Int)] = [(self, 0)]
        while let (value, depth) = todo.popLast() {
            switch value {
            case .number(let number):
                if !number.isFinite { return "a number isn't finite" }
                if number.rounded() == number, abs(number) >= 9_007_199_254_740_992 { return "a whole number lost precision" }
            case .array(let items):
                if depth > Self.maxNesting { return "more than \(Self.maxNesting) lists and objects deep" }
                todo += items.map { ($0, depth + 1) }
            case .object(let members):
                if depth > Self.maxNesting { return "more than \(Self.maxNesting) lists and objects deep" }
                todo += members.values.map { ($0, depth + 1) }
            case .null, .bool, .integer, .string, .bytes: break
            }
        }
        return nil
    }
}
