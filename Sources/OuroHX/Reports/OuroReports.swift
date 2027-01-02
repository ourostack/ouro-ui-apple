import Foundation
import OuroActionEnding
import os
import Synchronization

/// One finished action: what it was, whether it worked and how long the person waited.
public struct OuroActionReport: Codable, Hashable, Sendable {
    /// How an action ended. `cancelled` is one that started and was then stopped, by the person or the app.
    public enum Outcome: String, Codable, Hashable, Sendable { case worked, failed, cancelled }

    /// The name your code gave it, such as `recipe-save`.
    public let action: String
    public let outcome: Outcome
    /// Whole milliseconds from the call to the result, including any time the device slept.
    public let ms: Int
    /// Which version the person saw, when the app is trying more than one. Both are there, or neither.
    public let experiment: String?
    public let version: String?
}

/// The version a person saw, when the app is trying more than one.
public struct OuroActionTry: Hashable, Sendable {
    public var experiment: String
    public var version: String

    public init(experiment: String, version: String) {
        self.experiment = experiment
        self.version = version
    }
}

/// Reports what somebody did, whether it worked and how long it took, to the one place your app plugs in. Web's
/// `onActionReport`, `reportAction` and `startActionReport`. See <doc:ActionReports>.
public enum OuroReports {
    /// Receives each report, on whichever thread the action ended on. An error it throws is ignored.
    public typealias Sink = @Sendable (OuroActionReport) throws -> Void

    private static let sinks = Mutex<[UUID: Sink]>([:])

    /// The clock an action is timed by. Only this package's tests set it, so that a busy Mac can't change a report's time.
    @TaskLocal package static var now: @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now }

    /// Plugs in the one place your app sends its reports, and returns a function that unplugs it. Until you call it,
    /// no report goes anywhere: Ouro UI has no collector and names no service.
    ///
    /// Call it once where the app starts, after any consent you need.
    @discardableResult
    public static func onActionReport(_ sink: @escaping Sink) -> @Sendable () -> Void {
        let id = UUID()
        sinks.withLock { $0[id] = sink }
        return { _ = sinks.withLock { $0.removeValue(forKey: id) } }
    }

    /// Runs an action and reports it. It returns your function's result and throws its error.
    ///
    /// It worked when your function returns. It failed when that throws, or returns `false`, a `Result` that failed or a
    /// web response outside 200 to 299. A cancelled task or request, and somebody backing out of a sign-in or Face ID,
    /// are `cancelled`. When your result says it another way, use ``reportAction(_:saw:worked:isolation:_:)``.
    ///
    /// An `OuroAX.Outcome` says it itself: `done` worked, and `failed`, `refused` and `uncertain` failed. One that is
    /// `queued`, `planned` or `needs-human` has no result yet, so nothing is reported.
    ///
    /// Put a time limit inside your function, so that running out of time throws its own error and is `failed`.
    ///
    /// Call it once the action really starts, after any check that turns a second press away. Use
    /// ``startActionReport(_:saw:)`` instead when the result arrives somewhere else in your code.
    public static func reportAction<Result>(
        _ name: StaticString,
        saw: OuroActionTry? = nil,
        isolation: isolated (any Actor)? = #isolation,
        _ run: () async throws -> Result
    ) async rethrows -> Result {
        let finish = startActionReport(name, saw: saw)
        do {
            let result = try await run()
            if let outcome = outcome(in: result) { finish(outcome) }
            return result
        } catch {
            finish(outcome(of: error))
            throw error
        }
    }

    /// The same, for work that doesn't wait for anything.
    public static func reportAction<Result>(
        _ name: StaticString,
        saw: OuroActionTry? = nil,
        _ run: () throws -> Result
    ) rethrows -> Result {
        let finish = startActionReport(name, saw: saw)
        do {
            let result = try run()
            if let outcome = outcome(in: result) { finish(outcome) }
            return result
        } catch {
            finish(outcome(of: error))
            throw error
        }
    }

    /// Runs an action and reports it, when `worked` says whether its result means it worked. What `worked` says counts
    /// for every result, an `OuroAX.Outcome` included.
    public static func reportAction<Result>(
        _ name: StaticString,
        saw: OuroActionTry? = nil,
        worked: (Result) -> Bool,
        isolation: isolated (any Actor)? = #isolation,
        _ run: () async throws -> Result
    ) async rethrows -> Result {
        let finish = startActionReport(name, saw: saw)
        do {
            let result = try await run()
            finish(worked(result) ? .worked : refusal(in: result))
            return result
        } catch {
            finish(outcome(of: error))
            throw error
        }
    }

    /// The same, for work that doesn't wait for anything.
    public static func reportAction<Result>(
        _ name: StaticString,
        saw: OuroActionTry? = nil,
        worked: (Result) -> Bool,
        _ run: () throws -> Result
    ) rethrows -> Result {
        let finish = startActionReport(name, saw: saw)
        do {
            let result = try run()
            finish(worked(result) ? .worked : refusal(in: result))
            return result
        } catch {
            finish(outcome(of: error))
            throw error
        }
    }

    /// Starts timing an action whose result arrives somewhere else in your code, and returns the function that
    /// finishes it. Only the first finish counts, and an action that never finishes isn't reported.
    ///
    /// Call it in the press's own handler, before any `await`, so the time runs from the press.
    public static func startActionReport(
        _ name: StaticString, saw: OuroActionTry? = nil
    ) -> @Sendable (OuroActionReport.Outcome) -> Void {
        let action = checked("\(name)", "action")
        let experiment = saw.map { checked($0.experiment, "experiment") }
        let version = saw.map { checked($0.version, "version") }
        let now = now
        let from = now()
        let once = Once()
        return { outcome in
            guard once.isFirst() else { return }
            let ms = Int(((now() - from) / .milliseconds(1)).rounded())
            send(OuroActionReport(action: action, outcome: outcome, ms: ms, experiment: experiment, version: version))
        }
    }

    /// How a result says its action ended, or nil while it has no result to report.
    private static func outcome<Result>(in result: Result) -> OuroActionReport.Outcome? {
        if let failable = result as? any Failable {
            if let error = failable.error { return outcome(of: error) }
            guard let ended = failable.ended else { return .worked }
            return outcome(of: ended)
        }
        if let ended = result as? any EndedAction { return outcome(of: ended) }
        let response = (result as? (Data, URLResponse))?.1 ?? (result as? URLResponse)
        if let http = response as? HTTPURLResponse { return (200..<300).contains(http.statusCode) ? .worked : .failed }
        return (result as? Bool) == false ? .failed : .worked
    }

    private static func outcome(of ended: any EndedAction) -> OuroActionReport.Outcome? {
        switch ended.ending {
        case .worked: .worked
        case .failed: .failed
        case .unfinished: nil
        }
    }

    private static func refusal<Result>(in result: Result) -> OuroActionReport.Outcome {
        (result as? any Failable)?.error.map(outcome(of:)) ?? .failed
    }

    private static func send(_ report: OuroActionReport) {
        // Called outside the lock, so a function that unplugs itself or reports again can't stop the app.
        for sink in Array(sinks.withLock { $0.values }) {
            do {
                try sink(report)
            } catch {
                #if DEBUG
                log.error("The function you gave onActionReport failed, so this report is lost. The action is unaffected.")
                #endif
            }
        }
    }

    private static func outcome(of error: any Error) -> OuroActionReport.Outcome {
        let error = error as NSError
        let stopped = error is CancellationError || Task.isCancelled || stops[error.domain]?.contains(error.code) == true
        return stopped ? .cancelled : .failed
    }

    /// Apple's errors for somebody backing out. They're written out so that Ouro UI doesn't load sign-in, Face ID or
    /// the store into every app.
    private static let stops: [String: Set<Int>] = [
        NSURLErrorDomain: [NSURLErrorCancelled, NSURLErrorUserCancelledAuthentication],
        NSCocoaErrorDomain: [NSUserCancelledError],
        "com.apple.AuthenticationServices.AuthorizationError": [1001],
        "com.apple.AuthenticationServices.WebAuthenticationSession": [1],
        "com.apple.LocalAuthentication": [-2],
        "SKErrorDomain": [2],
    ]

    /// `value` if it's a short name from code, or else `other`, so nothing a person typed gets into a report.
    private static func checked(_ value: String, _ what: String) -> String {
        if isName(value) { return value }
        #if DEBUG
        log.error("""
        The \(what, privacy: .public) isn't a short code name (lower-case words joined by - or _, starting with a \
        letter, up to 40 characters, no three digits together), so it is reported as "other".
        """)
        #endif
        return "other"
    }

    private static func isName(_ value: String) -> Bool {
        let bytes = Array(value.utf8)
        guard (1...40).contains(bytes.count) else { return false }
        var digits = 0
        var afterJoin = true
        for (index, byte) in bytes.enumerated() {
            switch byte {
            case UInt8(ascii: "a")...UInt8(ascii: "z"):
                (digits, afterJoin) = (0, false)
            case UInt8(ascii: "0")...UInt8(ascii: "9"):
                digits += 1
                afterJoin = false
                // Three digits together are more likely an ID or a number a person typed.
                if index == 0 || digits == 3 { return false }
            case UInt8(ascii: "-"), UInt8(ascii: "_"):
                if afterJoin { return false }
                (digits, afterJoin) = (0, true)
            default:
                return false
            }
        }
        return !afterJoin
    }

    #if DEBUG
    private static let log = Logger(subsystem: "bot.ouro.hx", category: "OuroReports")
    #endif
}

private final class Once: Sendable {
    private let done = Mutex(false)

    func isFirst() -> Bool {
        done.withLock { done in
            defer { done = true }
            return !done
        }
    }
}

/// A `Result`, whatever it holds.
private protocol Failable {
    var error: (any Error)? { get }
    /// What it holds, when that says how its action ended.
    var ended: (any EndedAction)? { get }
}

extension Result: Failable {
    fileprivate var error: (any Error)? {
        if case .failure(let error) = self { error } else { nil }
    }

    fileprivate var ended: (any EndedAction)? {
        if case .success(let value) = self { value as? any EndedAction } else { nil }
    }
}
