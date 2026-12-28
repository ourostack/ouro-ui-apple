/// Reads the screen for a check, and keeps why it couldn't. A simulator on a slow Mac sometimes loses one read. A check that
/// took that for an empty screen failed an app with nothing wrong, and hid the reason (#549).
public struct FeelScreenRead: Sendable {
    /// Why a read failed twice, for the next result to say.
    var why: String?
    /// Whether the newest read failed.
    public internal(set) var unread = false
    /// The app's main thread was too busy to answer a read. That is the app's own fault, so no later read makes up for it.
    var busy: String?
    /// Why a picture couldn't be taken. A later read doesn't make up for it: a check without its picture may find nothing.
    var noPicture: String?

    public init() {}

    /// What `read` gives, asked once more when it throws or gives a screen with nothing on it. The second answer stands: an
    /// empty screen comes back as it is, for the check to judge, and nil means the screen couldn't be read.
    public mutating func callAsFunction<Screen>(isEmpty: (Screen) -> Bool, again pause: () -> Void, _ read: () throws -> Screen) -> Screen? {
        var failure: String?
        for last in [false, true] {
            do {
                let screen = try read()
                if last || !isEmpty(screen) { unread = false; return screen }
            } catch {
                let said = "\(error)"
                if said.contains("main thread busy") { busy = busy ?? said }
                failure = said
            }
            if !last { pause() }
        }
        why = failure
        unread = true
        return nil
    }

    /// Says why a picture of the app couldn't be taken.
    public mutating func losePicture(_ why: String) {
        if why.contains("main thread busy") { busy = busy ?? why }
        noPicture = noPicture ?? why
    }

    /// Says that the app's frame came back empty after `seconds`, and that reading the whole screen gave none either.
    /// `before` is whether the check's own newest read had failed: the one made for the picture isn't the check's, and must
    /// not excuse what a read that worked found missing.
    public mutating func loseFrame(after seconds: Double, unread before: Bool) {
        losePicture(unread ? why ?? Self.cameBackEmpty(after: seconds) : Self.cameBackEmpty(after: seconds))
        unread = before
    }

    /// The same `before`, when reading the whole screen did give a frame: a good read for the picture doesn't give the
    /// check the words its own read lost.
    public mutating func foundFrame(unread before: Bool) { unread = before }

    /// What to say of a frame that was empty after `seconds`, and again when asked once more. `ci-ui-infra.sh` knows the
    /// words for a read that hung, which is the Mac's fault; a quick empty one is the app's.
    public static func cameBackEmpty(after seconds: Double) -> String {
        seconds >= 20 ? "a read of the app hung for \(Int(seconds)) s and came back empty" : "the app came back with an empty frame, twice"
    }

    /// For the start of a check that can fail before it reads the screen itself: a read lost earlier, such as the test's own
    /// `feel.controls()`, isn't why its control is missing. An app that hung is still reported.
    public mutating func startCheck() {
        why = nil
        unread = false
        noPicture = nil
    }

    /// The result with the reason in it, when the check couldn't judge something or the screen couldn't be read at the end.
    /// A check never passes on a screen it couldn't read. Each result answers for the reads since the one before it.
    public mutating func explain(_ result: FeelResult) -> FeelResult {
        defer { self = FeelScreenRead() }
        let lost = busy != nil || noPicture != nil || unread
        guard let why = busy ?? noPicture ?? why, lost || result.findings.contains(where: \.unchecked) else { return result }
        var result = result
        result.passed = false
        let reason = "reading the screen failed: \(why)"
        result.findings.append(.couldNotCheck(reason))
        // First in the log, where ci-ui-infra.sh looks for the machine's failures, unless the check found something itself,
        // or a later read worked and something else may be why it couldn't check. A lost picture isn't why a control is
        // missing: that was seen in a read that worked, and may be the app's fault.
        let missing = busy == nil && !unread && result.findings.contains { $0.unchecked && $0.what.contains("on screen") }
        if lost, !missing, result.detections.isEmpty, !result.findings.contains(where: \.neverReady) { result.summary = "could not check: " + reason }
        return result
    }
}
