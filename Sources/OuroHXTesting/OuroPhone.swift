#if canImport(XCTest) && os(iOS)
public import Foundation
public import XCTest

/// One phone in a two-phone walk: two UI tests run at once on two simulators, tell each other what happened, and wait
/// for the real push the other one caused.
///
/// ```swift
/// func testInviterHearsAboutTheJoin() throws {        // runs on phone A
///     let phone = try OuroPhone(self)
///     // …sign up and send the invite…
///     try phone.allowNotifications()
///     try phone.post("invite", code)
///     phone.goHome()
///     if phone.getsPushes { try phone.waitForPush(containing: "said yes") }
/// }
/// ```
@MainActor
public final class OuroPhone {
    public let signals: OuroPhoneSignals
    public var role: OuroPhoneRole { signals.role }
    /// Whether this walk gets real pushes: true when `scripts/two-phones.py` ran with `--push`, which takes a physical Mac.
    /// On a hosted runner it is false. Put the steps that wait for a push behind it; the walk's result says none was checked.
    public let getsPushes: Bool
    /// The two ports `scripts/two-phones.py` picked for this walk's backend, on 127.0.0.1. Give them to the app when you
    /// launch it. Each walk has its own, so two at once never share a backend. Nil when the runner didn't start the test.
    public let backendPort: Int?
    public let backendPort2: Int?
    private let test: XCTestCase
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var shots = 0
    private var pushes = 0

    /// Reads the role and the shared folder that `scripts/two-phones.py` gives each run. It throws, never skips, when
    /// they are missing: a walk that didn't run is not a pass.
    public init(_ test: XCTestCase, environment: [String: String] = ProcessInfo.processInfo.environment) throws {
        self.test = test
        getsPushes = environment["OURO_PHONES_PUSH"] == "1"
        backendPort = environment["OURO_BACKEND_PORT"].flatMap(Int.init)
        backendPort2 = environment["OURO_BACKEND_PORT_2"].flatMap(Int.init)
        signals = try OuroPhoneSignals(environment: environment)
    }

    /// Tells the other phone something happened, with a value it needs, such as an invite code. It throws instead when this
    /// phone's test has already failed and `continueAfterFailure` is false.
    public func post(_ name: String, _ value: String = "") throws {
        try stopIfFailed(before: "posting \"\(name)\"")
        try signals.post(name, value)
    }

    /// Waits for the other phone to post `name`, and returns its value. It fails at once when that phone's test ends, or when
    /// this one's has already failed and `continueAfterFailure` is false.
    @discardableResult
    public func wait(for name: String, timeout: TimeInterval = 180) throws -> String {
        try stopIfFailed(before: "waiting for \"\(name)\"")
        return try signals.wait(for: name, timeout: timeout, pause: { RunLoop.current.run(until: Date().addingTimeInterval($0)) })
    }

    /// XCTest runs an `async` test on past a failed assertion, even with `continueAfterFailure` false. The phone would then post a
    /// step that never happened, and the other one would fail looking for it (poopalz#570). scripts/ci-ui-infra.sh knows these words.
    private func stopIfFailed(before step: String) throws {
        guard !test.continueAfterFailure, let run = test.testRun, run.totalFailureCount > 0 else { return }
        throw Failure("This phone's test had already failed, so it stopped before \(step).")
    }

    /// Presses Allow on the system's notification prompt, which must be up within `timeout`.
    public func allowNotifications(timeout: TimeInterval = 30) throws {
        let allow = springboard.alerts.buttons["Allow"]
        guard allow.waitForExistence(timeout: timeout) else {
            shot("no-notification-prompt")
            throw Failure("The notification prompt never came up on phone \(role.rawValue).")
        }
        shot("notification-prompt")
        try tap(allow, "Allow", timeout: timeout) { allow.waitForNonExistence(timeout: 5) }
    }

    /// Waits until `element` can be tapped and has stopped moving. A tap on a screen still sliding in lands where the thing
    /// was, not where it is.
    public func settle(_ element: XCUIElement, _ name: String? = nil, timeout: TimeInterval = 60) throws {
        guard holdsStill(element, timeout) else { throw neverStill(element, name, timeout) }
    }

    /// Taps `element` once it is enabled and holds still. `name` is what a failure calls it.
    public func tap(_ element: XCUIElement, _ name: String? = nil, timeout: TimeInterval = 60) throws {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND isEnabled == true"), object: element)
        guard XCTWaiter().wait(for: [ready], timeout: timeout) == .completed else {
            shot("not-ready")
            throw Failure("\(name ?? "\(element)") never came up, enabled, on phone \(role.rawValue).")
        }
        try settle(element, name, timeout: timeout)
        element.tap()
    }

    /// Taps `element` until `worked` says so, for what can drop a tap even when it holds still, such as iOS's share sheet.
    /// `worked` should wait a few seconds for the change, so that a slow screen isn't tapped twice.
    public func tap(_ element: XCUIElement, _ name: String? = nil, timeout: TimeInterval = 60, until worked: () -> Bool) throws {
        switch OuroPhoneTaps.tap(within: timeout, still: { holdsStill(element, $0) }, tap: { element.tap() }, worked: worked) {
        case .worked: return
        case .neverStill: throw neverStill(element, name, timeout)
        case .neverWorked:
            shot("tap-never-worked")
            throw Failure("\(name ?? "\(element)") never took a tap within \(Int(timeout)) seconds on phone \(role.rawValue).")
        }
    }

    /// Taps `field` until it has the keyboard.
    public func focus(_ field: XCUIElement, _ name: String? = nil, timeout: TimeInterval = 60) throws {
        try tap(field, name, timeout: timeout) {
            let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
            return XCTWaiter().wait(for: [focused], timeout: 5) == .completed
        }
    }

    /// Types into `field` and waits until it shows the words. Where typing the last character leaves the screen, or the
    /// field hides what it holds, use `focus` and `typeText`.
    public func type(_ text: String, into field: XCUIElement, _ name: String? = nil, timeout: TimeInterval = 60) throws {
        try focus(field, name, timeout: timeout)
        field.typeText(text)
        let typed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", text), object: field)
        guard XCTWaiter().wait(for: [typed], timeout: timeout) == .completed else {
            shot("not-typed")
            throw Failure("\"\(text)\" never reached \(name ?? "\(field)") on phone \(role.rawValue).")
        }
    }

    private func holdsStill(_ element: XCUIElement, _ timeout: TimeInterval) -> Bool {
        OuroPhoneTaps.holdsStill(within: timeout, place: { element.exists && !element.frame.isEmpty ? element.frame : nil },
                                 canTap: { element.exists && element.isHittable },
                                 pause: { RunLoop.current.run(until: Date().addingTimeInterval($0)) })
    }

    private func neverStill(_ element: XCUIElement, _ name: String?, _ timeout: TimeInterval) -> Failure {
        shot("never-still")
        return Failure("\(name ?? "\(element)") never held still to be tapped within \(Int(timeout)) seconds on phone \(role.rawValue).")
    }

    /// Leaves the app, so a push arrives as it does on a phone that's in a pocket.
    /// Returns once iOS has put the app away: opened again before that, it goes away after all and stays there (poopalz#257).
    public func goHome() {
        let app = XCUIApplication()
        XCUIDevice.shared.press(.home)
        let end = Date().addingTimeInterval(60)
        while !app.wait(for: .runningBackground, timeout: 1), app.state == .runningForeground, Date() < end {}
        if app.state == .runningForeground { XCTFail("iOS never put the app away on phone \(role.rawValue).") }
    }

    /// Waits for a push whose words contain `words`, on whatever screen is up, and returns it to tap. The push has come
    /// from APNs: nothing here sends one. A banner is up for only a few seconds, which a busy Mac can miss, so when none
    /// was seen in half the time it opens Notification Center, where a push stays, and looks there.
    @discardableResult
    public func waitForPush(containing words: String, timeout: TimeInterval = 90) throws -> XCUIElement {
        guard getsPushes else {
            throw Failure("This walk ran without --push, so no push can come. Check getsPushes before waiting for one.")
        }
        // Matched on its words alone: which element of a banner holds them, and under which identifier, differs by iOS
        // release. An app's icon on the home screen has a label too, so icons are left out.
        let push = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@ AND elementType != %lu", words, XCUIElement.ElementType.icon.rawValue)).firstMatch
        // iOS hands a push to an app that is in the foreground, which may show no banner, so where the app was matters.
        let app = XCUIApplication()
        let first = Self.name(app.state)
        if push.waitForExistence(timeout: timeout / 2) {
            shot("push")
            try sawPush(words)
            return push
        }
        let middle = Self.name(app.state)
        let top = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0))
        top.press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.9)))
        guard push.waitForExistence(timeout: timeout / 2) else {
            shot("no-push")
            // What SpringBoard showed, in words, beside the picture of it.
            try? Data(springboard.debugDescription.utf8).write(to: signals.directory.appendingPathComponent("shots/\(role.rawValue)-no-push.txt"))
            let states = "The app when the wait began: \(first)\nBefore Notification Center was opened: \(middle)\nWhen the wait gave up: \(Self.name(app.state))\n"
            try? Data(states.utf8).write(to: signals.directory.appendingPathComponent("shots/\(role.rawValue)-no-push-app.txt"))
            throw Failure("Phone \(role.rawValue) got no push containing \"\(words)\" within \(Int(timeout)) seconds.")
        }
        shot("push-in-notification-center")
        try sawPush(words)
        return push
    }

    private static func name(_ state: XCUIApplication.State) -> String {
        switch state {
        case .runningForeground: "in the foreground"
        case .runningBackground: "in the background"
        case .runningBackgroundSuspended: "in the background, suspended"
        case .notRunning: "not running"
        case .unknown: "unknown"
        @unknown default: "unknown (\(state.rawValue))"
        }
    }

    /// Tells the runner a push really came: a `--push` walk that leaves none of these fails.
    private func sawPush(_ words: String) throws {
        pushes += 1
        try Data(words.utf8).write(to: signals.directory.appendingPathComponent("\(role.rawValue).\(pushes).push"))
    }

    /// A picture of this phone now: attached to the result, and saved in the shared folder's `shots` as `A-01-<name>.png`.
    public func shot(_ name: String) {
        shots += 1
        let picture = XCUIScreen.main.screenshot()
        let title = "\(role.rawValue)-\(String(format: "%02d", shots))-\(name)"
        let attachment = XCTAttachment(screenshot: picture)
        attachment.name = title
        attachment.lifetime = .keepAlways
        test.add(attachment)
        let folder = signals.directory.appendingPathComponent("shots", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? picture.pngRepresentation.write(to: folder.appendingPathComponent("\(title).png"))
    }

    public struct Failure: Error, CustomStringConvertible {
        public let description: String
        init(_ description: String) { self.description = description }
    }
}
#endif
