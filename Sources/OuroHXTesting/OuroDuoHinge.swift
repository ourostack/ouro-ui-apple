#if canImport(XCTest)
public import Foundation
public import OuroDeviceHub
public import XCTest

/// Folds, opens and turns the iPhone Duo simulator from inside a UI test, through a Mac running
/// `ouro-devicehub serve <dir>`. Generalized from Spoonjoy's `DuoHinge`: the environment variable and timeout are
/// yours to set, and app-specific requests go through ``send(_:file:line:)``.
@MainActor
public final class OuroDuoHinge {
    public enum Posture: String, Sendable {
        case closed = "Closed"
        case open = "Open"
        case partiallyOpen = "Partially Open"
    }

    /// A press reopens Device Hub, finds the button and waits eight seconds for the simulator to settle.
    public var timeout: TimeInterval
    private var channel: OuroDuoRequests

    /// - Parameter variable: the environment variable holding the request directory. Pass it to the test runner as
    ///   `TEST_RUNNER_<variable>`.
    public init(variable: String = OuroDuoRequests.defaultVariable, timeout: TimeInterval = 90) throws {
        self.timeout = timeout
        channel = OuroDuoRequests(directory: try OuroDuoRequests.directory(variable: variable))
    }

    public func set(_ posture: Posture, file: StaticString = #filePath, line: UInt = #line) throws {
        try send(posture.rawValue, file: file, line: line)
    }

    /// The same, calling `look` over and over from the press until the simulator has settled, for what must hold
    /// throughout the move and not only at its end.
    public func set(_ posture: Posture, file: StaticString = #filePath, line: UInt = #line, whileMoving look: @escaping () -> Void) throws {
        try send(posture.rawValue, file: file, line: line, look: look)
    }

    /// A quarter turn clockwise, as Device Hub's Rotate Right. `XCUIDevice.orientation` does not turn the inner screen.
    /// Device Hub has no Rotate Left: to turn back, turn right three more times.
    public func rotateRight(file: StaticString = #filePath, line: UInt = #line) throws {
        try send("Rotate Right", file: file, line: line)
    }

    /// A quarter turn clockwise that `app` turned with. iOS 27's simulator now and then loses a turn: Device Hub turns the
    /// Duo and answers "ok", and the app stays laid out as it was until the next turn, however long you wait (#924). Use
    /// this when the next check is about how the app lies. A lost turn is made once more, by way of the other three; when
    /// that one is lost too, this throws, so the test stops and says so. Either way the Duo ends one quarter turn on.
    ///
    /// - Parameters:
    ///   - app: a running app whose window fills the open Duo and turns with it.
    ///   - beforeEachTry: runs right before the turn, and again before the second try. Read there what you compare the
    ///     turn with: on its way back to the start, the app is laid out both ways again.
    public func rotateRight(turning app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line, beforeEachTry: () -> Void = {}) throws {
        let turned = try Self.turn(wide: {
            let window = app.windows.firstMatch.frame
            return window.width > window.height
        }, beforeEachTry: beforeEachTry) { try rotateRight(file: file, line: line) }
        guard turned else {
            let lost = TurnLost()
            XCTFail(lost.description, file: file, line: line)
            throw lost
        }
    }

    /// Whether the app turned, at the first press or, after three more that take the Duo back to its start, at the fifth.
    static func turn(wide: () -> Bool, within seconds: TimeInterval = 5, beforeEachTry: () -> Void, press: () throws -> Void) rethrows -> Bool {
        for go in 1...2 {
            let before = wide()
            beforeEachTry()
            try press()
            let deadline = Date(timeIntervalSinceNow: seconds)
            repeat {
                if wide() != before { return true }
                Thread.sleep(forTimeInterval: 0.25)
            } while Date() < deadline
            print("[duo-turn] iOS lost a turn, try \(go): the Duo turned and the app is still \(before ? "wide" : "tall")")
            if go == 1 { for _ in 0..<3 { try press() } }
        }
        return false
    }

    private struct TurnLost: Error, CustomStringConvertible {
        let description = "iOS lost the Duo's turn, 2 times: Device Hub turned it and the app stayed as it was (#924)"
    }

    /// The Mac's screenshot of every Duo display, saved as `shots/<name>.png` in the request directory.
    public func shot(_ name: String, file: StaticString = #filePath, line: UInt = #line) throws {
        try send("shot \(name)", file: file, line: line)
    }

    /// Whether iOS sends the keys to the app. After a fold it now and then keeps them for itself: a field then loses the
    /// keyboard, or keeps its caret and gets none of what the test types (ouro-ui-apple#460). An app can't change that, so
    /// ask before checking a field's focus or typing, and start afresh when the answer is no. It throws when the
    /// simulator's log doesn't say.
    ///
    /// - Parameter bundleID: the app's, such as `app.spoonjoy`.
    public func appHasKeys(_ bundleID: String, file: StaticString = #filePath, line: UInt = #line) throws -> Bool {
        let udid = ProcessInfo.processInfo.environment["SIMULATOR_UDID"] ?? "booted"
        let answer = try ask("keys \(udid) \(bundleID)", file: file, line: line, look: nil)
        guard answer != OuroDuoDriver.keysElsewhere else { return false }
        guard answer == "ok" else { throw KeysUnread(description: "The posture driver could not say where the keys go: \(answer)") }
        return true
    }

    private struct KeysUnread: Error, CustomStringConvertible { let description: String }

    /// Sends any request and fails the test unless the driver answers "ok" within ``timeout``. With no answer it throws too, so the test stops.
    public func send(_ text: String, file: StaticString = #filePath, line: UInt = #line) throws {
        try send(text, file: file, line: line, look: nil)
    }

    private func send(_ text: String, file: StaticString, line: UInt, look: (() -> Void)?) throws {
        // On its own line: XCTest would catch what `ask` throws inside the assertion, and the test would go on.
        let answer = try ask(text, file: file, line: line, look: look)
        XCTAssertEqual(answer, "ok", "The posture driver could not do \"\(text)\".", file: file, line: line)
    }

    private func ask(_ text: String, file: StaticString, line: UInt, look: (() -> Void)?) throws -> String {
        let request = try channel.write(text)
        let path = request.done.path
        let deadline = Date(timeIntervalSinceNow: timeout)
        while let look, !FileManager.default.fileExists(atPath: path), Date() < deadline { look() }
        let answered = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in FileManager.default.fileExists(atPath: path) }, object: nil)
        let began = Date()
        guard XCTWaiter().wait(for: [answered], timeout: timeout) == .completed else {
            let why = OuroDuoRequests.Unanswered(text, timeout: timeout, waited: Date().timeIntervalSince(began))
            XCTFail(why.description, file: file, line: line)
            // The hinge may not have moved, so what the test checks next would fail for that and hide the cause.
            throw why
        }
        return try OuroDuoRequests.outcome(of: request)
    }
}
#endif
