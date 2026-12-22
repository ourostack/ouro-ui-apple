public import Foundation

/// Which of the two phones in a two-phone walk this test run is.
public enum OuroPhoneRole: String, Sendable, CaseIterable {
    case a = "A"
    case b = "B"

    public var other: OuroPhoneRole { self == .a ? .b : .a }
}

/// The file protocol between two UI tests running at once on two simulators. A phone posts a named signal with a value
/// (an invite code, "joined") as `<role>.<name>.signal` in a folder both runs share, and the other phone reads it.
/// `scripts/two-phones.py` makes the folder, and writes `<role>.ended` when that phone's test run is over, so a phone
/// waiting for one that already failed stops at once.
public struct OuroPhoneSignals: Sendable {
    public static let roleVariable = "OURO_PHONE"
    public static let directoryVariable = "OURO_PHONES_DIR"

    public enum Problem: Error, Equatable, CustomStringConvertible {
        case notSet(String)
        case badName(String)
        case otherPhoneEnded(String)
        case timedOut(String, TimeInterval)

        public var description: String {
            switch self {
            case .notSet(let variable): "\(variable) is not set. Run the walk with scripts/two-phones.py or the two-phones.yml workflow."
            case .badName(let name): "\"\(name)\" can't name a signal: use letters, digits, - and _."
            case .otherPhoneEnded(let name): "The other phone's test ended without posting \"\(name)\". Read its result first."
            case .timedOut(let name, let seconds): "The other phone did not post \"\(name)\" within \(Int(seconds)) seconds."
            }
        }
    }

    public let role: OuroPhoneRole
    public let directory: URL

    public init(role: OuroPhoneRole, directory: URL) {
        self.role = role
        self.directory = directory
    }

    /// This run's role and folder, from the variables the runner sets.
    public init(environment: [String: String] = ProcessInfo.processInfo.environment) throws {
        guard let role = environment[Self.roleVariable].flatMap(OuroPhoneRole.init(rawValue:)) else { throw Problem.notSet(Self.roleVariable) }
        guard let path = environment[Self.directoryVariable], !path.isEmpty else { throw Problem.notSet(Self.directoryVariable) }
        self.init(role: role, directory: URL(fileURLWithPath: path, isDirectory: true))
    }

    /// Tells the other phone something happened. Posting a name again replaces its value.
    public func post(_ name: String, _ value: String = "") throws {
        try Data(value.utf8).write(to: file(role, name), options: .atomic)
    }

    /// What the other phone posted under `name`, or nil when it hasn't yet.
    public func read(_ name: String) throws -> String? {
        let url = try file(role.other, name)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// Waits for the other phone to post `name`. `pause` waits between looks; the test helper runs the run loop in it.
    public func wait(for name: String, timeout: TimeInterval, clock: () -> Date = Date.init,
                     pause: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }) throws -> String {
        let end = clock().addingTimeInterval(timeout)
        while true {
            // Whether it ended is read first: a phone that posts and then ends has still posted.
            let ended = FileManager.default.fileExists(atPath: directory.appendingPathComponent("\(role.other.rawValue).ended").path)
            if let value = try read(name) { return value }
            if ended { throw Problem.otherPhoneEnded(name) }
            if clock() >= end { throw Problem.timedOut(name, timeout) }
            pause(0.25)
        }
    }

    private func file(_ role: OuroPhoneRole, _ name: String) throws -> URL {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        guard !name.isEmpty, name.unicodeScalars.allSatisfy(allowed.contains) else { throw Problem.badName(name) }
        return directory.appendingPathComponent("\(role.rawValue).\(name).signal")
    }
}
