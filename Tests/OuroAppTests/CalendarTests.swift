import Foundation
import Synchronization
import Testing
@testable import OuroApp

/// What shared code needs to find a local day and week: core's "Calendar context".
@Suite struct CalendarTests {
    private static func time(_ text: String) throws -> Int64 { Int64(try Date(text, strategy: .iso8601).timeIntervalSince1970 * 1000) }

    /// As core tells a brain to: the latest offset that applies.
    private static func offset(_ zone: OuroAppTimeZone, at time: Int64) -> Int {
        zone.transitions.last { $0.at <= time }?.offsetSeconds ?? zone.offsetSeconds
    }

    @Test(arguments: [
        ("Europe/London", "2026-03-29T01:00:00Z", 0, 3600), ("Europe/London", "2026-10-25T01:00:00Z", 3600, 0),
        ("America/Los_Angeles", "2026-03-08T10:00:00Z", -28800, -25200), ("America/Los_Angeles", "2026-11-01T09:00:00Z", -25200, -28800),
    ]) func theClocksChangeAtTheRightInstant(name: String, at: String, before: Int, after: Int) throws {
        let zone = OuroAppTimeZone(try #require(TimeZone(identifier: name)), around: try Self.time("2026-06-01T12:00:00Z"))
        let at = try Self.time(at)
        #expect(zone.name == name)
        #expect(zone.transitions.contains(.init(at: at, offsetSeconds: after)))
        #expect(Self.offset(zone, at: at - 1) == before)
        #expect(Self.offset(zone, at: at) == after)
    }

    @Test(arguments: ["2026-01-01T00:00:00Z", "2026-12-31T23:59:59Z", "2028-02-29T12:00:00Z"]) func itCoversFiveYearsBackAndOneAheadWhereverYouAre(now: String) throws {
        let now = try Self.time(now), year: Int64 = 366 * 86_400_000
        for name in TimeZone.knownTimeZoneIdentifiers {
            let system = try #require(TimeZone(identifier: name)), zone = OuroAppTimeZone(system, around: now)
            #expect(zone.problem == nil, "\(name)")
            #expect(zone.from <= now - 5 * year && zone.until >= now + year, "\(name)")
            for time in stride(from: zone.from, to: zone.until, by: 7 * 86_400_000) {
                let right = system.secondsFromGMT(for: Date(timeIntervalSince1970: Double(time) / 1000))
                guard Self.offset(zone, at: time) == right else { Issue.record("\(name) is wrong at \(time)"); break }
            }
        }
    }

    @Test func aWeekThatStartsOnSundayIsSeven() {
        var calendar = Calendar(identifier: .gregorian)
        let days = (1...7).map { day in
            calendar.firstWeekday = day
            return OuroAppWatching.firstDayOfWeek(of: calendar)
        }
        #expect(days == [7, 1, 2, 3, 4, 5, 6])
        #expect(OuroAppWatching.firstDayOfWeek(of: Calendar.of("en_GB")) == 1)
        #expect(OuroAppWatching.firstDayOfWeek(of: Calendar.of("en_US")) == 7)
    }

    @Test func aBrokenZoneIsNotSent() {
        func problem(_ from: Int64, _ until: Int64, _ offset: Int = 0, _ at: [Int64] = [], name: String = "UTC") -> String? {
            OuroAppMessage(now: 0, .device(.timeZone(.init(name: name, from: from, until: until, offsetSeconds: offset,
                                                           transitions: at.map { .init(at: $0, offsetSeconds: 0) })))).problem
        }
        #expect(problem(0, 10, -86_399, [1, 9]) == nil)
        #expect(problem(0, 10, name: " ") != nil)
        #expect(problem(10, 10) != nil)
        #expect(problem(0, 10, 86_400) != nil)
        for at in [[0], [10], [5, 5], [6, 5]] as [[Int64]] { #expect(problem(0, 10, 0, at) != nil) }
        #expect(OuroAppMessage(now: 0, .device(.firstDayOfWeek(0))).problem != nil)
    }

    @Test func aChangeReachesTheBrainBeforeWhatComesNext() async throws {
        let now = Mutex((zone: "Europe/London", day: 1, year: Int64(0)))
        let host = TestHost(try TestPlace(), calendar: { time in
            let (name, day, years) = now.withLock { $0 }
            return (OuroAppTimeZone(TimeZone(identifier: name) ?? .gmt, around: time + years * 366 * 86_400_000), day)
        })
        func changes() -> [OuroAppMessage.Content] { host.messages.map(\.content).filter { if case .device = $0 { true } else { false } } }
        host.open()
        try await until("the first screen") { host.words != nil }
        guard case .start(let start) = host.messages.first?.content else { return #expect(Bool(false), "no start") }
        #expect(start.device.timeZone.name == "Europe/London", "the start has the zone as it was before the host opened")
        #expect(changes().isEmpty)

        // Nothing says so: the app may have been asleep. The next press still comes after it.
        now.withLock { $0 = ("America/Los_Angeles", 7, 0) }
        host.press("after the flight")
        try await until("the save") { host.words == "after the flight" }
        #expect(changes().count == 2)
        let told = host.messages.map(\.content), press = try #require(told.firstIndex { if case .event = $0 { true } else { false } })
        guard case .device(.timeZone(let zone)) = told[press - 2] else { return #expect(Bool(false), "no zone before the press") }
        #expect(zone.name == "America/Los_Angeles")
        #expect(told[press - 1] == .device(.firstDayOfWeek(7)))

        now.withLock { $0.year = 1 }
        host.engine.lookAtCalendar()
        try await until("the years that are covered now") { changes().count == 3 }
        guard case .device(.timeZone(let later)) = changes().last else { return #expect(Bool(false), "no zone after the clock changed") }
        #expect(later.name == zone.name && later.from > zone.from && later.until > zone.until)
        await host.close()
    }
}

private extension Calendar {
    static func of(_ locale: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: locale)
        return calendar
    }
}
