import Foundation

/// A tapped notification opens what it is about, under your intent is the unit.
///
/// From Housesitter, which iOS 27 closed on the tap (2026-12-27, ouro-ui-apple#664). A `nonisolated async`
/// `userNotificationCenter(_:didReceive:)` calls UIKit back off the main thread, and UIKit stops the app.
public enum FeelNotification {
    /// Where the app was when the notification was tapped.
    public enum Start: String, Equatable, Sendable { case closed = "with the app closed", background = "with the app in the background" }

    /// One tapped notification. `problem` says why there was nothing to judge, such as a banner that never came.
    public struct Tap: Equatable, Sendable {
        public var start: Start
        public var problem: String?
        /// The app came to the front.
        public var opened: Bool
        /// It was in front on every look for `watched` seconds after that.
        public var stayed: Bool
        /// What the notification was about came on screen.
        public var landed: Bool
        public var watched: Double
        /// The app ran for the tap and was gone before it was ever seen in front.
        public var closedUnseen = false

        public init(start: Start, problem: String? = nil, opened: Bool = false, stayed: Bool = false, landed: Bool = false, watched: Double = 0) {
            (self.start, self.problem, self.opened, self.stayed, self.landed, self.watched) = (start, problem, opened, stayed, landed, watched)
        }
    }

    /// Watches an app that a tap has just opened: five seconds in front, and up to fifteen more for what it is about to show.
    /// `read` gives the words of what the notification was about, and throws while it isn't there or can't be read; the
    /// words come back once it has shown.
    package static func follow(_ start: Start, now: () -> Double, isInFront: () -> Bool, pause: (Double) -> Void,
                               read: () throws -> String) -> (tap: Tap, words: String?) {
        var tap = Tap(start: start, opened: true, stayed: true)
        let opened = now()
        var words: String?, unread: String?, lost = 0
        repeat {
            pause(0.25)
            tap.stayed = isInFront()
            tap.watched = now() - opened
            guard tap.stayed, tap.watched >= 5 else { continue }
            do {
                words = try read()
                unread = nil
            } catch {
                let said = "\(error)"
                // Only XCTest's own "No matches found" means that the screen was read and it wasn't there.
                unread = said.range(of: "no matches found", options: .caseInsensitive) == nil ? said : nil
                if unread != nil { lost += 1 }
            }
            // A read that hangs can use up the time by itself, so a lost one is always made once more.
        } while tap.stayed && words == nil && (tap.watched < 20 || (unread != nil && lost < 2))
        // It can also have closed as it was read.
        if !isInFront() { tap.stayed = false }
        tap.landed = tap.stayed && words != nil
        if tap.stayed, let unread { tap.problem = "a tapped notification opened the app, but what it is about couldn't be read: \(unread)" }
        return (tap, tap.landed ? words : nil)
    }

    /// `landing` is what the notification was about, as a finding calls it; `ios` is the major version the taps ran on.
    public static func check(_ taps: [Tap], landing: String, ios: Int) -> FeelResult {
        judge(taps, landing: landing, blind: ios < 27 ? "\(ios)" : nil)
    }

    /// `minor` is what follows the major version: 1 in iOS 27.1, which can miss an app that iOS 27.2 closes.
    public static func check(_ taps: [Tap], landing: String, ios: Int, minor: Int) -> FeelResult {
        judge(taps, landing: landing, blind: (ios, minor) < (27, 2) ? "\(ios).\(minor)" : nil)
    }

    /// `blind` is the version the taps ran on, when it can keep an app open that iOS 27.2 closes.
    private static func judge(_ taps: [Tap], landing: String, blind: String?) -> FeelResult {
        var findings: [FeelFinding] = []
        for start in [Start.closed, .background] {
            guard let tap = taps.first(where: { $0.start == start }) else {
                findings.append(.couldNotCheck("\(start.rawValue), no notification was tapped"))
                continue
            }
            if let problem = tap.problem {
                findings.append(.couldNotCheck("\(start.rawValue), \(problem)"))
            } else if tap.closedUnseen {
                findings.append(FeelFinding(what: "\(start.rawValue), a tapped notification made the app close, and it was never seen in front"))
            } else if !tap.opened {
                findings.append(FeelFinding(what: "\(start.rawValue), a tapped notification didn't open the app"))
            } else if !tap.stayed {
                findings.append(FeelFinding(what: "\(start.rawValue), a tapped notification opened the app and it closed again within \(FeelResult.number(FeelTargets.round1(tap.watched))) s"))
            } else if !tap.landed {
                findings.append(FeelFinding(what: "\(start.rawValue), a tapped notification opened the app, but \"\(landing)\" never showed"))
            }
        }
        if let blind {
            findings.append(.note("iOS \(blind) can keep an app open that iOS 27.2 closes when its notification code answers off the main thread, so run this on iOS 27.2 too"))
        }
        return FeelResult.judged(check: FeelCheck.notificationOpens.name,
                                 passing: "a tapped notification opened \"\(landing)\", with the app closed and in the background",
                                 failing: { "\($0) of 2 tapped notifications didn't open what they were about" },
                                 measures: ["taps": Double(taps.filter { $0.problem == nil }.count)], findings: findings)
    }

    /// What `scripts/simulator-push.py` reads: which simulator, which app, and the app's own keys with words a test can find
    /// on the banner.
    public static func request(_ own: [String: Any], title: String, to app: String, on phone: String) throws -> Data {
        var all = own, aps = own["aps"] as? [String: Any] ?? [:]
        aps["alert"] = ["title": title, "body": "Tapped by Ouro Feel"]
        all["aps"] = aps
        return try JSONSerialization.data(withJSONObject: ["phone": phone, "app": app, "payload": all], options: .sortedKeys)
    }
}
