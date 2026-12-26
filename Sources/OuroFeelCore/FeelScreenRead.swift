/// Reads the screen for a check, and keeps why it couldn't. A simulator on a slow Mac sometimes loses one read. A check that
/// took that for an empty screen failed an app with nothing wrong, and hid the reason (#549).
public struct FeelScreenRead: Sendable {
    /// Why a read failed, until a result has said so.
    var why: String?
    /// Whether the newest read failed.
    var unread = false

    public init() {}

    /// What `read` gives, asked once more when it throws or gives a screen with nothing on it. The second answer stands: an
    /// empty screen comes back as it is, for the check to judge, and nil means the screen couldn't be read.
    public mutating func callAsFunction<Screen>(isEmpty: (Screen) -> Bool, again pause: () -> Void, _ read: () throws -> Screen) -> Screen? {
        for last in [false, true] {
            do {
                let screen = try read()
                if last || !isEmpty(screen) { unread = false; return screen }
            } catch {
                why = "\(error)"
            }
            if !last { pause() }
        }
        unread = true
        return nil
    }

    /// The result with the reason in it, when the check couldn't judge something or the screen couldn't be read at the end.
    /// A check never passes on a screen it couldn't read.
    public mutating func explain(_ result: FeelResult) -> FeelResult {
        guard let why, unread || result.findings.contains(where: \.unchecked) else { return result }
        var result = result
        result.passed = false
        result.findings.append(.couldNotCheck("reading the screen failed: \(why)"))
        self = FeelScreenRead()
        return result
    }
}
