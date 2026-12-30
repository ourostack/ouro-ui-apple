#if canImport(XCTest) && os(iOS)
import Darwin
import Foundation
public import OuroFeelCore
public import XCTest

extension OuroFeel {
    /// A tapped notification opens what it is about (your intent is the unit): sends the app a notification and taps its
    /// banner, once with the app closed and once with it in the background. It fails unless the app is still in front
    /// five seconds later and `landing` shows within twenty.
    ///
    /// Call it once the app may send notifications: have the test do what makes the app ask, and this presses Allow.
    /// iOS starts a closed app with none of the test's launch arguments, so `landing` must be there without them.
    /// It needs a simulator, iOS 27.2 to see every app that iOS closes on the tap, and `scripts/simulator-push.py` running on the Mac,
    /// which `feel-phones.yml` and `duo-tour.yml` start.
    ///
    /// - Parameters:
    ///   - bundleID: the app's, such as `bot.ouro.housesitter`.
    ///   - payload: the keys the app reads from its notifications, such as `["kind": "answer"]`. The words are the check's own.
    ///   - landing: something only on the screen the notification is about.
    ///   - leave: takes the app off that screen, for an app that opens where you left it. It is called only while `landing`
    ///     is on screen before a notification is sent.
    public func notificationOpens(in bundleID: String, payload: [String: Any] = [:], landing: XCUIElement, leave: () -> Void = {}) -> FeelResult {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        var label: String?
        let taps = [FeelNotification.Start.closed, .background].map { start in
            let (tap, words) = tapNotification(start, in: bundleID, payload: payload, landing: landing, leave: leave, springboard: springboard)
            if let words, !words.isEmpty { label = words }
            return tap
        }
        let name = label ?? "\(landing)"
        let ios = ProcessInfo.processInfo.operatingSystemVersion
        var result = FeelNotification.check(taps, landing: name, ios: ios.majorVersion, minor: ios.minorVersion)
        result.environment = environment
        return result
    }

    /// The tap, and what `landing` says once it has shown.
    private func tapNotification(_ start: FeelNotification.Start, in bundleID: String, payload: [String: Any], landing: XCUIElement,
                                 leave: () -> Void, springboard: XCUIApplication) -> (FeelNotification.Tap, String?) {
        var tap = FeelNotification.Tap(start: start)
        // Started as iOS will start it: a closed app gets none of the test's arguments, and can open somewhere else for it.
        let (arguments, variables) = (app.launchArguments, app.launchEnvironment)
        if start == .closed { (app.launchArguments, app.launchEnvironment) = ([], [:]) }
        app.launch()
        (app.launchArguments, app.launchEnvironment) = (arguments, variables)
        // An app that opens where you left it can take a few seconds to get there; missed, that would pass for the notification's doing.
        if landing.waitForExistence(timeout: 8) {
            leave()
            guard wait(5, until: { !landing.exists }) else {
                tap.problem = "\(landing) was on screen before the notification came, so have `leave` take the app off it"
                return (tap, nil)
            }
        }
        switch start {
        case .closed:
            app.terminate()
            guard app.wait(for: .notRunning, timeout: 20) else { tap.problem = "the app could not be closed"; return (tap, nil) }
        case .background:
            if let problem = leaveTheApp() { tap.problem = problem; return (tap, nil) }
        }
        // A banner is up for about five seconds, which a busy Mac can miss, so it is sent again.
        var tapped = false
        // In the background it runs already.
        let seen = SeenRunning(start == .background)
        // One that quits when it leaves the screen can do so at any moment before the tap, which would then start it afresh.
        let quit = "the app quit when it left the screen, so nothing was tapped with it there"
        for _ in 0..<3 where !tapped {
            if start == .background, app.state == .notRunning { tap.problem = quit; return (tap, nil) }
            let title = "Ouro Feel \(UUID().uuidString.prefix(8))"
            if let refused = push(payload, title: title, to: bundleID) { tap.problem = refused; return (tap, nil) }
            let banner = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
            guard banner.waitForExistence(timeout: 15), banner.isHittable else { continue }
            if start == .background, app.state == .notRunning { tap.problem = quit; return (tap, nil) }
            // The tap can take seconds to come back, and an app that closes on it has come and gone by then.
            let look = Timer(timeInterval: 0.05, repeats: true) { [app = self.app] _ in
                MainActor.assumeIsolated { seen.look(app.state) }
            }
            RunLoop.main.add(look, forMode: .common)
            banner.tap()
            look.invalidate()
            tapped = true
        }
        guard tapped else { tap.problem = "the notification's banner never showed"; return (tap, nil) }
        tap.opened = wait(20) {
            seen.look(app.state)
            return app.state == .runningForeground
        }
        guard tap.opened else {
            if let front = seen.front {
                tap.opened = true
                tap.watched = (seen.left ?? Date()).timeIntervalSince(front)
            } else {
                tap.closedUnseen = seen.ran && app.state == .notRunning
            }
            return (tap, nil)
        }
        // `exists` fails the test by itself once the app has closed, so what shows is read with `snapshot()`, which only throws.
        return FeelNotification.follow(start, now: { Date().timeIntervalSinceReferenceDate }, isInFront: { app.state == .runningForeground },
                                       pause: { pause($0) }, read: { try landing.snapshot().label })
    }

    /// What was seen of the app since the tap, for a timer to write while the tap is under way.
    @MainActor private final class SeenRunning {
        private(set) var ran: Bool
        /// When it was first in front, and first gone from there.
        private(set) var front: Date?, left: Date?

        init(_ ran: Bool) { self.ran = ran }

        func look(_ state: XCUIApplication.State) {
            if state.rawValue > XCUIApplication.State.notRunning.rawValue { ran = true }
            if state == .runningForeground { front = front ?? Date() } else if front != nil { left = left ?? Date() }
        }
    }

    /// Nil once the simulator took the notification; otherwise why it didn't. A simulator's processes share the Mac's files
    /// but can't reach its simulator service, so `scripts/simulator-push.py` sends it from the Mac.
    private func push(_ payload: [String: Any], title: String, to bundleID: String) -> String? {
        #if targetEnvironment(simulator)
        guard let phone = ProcessInfo.processInfo.environment["SIMULATOR_UDID"] else { return "the simulator doesn't say which one it is" }
        let folder = URL(fileURLWithPath: "/tmp/ouro-simulator-push-\(getuid())"), name = UUID().uuidString
        let pid = (try? String(contentsOf: folder.appendingPathComponent("running"), encoding: .utf8)).flatMap { pid_t($0) }
        guard let pid, kill(pid, 0) == 0 else {
            return "nothing on the Mac sends notifications: start `python3 -I scripts/simulator-push.py` from ouro-ui-apple there first"
        }
        let part = folder.appendingPathComponent("\(name).part"), done = folder.appendingPathComponent("\(name).done")
        defer { try? FileManager.default.removeItem(at: done) }
        do {
            try FeelNotification.request(payload, title: title, to: bundleID, on: phone).write(to: part)
            try FileManager.default.moveItem(at: part, to: folder.appendingPathComponent("\(name).push"))
        } catch { return "the notification could not be handed over: \(error)" }
        guard wait(75, until: { FileManager.default.fileExists(atPath: done.path) }) else { return "the Mac didn't send the notification in 75 s" }
        let answer = ((try? String(contentsOf: done, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        guard answer.first != "0" else { return nil }
        return "the simulator refused the notification (\(answer.first ?? "no answer")): \(answer.dropFirst().joined(separator: " "))"
        #else
        return "a notification can be sent only to a simulator"
        #endif
    }
}
#endif
