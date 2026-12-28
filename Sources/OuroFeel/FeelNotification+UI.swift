#if canImport(XCTest) && os(iOS)
import Darwin
import Foundation
public import OuroFeelCore
public import XCTest

extension OuroFeel {
    /// A tapped notification opens what it is about (your intent is the unit): sends the app a notification and taps its
    /// banner, once with the app closed and once with it in the background. It fails unless the app is still in front
    /// five seconds later with `landing` on screen.
    ///
    /// Call it once the app may send notifications: have the test do what makes the app ask, and this presses Allow.
    /// iOS starts a closed app with none of the test's launch arguments, so `landing` must be there without them.
    /// It needs a simulator, and iOS 27 to see an app that iOS 27 closes.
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
        let taps = [FeelNotification.Start.closed, .background].map { start in
            tapNotification(start, in: bundleID, payload: payload, landing: landing, leave: leave, springboard: springboard)
        }
        let name = taps.contains(where: \.landed) && landing.exists && !landing.label.isEmpty ? landing.label : "\(landing)"
        var result = FeelNotification.check(taps, landing: name, ios: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
        result.environment = environment
        return result
    }

    private func tapNotification(_ start: FeelNotification.Start, in bundleID: String, payload: [String: Any], landing: XCUIElement,
                                 leave: () -> Void, springboard: XCUIApplication) -> FeelNotification.Tap {
        var tap = FeelNotification.Tap(start: start)
        // Started as iOS will start it: a closed app gets none of the test's arguments, and can open somewhere else for it.
        let (arguments, variables) = (app.launchArguments, app.launchEnvironment)
        if start == .closed { (app.launchArguments, app.launchEnvironment) = ([], [:]) }
        app.launch()
        (app.launchArguments, app.launchEnvironment) = (arguments, variables)
        if landing.waitForExistence(timeout: 3) {
            leave()
            guard wait(5, until: { !landing.exists }) else {
                tap.problem = "\(landing) was on screen before the notification came, so have `leave` take the app off it"
                return tap
            }
        }
        switch start {
        case .closed:
            app.terminate()
            guard app.wait(for: .notRunning, timeout: 20) else { tap.problem = "the app could not be closed"; return tap }
        case .background:
            XCUIDevice.shared.press(.home)
            guard wait(30, until: { app.state == .runningBackground || app.state == .runningBackgroundSuspended }) else {
                tap.problem = "iOS didn't put the app away"
                return tap
            }
        }
        // A banner is up for about five seconds, which a busy Mac can miss, so it is sent again.
        var tapped = false
        for _ in 0..<3 where !tapped {
            let title = "Ouro Feel \(UUID().uuidString.prefix(8))"
            if let refused = Self.push(payload, title: title, to: bundleID) { tap.problem = refused; return tap }
            let banner = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
            if banner.waitForExistence(timeout: 15), banner.isHittable { banner.tap(); tapped = true }
        }
        guard tapped else { tap.problem = "the notification's banner never showed"; return tap }
        tap.opened = wait(20) { app.state == .runningForeground }
        guard tap.opened else { return tap }
        let opened = Date()
        tap.stayed = true
        repeat {
            pause(0.25)
            if app.state != .runningForeground { tap.stayed = false }
        } while tap.stayed && Date().timeIntervalSince(opened) < 5
        tap.watched = Date().timeIntervalSince(opened)
        // A closed app has no screen to read, and asking for one would fail the test for that instead.
        if tap.stayed { tap.landed = landing.waitForExistence(timeout: 15) && app.state == .runningForeground }
        return tap
    }

    /// Nil once the simulator took the notification; otherwise why it didn't.
    private static func push(_ payload: [String: Any], title: String, to bundleID: String) -> String? {
        #if targetEnvironment(simulator)
        guard let phone = ProcessInfo.processInfo.environment["SIMULATOR_UDID"] else { return "the simulator doesn't say which one it is" }
        let folder = FileManager.default.temporaryDirectory
        let file = folder.appendingPathComponent("\(title).json"), said = folder.appendingPathComponent("\(title).txt")
        defer { for url in [file, said] { try? FileManager.default.removeItem(at: url) } }
        do { try FeelNotification.payload(payload, title: title).write(to: file) } catch { return "the notification's payload is not JSON: \(error)" }
        let status = onTheMac(["/usr/bin/xcrun", "simctl", "push", phone, bundleID, file.path], output: said.path)
        guard status != 0 else { return nil }
        let words = (try? String(contentsOf: said, encoding: .utf8)) ?? ""
        return "the simulator refused the notification (\(status)): \(words.split(separator: "\n").joined(separator: " "))"
        #else
        return "a notification can be sent only to a simulator"
        #endif
    }

    #if targetEnvironment(simulator)
    /// Runs a command on the Mac, which a simulator's processes share, and gives back its exit status. Its environment is
    /// a plain one: the simulator's own would load iOS's libraries into it.
    private static func onTheMac(_ command: [String], output: String) -> Int32 {
        var environment = ["PATH=/usr/bin:/bin:/usr/sbin:/sbin"]
        if let home = ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"] { environment.append("HOME=\(home)") }
        var arguments = command.map { strdup($0) } + [nil], variables = environment.map { strdup($0) } + [nil]
        defer { (arguments + variables).forEach { free($0) } }
        var files: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&files)
        defer { posix_spawn_file_actions_destroy(&files) }
        posix_spawn_file_actions_addopen(&files, 1, output, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        posix_spawn_file_actions_adddup2(&files, 1, 2)
        var pid: pid_t = 0
        let failed = posix_spawn(&pid, command[0], &files, nil, &arguments, &variables)
        guard failed == 0 else { return failed }
        var status: Int32 = 0
        let end = Date().addingTimeInterval(90)
        while true {
            let ended = waitpid(pid, &status, WNOHANG)
            if ended == pid { return status & 0x7f == 0 ? (status >> 8) & 0xff : status & 0x7f }
            if ended == -1, errno != EINTR { return errno }
            if Date() > end { kill(pid, SIGKILL); waitpid(pid, &status, 0); return ETIMEDOUT }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
    }
    #endif
}
#endif
