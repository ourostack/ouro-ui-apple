import Foundation

/// A time zone's offsets over some years, so shared code can find a local day without rules of its own. Core's `TimeZone`.
///
/// An instant's local time is the instant plus the latest offset that applies to it. Outside ``from`` and ``until`` it says nothing:
/// don't guess from the nearest offset.
public struct OuroAppTimeZone: Sendable, Equatable {
    public struct Transition: Sendable, Equatable {
        /// When the new offset begins, in milliseconds since 1970.
        public var at: Int64
        /// Seconds east of UTC from then on.
        public var offsetSeconds: Int

        public init(at: Int64, offsetSeconds: Int) {
            self.at = at
            self.offsetSeconds = offsetSeconds
        }
    }

    /// An IANA name, such as Europe/Oslo.
    public var name: String
    /// The first millisecond since 1970 it covers.
    public var from: Int64
    /// The first millisecond after what it covers.
    public var until: Int64
    /// Seconds east of UTC at ``from``.
    public var offsetSeconds: Int
    /// Each change of offset between ``from`` and ``until``, the earliest first.
    public var transitions: [Transition]

    public init(name: String, from: Int64, until: Int64, offsetSeconds: Int, transitions: [Transition]) {
        self.name = name
        self.from = from
        self.until = until
        self.offsetSeconds = offsetSeconds
        self.transitions = transitions
    }
}

extension OuroAppTimeZone {
    /// The system's rules from six years before the start of this year to three years after it. Core asks for five years back and one
    /// ahead. Whole years make it the same all year, so a change is news.
    init(_ zone: TimeZone, around now: Int64) {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        let year = utc.component(.year, from: Date(milliseconds: now))
        func start(of year: Int) -> Date { utc.date(from: DateComponents(year: year, month: 1, day: 1)) ?? Date(milliseconds: now) }
        let from = start(of: year - 6), until = start(of: year + 3)
        let first = zone.secondsFromGMT(for: from)
        var transitions: [Transition] = [], offset = first, last = from
        while let next = zone.nextDaylightSavingTimeTransition(after: last), next > last, next < until {
            last = next
            let new = zone.secondsFromGMT(for: next)
            // A zone can change its name and keep its offset.
            guard new != offset else { continue }
            offset = new
            transitions.append(Transition(at: next.milliseconds, offsetSeconds: new))
        }
        self.init(name: zone.identifier, from: from.milliseconds, until: until.milliseconds, offsetSeconds: first, transitions: transitions)
    }

    var value: OuroAppValue {
        ["name": .string(name), "from": .integer(from), "until": .integer(until), "offsetSeconds": .integer(Int64(offsetSeconds)),
         "transitions": .array(transitions.map { ["at": .integer($0.at), "offsetSeconds": .integer(Int64($0.offsetSeconds))] })]
    }

    /// Why a brain can't be sent this, or nil when it can.
    var problem: String? {
        if name.isBlank { return "timeZone: expected a non-empty name" }
        if from >= until { return "timeZone: from must be before until" }
        if ([offsetSeconds] + transitions.map(\.offsetSeconds)).contains(where: { $0.magnitude >= 86_400 }) { return "timeZone: expected offsets within a day" }
        let times = [from] + transitions.map(\.at) + [until]
        return zip(times, times.dropFirst()).allSatisfy(<) ? nil : "timeZone: transitions must be in order and inside the interval"
    }
}

private extension Date {
    init(milliseconds: Int64) { self.init(timeIntervalSince1970: Double(milliseconds) / 1000) }
    var milliseconds: Int64 { Int64((timeIntervalSince1970 * 1000).rounded()) }
}
