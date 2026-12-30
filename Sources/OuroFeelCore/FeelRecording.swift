import Foundation

/// What a UI test and the in-app recorder (`OuroFeelRecorder`) agree on: the launch variable naming the folder they
/// share, the Darwin notifications that start and stop a film, and the files in that folder.
public enum FeelRecording {
    /// The launch environment key that holds the shared folder.
    public static let directoryVariable = "OURO_FEEL_RECORD_DIR"
    public static let startNotification = "bot.ouro.feel.record.start"
    public static let stopNotification = "bot.ouro.feel.record.stop"
    /// The request the test writes before it posts start.
    public static let requestFile = "request.json"
    /// The marker the app writes once it is recording, and the film it writes when it stops. Both carry the request's
    /// id, so a film that a timed-out request finishes late is never read as the next request's.
    public static func recordingFile(_ id: String) -> String { "recording-\(id)" }
    public static func filmFile(_ id: String) -> String { "film-\(id).json" }
    public static func picturesFile(_ id: String) -> String { "pictures-\(id)" }
    /// Also how a film is known to be one sample per frame: `FeelFilm.hitches` reads only films with exactly this.
    public static let timedBy = "the app's display (an in-app sample every frame, CADisplayLink)"

    /// The injectable recorder's binary inside its framework (the `OuroFeelRecorderInjectable` product).
    public static let injectableBinary = "OuroFeelRecorderInjectable.framework/OuroFeelRecorderInjectable"

    /// The injectable recorder in the first of `frameworkDirectories` that holds it: a UI test bundle that links the
    /// product carries it in its own Frameworks folder, or in its runner's.
    public static func injectableLibrary(in frameworkDirectories: [URL],
                                         exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> String? {
        frameworkDirectories.map { $0.appendingPathComponent(injectableBinary).path }.first(where: exists)
    }

    /// What loads the injectable recorder into the app and points it at the shared folder.
    public static func injectionEnvironment(library: String, directory: String) -> [String: String] {
        ["DYLD_INSERT_LIBRARIES": library, directoryVariable: directory]
    }

    /// What the test asks the app to film.
    public struct Request: Codable, Equatable, Sendable {
        public var id: String
        public var keys: [String]
        /// Every copy of each key on screen, not only the frontmost: for counting double draws frame by frame.
        public var copies: Bool
        /// The control to press once what draws the first key is on its way, and film what it does then.
        public var interruptedBy: String?
        /// Whether to film what was there at the start for as long as it is drawn, behind a page that takes it from VoiceOver too.
        public var covered = false
        /// Film pictures of the screen instead of where things are (``FeelPictures``).
        public var pictures = false
        /// With `pictures`: turn everything that can be turned, one step on and one back.
        public var turns = false
        public init(id: String = UUID().uuidString, keys: [String], copies: Bool = false) {
            self.id = id
            self.keys = keys
            self.copies = copies
        }
        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            keys = try c.decode([String].self, forKey: .keys)
            // A request from before copies existed asks for one copy per key.
            copies = try c.decodeIfPresent(Bool.self, forKey: .copies) ?? false
            interruptedBy = try c.decodeIfPresent(String.self, forKey: .interruptedBy)
            covered = try c.decodeIfPresent(Bool.self, forKey: .covered) ?? false
            pictures = try c.decodeIfPresent(Bool.self, forKey: .pictures) ?? false
            turns = try c.decodeIfPresent(Bool.self, forKey: .turns) ?? false
        }
    }
}
