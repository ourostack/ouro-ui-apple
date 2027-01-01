import Foundation
import Synchronization

/// Settings in `UserDefaults`, as an app kept them before its behaviour was shared code.
///
/// JSON has no dates and no bytes, so a date is `{"$date": milliseconds since 1970}` and bytes are `{"$bytes": "base64"}`.
struct OuroAppDefaults: Sendable {
    /// Nil is the app's own, `UserDefaults.standard`.
    let suite: String?
    private let dates = Dates()

    init(suite: String?) {
        // The system refuses the app's own name as a suite.
        self.suite = suite == Bundle.main.bundleIdentifier ? nil : suite
    }

    func read(_ key: String) throws(OuroAppFailure) -> OuroAppValue {
        guard let kept = try defaults().object(forKey: key) else { throw .missing }
        let value = try self.read(kept, depth: 0)
        guard value.problem == nil else { throw .refused }
        return value
    }

    /// What to keep for the value, or nil to remove the setting. It changes nothing.
    func prepare(_ value: OuroAppValue, for key: String) throws(OuroAppFailure) -> Any? {
        guard value.problem == nil else { throw .refused }
        if value == .null { return nil }
        return try self.kept(value, before: defaults().object(forKey: key))
    }

    func write(_ kept: Any?, for key: String) throws(OuroAppFailure) {
        let defaults = try defaults()
        if let kept {
            // To `UserDefaults`, yes equals 1, and it skips a save that changes nothing.
            if let old = defaults.object(forKey: key), (old as AnyObject).isEqual(kept), !isSameKind(old, kept) { defaults.removeObject(forKey: key) }
            defaults.set(kept, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
        // The new value is still on its way to the system, and the save is about to be answered.
        defaults.synchronize()
    }

    /// What the app registered, or the system set for every app, shows again once a setting is gone. So one with such a value under it can't
    /// be deleted.
    func delete(_ key: String) throws(OuroAppFailure) {
        let defaults = try defaults()
        guard let old = defaults.object(forKey: key) else { throw .missing }
        let others = [UserDefaults.registrationDomain, UserDefaults.argumentDomain].map { defaults.volatileDomain(forName: $0) }
            + [defaults.persistentDomain(forName: UserDefaults.globalDomain) ?? [:]]
        guard others.allSatisfy({ $0[key] == nil }) else { throw .refused }
        try write(nil, for: key)
        // The system has places that can't be listed, such as what a device's manager sets.
        if let other = defaults.object(forKey: key) {
            if !(other as AnyObject).isEqual(old) { try write(old, for: key) }
            throw .refused
        }
    }

    private func defaults() throws(OuroAppFailure) -> UserDefaults {
        guard let suite else { return .standard }
        guard let defaults = UserDefaults(suiteName: suite) else { throw .refused }
        return defaults
    }

    // MARK: Values

    private static let dateMark = "$date", bytesMark = "$bytes"
    private static let millisecondsTo2001: Int64 = 978_307_200_000

    /// The dates read so far, by the milliseconds the shared code was given. A `Date` can be finer than that, and one that nobody changed
    /// must not lose it, wherever the shared code moves it to.
    private final class Dates: Sendable {
        private let read = Mutex<[Int64: Date]>([:])

        func remember(_ date: Date, as since1970: Int64) { read.withLock { $0[since1970] = date } }
        func date(_ since1970: Int64) -> Date? { read.withLock { $0[since1970] } }
    }

    private func read(_ kept: Any, depth: Int) throws(OuroAppFailure) -> OuroAppValue {
        guard depth <= OuroAppValue.maxNesting + 1 else { throw .refused }
        switch kept {
        case let date as Date:
            guard let since2001 = Int64(exactly: (date.timeIntervalSinceReferenceDate * 1000).rounded()), since2001.magnitude < 1 << 52 else { throw .refused }
            dates.remember(date, as: since2001 + Self.millisecondsTo2001)
            return [Self.dateMark: .integer(since2001 + Self.millisecondsTo2001)]
        case let data as Data:
            return [Self.bytesMark: .string(data.base64EncodedString())]
        case let list as [Any]:
            var items: [OuroAppValue] = []
            for item in list { items.append(try read(item, depth: depth + 1)) }
            return .array(items)
        case let object as [String: Any]:
            // Written back, it would become a date or bytes.
            guard Self.mark(of: object) == nil else { throw .refused }
            var members: [String: OuroAppValue] = [:]
            for (name, member) in object { members[name] = try read(member, depth: depth + 1) }
            return .object(members)
        default:
            guard let value = try? OuroAppValue(foundation: kept) else { throw .refused }
            return value
        }
    }

    /// Every part that reads the same as before stays the object it was.
    private func kept(_ value: OuroAppValue, before: Any?) throws(OuroAppFailure) -> Any {
        if let before, let was = try? read(before, depth: 0), Self.isSame(was, value) { return before }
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
            for (index, item) in items.enumerated() { kept.append(try self.kept(item, before: index < before.count ? before[index] : nil)) }
            return kept
        case .object(let members):
            switch Self.mark(of: members) {
            case Self.dateMark:
                guard let since1970 = members[Self.dateMark]?.number.flatMap(Int64.init(exactly:)), since1970.magnitude < 1 << 52 else { throw .refused }
                return dates.date(since1970) ?? Date(timeIntervalSinceReferenceDate: Double(since1970 - Self.millisecondsTo2001) / 1000)
            case Self.bytesMark:
                guard let text = members[Self.bytesMark]?.string, let data = Data(base64Encoded: text) else { throw .refused }
                return data
            default:
                let before = before as? [String: Any] ?? [:]
                var kept: [String: Any] = [:]
                for (name, member) in members { kept[name] = try self.kept(member, before: before[name]) }
                return kept
            }
        }
    }

    private func isSameKind(_ one: Any, _ other: Any) -> Bool {
        guard let one = try? read(one, depth: 0), let other = try? read(other, depth: 0) else { return false }
        return Self.isSame(one, other)
    }

    /// To Swift, an accented letter equals the same letter with the accent after it. To the shared code they are different text.
    private static func isSame(_ one: OuroAppValue, _ other: OuroAppValue) -> Bool {
        switch (one, other) {
        case (.string(let one), .string(let other)): return one.utf8.elementsEqual(other.utf8)
        case (.array(let one), .array(let other)): return one.count == other.count && zip(one, other).allSatisfy(isSame)
        case (.object(let one), .object(let other)):
            return one.count == other.count && one.allSatisfy { name, member in
                guard let place = other.index(forKey: name) else { return false }
                return name.utf8.elementsEqual(other[place].key.utf8) && isSame(member, other[place].value)
            }
        default: return one == other
        }
    }

    private static func mark(of object: [String: some Any]) -> String? {
        guard object.count == 1, let name = object.keys.first, name == dateMark || name == bytesMark else { return nil }
        return name
    }
}
