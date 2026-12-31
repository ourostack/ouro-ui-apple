import Foundation

/// Settings in `UserDefaults`, as an app kept them before its behaviour was shared code.
///
/// JSON has no dates and no bytes, so a date is `{"$date": milliseconds since 1970}` and bytes are `{"$bytes": "base64"}`.
struct OuroAppDefaults: Sendable {
    /// Nil is the app's own, `UserDefaults.standard`.
    let suite: String?

    init(suite: String?) {
        // The system refuses the app's own name as a suite.
        self.suite = suite == Bundle.main.bundleIdentifier ? nil : suite
    }

    func read(_ key: String) throws(OuroAppFailure) -> OuroAppValue {
        guard let kept = try defaults().object(forKey: key) else { throw .missing }
        return try Self.value(of: kept)
    }

    /// What to keep for the value, or nil to remove the setting. It changes nothing.
    func prepare(_ value: OuroAppValue, for key: String) throws(OuroAppFailure) -> Any? {
        guard value.problem == nil else { throw .refused }
        if value == .null { return nil }
        return try Self.kept(value, before: defaults().object(forKey: key))
    }

    func write(_ kept: Any?, for key: String) throws(OuroAppFailure) {
        let defaults = try defaults()
        if let kept { defaults.set(kept, forKey: key) } else { defaults.removeObject(forKey: key) }
        // The new value is still on its way to the system, and the save is about to be answered.
        defaults.synchronize()
    }

    private func defaults() throws(OuroAppFailure) -> UserDefaults {
        guard let suite else { return .standard }
        guard let defaults = UserDefaults(suiteName: suite) else { throw .refused }
        return defaults
    }

    // MARK: Values

    private static let dateMark = "$date", bytesMark = "$bytes"
    private static let millisecondsTo2001: Int64 = 978_307_200_000

    static func value(of kept: Any) throws(OuroAppFailure) -> OuroAppValue {
        let value = try read(kept, depth: 0)
        guard value.problem == nil else { throw .refused }
        return value
    }

    private static func read(_ kept: Any, depth: Int) throws(OuroAppFailure) -> OuroAppValue {
        guard depth <= OuroAppValue.maxNesting + 1 else { throw .refused }
        switch kept {
        case let date as Date:
            guard let since2001 = Int64(exactly: (date.timeIntervalSinceReferenceDate * 1000).rounded()), since2001.magnitude < 1 << 52 else { throw .refused }
            return [dateMark: .integer(since2001 + millisecondsTo2001)]
        case let data as Data:
            return [bytesMark: .string(data.base64EncodedString())]
        case let list as [Any]:
            var items: [OuroAppValue] = []
            for item in list { items.append(try read(item, depth: depth + 1)) }
            return .array(items)
        case let object as [String: Any]:
            // Written back, it would become a date or bytes.
            guard mark(of: object) == nil else { throw .refused }
            var members: [String: OuroAppValue] = [:]
            for (name, member) in object { members[name] = try read(member, depth: depth + 1) }
            return .object(members)
        default:
            guard let value = try? OuroAppValue(foundation: kept) else { throw .refused }
            return value
        }
    }

    /// Every part that reads the same as before stays the object it was. A date can be finer than a millisecond, and one that nobody
    /// changed must not lose that.
    private static func kept(_ value: OuroAppValue, before: Any?) throws(OuroAppFailure) -> Any {
        if let before, let was = try? read(before, depth: 0), was == value { return before }
        switch value {
        case .bool(let value): return value
        case .integer(let value): return value
        case .number(let value): return value
        case .string(let value): return value
        // A property list has no null, and `UserDefaults` stops the app when it's given one.
        case .null, .bytes: throw .refused
        case .array(let items):
            let before = before as? [Any] ?? []
            var kept: [Any] = []
            for (index, item) in items.enumerated() { kept.append(try Self.kept(item, before: index < before.count ? before[index] : nil)) }
            return kept
        case .object(let members):
            switch mark(of: members) {
            case dateMark:
                guard let since1970 = members[dateMark]?.number.flatMap(Int64.init(exactly:)), since1970.magnitude < 1 << 52 else { throw .refused }
                return Date(timeIntervalSinceReferenceDate: Double(since1970 - millisecondsTo2001) / 1000)
            case bytesMark:
                guard let text = members[bytesMark]?.string, let data = Data(base64Encoded: text) else { throw .refused }
                return data
            default:
                let before = before as? [String: Any] ?? [:]
                var kept: [String: Any] = [:]
                for (name, member) in members { kept[name] = try Self.kept(member, before: before[name]) }
                return kept
            }
        }
    }

    private static func mark(of object: [String: some Any]) -> String? {
        guard object.count == 1, let name = object.keys.first, name == dateMark || name == bytesMark else { return nil }
        return name
    }
}
