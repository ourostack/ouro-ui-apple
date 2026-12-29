import Foundation

/// The file protocol between a UI test on the iPhone Duo simulator and the Mac that moves its hinge. Only Device Hub,
/// on the Mac, can fold the simulator, so the test writes `NN.request` holding what to do ("Partially Open", "Rotate
/// Right", "shot <name>") and waits for `NN.done` holding "ok" or why not. From Spoonjoy's `DuoHinge`.
public struct OuroDuoRequests: Sendable {
    public static let defaultVariable = "OURO_DUO_POSTURE_DIR"

    public struct Request: Equatable, Sendable {
        public var request: URL
        public var done: URL
        public var text: String
    }

    public struct MissingDirectory: Error, CustomStringConvertible {
        public let variable: String
        public var description: String {
            "\(variable) is not set. Pass the driver's request directory to the test as TEST_RUNNER_\(variable)."
        }
    }

    public let directory: URL

    public init(directory: URL) { self.directory = directory }

    /// The request directory named by `variable` in `environment`.
    public static func directory(variable: String = defaultVariable, in environment: [String: String] = ProcessInfo.processInfo.environment) throws -> URL {
        guard let path = environment[variable], !path.isEmpty else { throw MissingDirectory(variable: variable) }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// Writes the next numbered request, one past the highest already in the directory, so a second channel (a new
    /// test's `OuroDuoHinge`) never reuses a number an earlier request was answered under.
    public mutating func write(_ text: String) throws -> Request {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        let sequence = (names.compactMap { $0.hasSuffix(".request") ? Int($0.dropLast(8)) : nil }.max() ?? 0) + 1
        let base = directory.appendingPathComponent(String(format: "%02d", sequence))
        let request = Request(request: base.appendingPathExtension("request"), done: base.appendingPathExtension("done"), text: text)
        try Data(text.utf8).write(to: request.request, options: .atomic)
        return request
    }

    /// Requests with no answer yet, oldest first.
    public static func pending(in directory: URL) -> [Request] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        // By number, so 100 comes after 99.
        return names.filter { $0.hasSuffix(".request") }.sorted { (Int($0.dropLast(8)) ?? 0) < (Int($1.dropLast(8)) ?? 0) }.compactMap { name in
            let request = directory.appendingPathComponent(name)
            let done = request.deletingPathExtension().appendingPathExtension("done")
            guard !FileManager.default.fileExists(atPath: done.path),
                  let text = try? String(contentsOf: request, encoding: .utf8) else { return nil }
            return Request(request: request, done: done, text: text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    public static func answer(_ request: Request, _ outcome: String) throws {
        try Data((outcome + "\n").utf8).write(to: request.done, options: .atomic)
    }

    /// Why a request got no answer. The wait only looks for a file, so one that ran past twice its own limit means the
    /// Mac stopped running the test too (90 s took 1,263 s in #425). CI reads those words (`scripts/ci-ui-infra.sh`).
    package struct Unanswered: Error, CustomStringConvertible {
        package let description: String

        package init(_ text: String, timeout: TimeInterval, waited: TimeInterval) {
            let silent = "The posture driver did not answer \"\(text)\" within \(Int(timeout)) seconds."
            description = waited > timeout * 2 ? "The Mac stalled: a \(Int(timeout)) s wait took \(Int(waited)) s. \(silent)" : silent
        }
    }

    public static func outcome(of request: Request) throws -> String {
        try String(contentsOf: request.done, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// The Mac side: answers pending requests by pressing Device Hub's buttons.
public enum OuroDuoDriver {
    /// The Device Hub buttons a request may press. It has no Rotate Left (#213).
    public static let buttons: Set<String> = ["Open", "Closed", "Partially Open", "Rotate Right"]

    /// How long the simulator gets to settle after `button`, in seconds, while its request is still unanswered. A turn with
    /// another turn waiting behind it needs only its own animation: nothing looks at the screen between them (#793).
    package static func settle(after button: String, in directory: URL) -> UInt32 {
        let turn = "Rotate Right"
        return button == turn && OuroDuoRequests.pending(in: directory).dropFirst().first?.text == turn ? 2 : 8
    }

    /// Answers every pending request with `press` (a Device Hub button) and returns how many it answered. Other
    /// requests (an app's own, like Spoonjoy's "session") are answered "unsupported" so the test fails fast instead
    /// of waiting out its timeout.
    @discardableResult
    public static func handlePending(in directory: URL, press: (String) -> Bool) -> Int {
        handlePending(in: directory, log: { _ in }, press: press)
    }

    /// The same, telling `log` when it takes up each request and what it answered, so a wait that ran out (#531) shows how
    /// far the driver got.
    @discardableResult
    package static func handlePending(in directory: URL, log: (String) -> Void, press: (String) -> Bool) -> Int {
        var handled = 0
        for request in OuroDuoRequests.pending(in: directory) {
            let name = "\(request.request.deletingPathExtension().lastPathComponent) \"\(request.text)\""
            log("\(name) taken up")
            let outcome: String
            if buttons.contains(request.text) {
                outcome = press(request.text) ? "ok" : "failed: could not press \(request.text)"
            } else if request.text.hasPrefix("shot ") {
                outcome = shot(String(request.text.dropFirst(5)), in: directory)
            } else if request.text.hasPrefix("keys ") {
                let words = request.text.split(separator: " ").map(String.init)
                outcome = words.count == 3 ? keys(on: words[1], to: words[2]) : "unsupported: \(request.text)"
            } else {
                outcome = "unsupported: \(request.text)"
            }
            if (try? OuroDuoRequests.answer(request, outcome)) != nil { handled += 1 }
            log("\(name) answered: \(outcome)")
        }
        return handled
    }

    /// The answer to "keys <simulator> <bundle ID>" when iOS sends what is typed somewhere other than to that app.
    package static let keysElsewhere = "elsewhere"

    /// Whether iOS sends the keys to `app`, from the simulator's log: the last route it wrote names the scenes the keys
    /// go through. Nil when the log has no route, or ends before its last one does.
    static func keysReach(_ app: String, log: String) -> Bool? {
        guard let last = log.range(of: "chain did update", options: .backwards) else { return nil }
        let route = log[last.upperBound...]
        return route.firstIndex(of: "]").map { route[..<$0].contains("sceneID%3A\(app)-") }
    }

    private static func keys(on simulator: String, to app: String) -> String {
        #if os(macOS)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        p.arguments = ["simctl", "spawn", simulator, "log", "show", "--last", "3m", "--style", "compact", "--predicate",
                       #"process == "backboardd" AND eventMessage CONTAINS "chain did update" AND eventMessage CONTAINS "<keyboardFocus>;" AND eventMessage CONTAINS "selectionPath: primary""#]
        let out = Pipe()
        p.standardOutput = out
        do { try p.run() } catch { return "failed: \(error.localizedDescription)" }
        let log = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return "failed: simctl exited \(p.terminationStatus)" }
        return keysReach(app, log: log).map { $0 ? "ok" : keysElsewhere } ?? "failed: the simulator's log doesn't say where the keys go"
        #else
        return "unsupported: the simulator's log needs the Mac"
        #endif
    }

    /// Runs `attempt` until it exits 0, at most `tries` times, waiting `every` seconds (with `pause`) between tries.
    /// A negative status (the command could not start) is not tried again. screencapture on a CI runner exits 1 now
    /// and then, at a different shot each time (#295).
    static func retrying(tries: Int = 3, every: Double = 1, pause: (Double) -> Void = { Thread.sleep(forTimeInterval: $0) },
                         _ attempt: () -> Int32) -> (status: Int32, tries: Int) {
        var status: Int32 = 0
        for n in 1...max(1, tries) {
            status = attempt()
            if status <= 0 || n == max(1, tries) { return (status, n) }
            pause(every)
        }
        return (status, max(1, tries))
    }

    /// Saves the Mac's screenshot (every Duo display) as `shots/<name>.png` beside the requests.
    static func shot(_ name: String, in directory: URL) -> String {
        #if os(macOS)
        let safe = name.replacingOccurrences(of: "/", with: "-")
        let shots = directory.appendingPathComponent("shots")
        try? FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
        var launchError: Error?
        var said = ""
        let outcome = retrying {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            p.arguments = ["-x", shots.appendingPathComponent("\(safe).png").path]
            // What screencapture says on failure (a lost screen-recording grant, a display it could not read) tells
            // the kinds of failure apart.
            let errors = Pipe()
            p.standardError = errors
            do { try p.run() } catch { launchError = error; return -1 }
            p.waitUntilExit()
            let text = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            said = text.split(whereSeparator: \.isNewline).last.map(String.init) ?? ""
            return p.terminationStatus
        }
        if outcome.status == 0 { return "ok" }
        if let launchError { return "failed: \(launchError.localizedDescription)" }
        return "failed: screencapture exited \(outcome.status), \(outcome.tries) tries" + (said.isEmpty ? "" : ": \(said)")
        #else
        return "unsupported: shots need the Mac"
        #endif
    }
}
