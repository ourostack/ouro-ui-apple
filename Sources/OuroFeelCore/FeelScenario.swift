/// A scenario Ouro Feel's shared spec names, so a web run and an Apple run of the same thing report under the same id
/// (ourostack/ouro-ui-core, `standard/feel/feel.spec.json`). A scenario the spec lacks is added there first.
public struct FeelScenario: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    /// A page of 200 older messages arrives above a reader who is up in a 200-message conversation.
    public static let historyPrepend = FeelScenario(rawValue: "history-prepend")
    /// Start the app when its process is not running, and time each launch stage.
    public static let launchCold = FeelScenario(rawValue: "launch-cold")
    /// Open the app's window when its process is already running, and time each launch stage.
    public static let launchWarm = FeelScenario(rawValue: "launch-warm")
    /// Open the conversations at the top of the list in turn.
    public static let `switch` = FeelScenario(rawValue: "switch")
    /// Flick up the longest conversation to its start while older history loads, then back down.
    public static let scroll = FeelScenario(rawValue: "scroll")
    /// Type a sentence in the reply box one key at a time.
    public static let typing = FeelScenario(rawValue: "typing")
    /// Type at 120 words a minute while new messages arrive.
    public static let typing120wpm = FeelScenario(rawValue: "typing-120wpm")
    /// Lose the network while reading and writing, then get it back.
    public static let networkDrop = FeelScenario(rawValue: "network-drop")
    /// Put the machine to sleep with the app open, wake it, and read the conversation that was open.
    public static let wake = FeelScenario(rawValue: "wake")

    /// What a run of it may measure at most, the same as on the web (ourostack/ouro-ui, `feel/cases.ts`); empty where
    /// there is no agreed limit yet, and the run only reports.
    public var limits: [String: Double] {
        self == .historyPrepend ? ["anchorMovePx": 1, "shifts": 0, "jumps": 0, "blankFrames": 0] : [:]
    }

    /// What the spec has every run of it measure, but for `layoutReads`, which is the web's alone. The report has each one,
    /// with a value or with why it has none.
    var measures: [String] {
        switch self {
        case .historyPrepend: ["jumps", "shifts", "anchorShiftPx", "anchorMovePx", "blankFrames", "forcedLayouts", "rowsMounted", "longestFrameMs"]
        case .launchCold: ["launchToFirstFrameMs", "launchToFirstLayoutMs", "launchToFirstRowMs", "firstRowMs", "launchToRowMs"]
        case .launchWarm: ["launchToFirstFrameMs", "launchToFirstLayoutMs", "launchToFirstRowMs", "firstRowMs"]
        case .switch, .wake: ["blankFrames", "jumps", "longestFrameMs"]
        case .scroll: ["blankFrames", "jumps", "shifts", "anchorShiftPx", "deadInput", "inputToMotionP95Ms", "longestFrameMs"]
        case .typing, .typing120wpm: ["keyToPaintP95Ms", "longestFrameMs"]
        case .networkDrop: ["blankFrames", "jumps"]
        default: []
        }
    }

    /// The spec's measures Ouro Feel can't take on Apple, and why.
    static let notOnApple = [
        "forcedLayouts": "Ouro Feel doesn't count layout passes on Apple",
        "longestFrameMs": "the recorder reads every row in every frame, and its own work would count as the app's",
        "firstRowMs": "it counts from a page's navigation, which an app doesn't have",
    ]

    public static let all: [FeelScenario] = [.historyPrepend, .launchCold, .launchWarm, .switch, .scroll, .typing, .typing120wpm, .networkDrop, .wake]
}
