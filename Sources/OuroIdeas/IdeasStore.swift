public import Foundation

/// Where an app keeps its ideas: the functions the screens call. The screens keep nothing and send nothing themselves,
/// so each of these is the app's own, over its own service. Make every one safe to run twice, and throw ``IdeasRefusal``
/// whenever the service answers with a no, "no such idea" included. Any other error means it may not have been reached.
///
/// An app whose board is on Ouro's own service needs none of this: the `OuroIdeasService` library has the store ready.
///
/// ```swift
/// let store = IdeasStore(
///     load: { try await service.page() },
///     send: { try await service.send($0) },
///     …
/// )
/// ```
public struct IdeasStore: Sendable {
    /// The whole page. Tell the service the app's version in every call, so it knows whose copy has what's been built.
    public var load: @Sendable () async throws -> IdeasPage
    /// Sends an idea, or gives back the one already sent with this id. A service may make several of one Send; this id
    /// then stands for all of them in ``changeWords`` and ``takeDown``.
    public var send: @Sendable (IdeasDraft) async throws -> IdeasMine
    /// "Yes, that!"
    public var yes: @Sendable (_ id: String) async throws -> IdeasMine
    /// New words, which replace what was sent.
    public var changeWords: @Sendable (_ id: String, _ words: String) async throws -> IdeasMine
    /// Deletes an idea. It may never have arrived, which isn't an error, and one that arrives later stays deleted.
    public var takeDown: @Sendable (_ id: String) async throws -> Void
    /// Deletes everything this person sent and wanted.
    public var takeAllBack: @Sendable () async throws -> Void
    public var want: @Sendable (_ id: String, _ wanted: Bool) async throws -> IdeasOther
    public var report: @Sendable (_ id: String) async throws -> Void
    private enum Acknowledgement: Sendable {
        case ids(@Sendable ([String]) async throws -> Void)
        case states(@Sendable ([IdeasSeen]) async throws -> Void)
    }
    private var acknowledgement: Acknowledgement

    /// What the person has looked at. A state-aware store cannot acknowledge IDs without their states.
    @available(*, deprecated, message: "Use saw to include the state the person saw.")
    public var seen: @Sendable (_ ids: [String]) async throws -> Void {
        get {
            switch acknowledgement {
            case .ids(let seen): return seen
            case .states: return { _ in throw IdeasRefusal("Use saw to include the state the person saw.") }
            }
        }
        set { acknowledgement = .ids(newValue) }
    }
    /// What the person has looked at, each with the state it was in on their screen.
    public var saw: @Sendable (_ ideas: [IdeasSeen]) async throws -> Void {
        get {
            switch acknowledgement {
            case .ids(let seen): return { try await seen($0.map(\.id)) }
            case .states(let saw): return saw
            }
        }
        set { acknowledgement = .states(newValue) }
    }
    /// A drawing's picture, by the name in ``IdeasDrawing``.
    public var picture: @Sendable (_ name: String) async throws -> Data
    /// Searches the whole board for what the person is writing, and gives back a page with only what it finds. It's
    /// called only when ``IdeasPage/more`` says some weren't sent. Without it, writing finds only the ones that were.
    public var find: (@Sendable (_ words: String) async throws -> IdeasPage)?
    /// Says where this person's notifications go: an address from ``IdeasPhone/address``, or nil for nowhere. Leave it
    /// out when your service finds the phone some other way. Set it on the store once it's made.
    public var news: (@Sendable (_ address: String?) async throws -> Void)?
    /// Whether this copy of the app gave ``news`` an address that the service may still have, even before the app was
    /// last closed. Only then is nil sent, so a phone that never turned these on can't turn off another one's. Without
    /// it, only what was given since the app opened counts.
    public var gaveAddress: (@Sendable () -> Bool)?

    public init(
        load: @escaping @Sendable () async throws -> IdeasPage,
        send: @escaping @Sendable (IdeasDraft) async throws -> IdeasMine,
        yes: @escaping @Sendable (_ id: String) async throws -> IdeasMine,
        changeWords: @escaping @Sendable (_ id: String, _ words: String) async throws -> IdeasMine,
        takeDown: @escaping @Sendable (_ id: String) async throws -> Void,
        takeAllBack: @escaping @Sendable () async throws -> Void,
        want: @escaping @Sendable (_ id: String, _ wanted: Bool) async throws -> IdeasOther,
        report: @escaping @Sendable (_ id: String) async throws -> Void,
        saw: @escaping @Sendable (_ ideas: [IdeasSeen]) async throws -> Void,
        picture: @escaping @Sendable (_ name: String) async throws -> Data
    ) {
        self.init(load: load, send: send, yes: yes, changeWords: changeWords, takeDown: takeDown,
                  takeAllBack: takeAllBack, want: want, report: report, saw: saw, picture: picture, find: nil)
    }

    public init(
        load: @escaping @Sendable () async throws -> IdeasPage,
        send: @escaping @Sendable (IdeasDraft) async throws -> IdeasMine,
        yes: @escaping @Sendable (_ id: String) async throws -> IdeasMine,
        changeWords: @escaping @Sendable (_ id: String, _ words: String) async throws -> IdeasMine,
        takeDown: @escaping @Sendable (_ id: String) async throws -> Void,
        takeAllBack: @escaping @Sendable () async throws -> Void,
        want: @escaping @Sendable (_ id: String, _ wanted: Bool) async throws -> IdeasOther,
        report: @escaping @Sendable (_ id: String) async throws -> Void,
        saw: @escaping @Sendable (_ ideas: [IdeasSeen]) async throws -> Void,
        picture: @escaping @Sendable (_ name: String) async throws -> Data,
        find: (@Sendable (_ words: String) async throws -> IdeasPage)?
    ) {
        self.load = load
        self.send = send
        self.yes = yes
        self.changeWords = changeWords
        self.takeDown = takeDown
        self.takeAllBack = takeAllBack
        self.want = want
        self.report = report
        self.acknowledgement = .states(saw)
        self.picture = picture
        self.find = find
    }

    @available(*, deprecated, message: "Use init with saw to include the state the person saw.")
    public init(
        load: @escaping @Sendable () async throws -> IdeasPage,
        send: @escaping @Sendable (IdeasDraft) async throws -> IdeasMine,
        yes: @escaping @Sendable (_ id: String) async throws -> IdeasMine,
        changeWords: @escaping @Sendable (_ id: String, _ words: String) async throws -> IdeasMine,
        takeDown: @escaping @Sendable (_ id: String) async throws -> Void,
        takeAllBack: @escaping @Sendable () async throws -> Void,
        want: @escaping @Sendable (_ id: String, _ wanted: Bool) async throws -> IdeasOther,
        report: @escaping @Sendable (_ id: String) async throws -> Void,
        seen: @escaping @Sendable (_ ids: [String]) async throws -> Void,
        picture: @escaping @Sendable (_ name: String) async throws -> Data
    ) {
        self.init(load: load, send: send, yes: yes, changeWords: changeWords, takeDown: takeDown,
                  takeAllBack: takeAllBack, want: want, report: report, saw: { try await seen($0.map(\.id)) },
                  picture: picture)
        self.acknowledgement = .ids(seen)
    }
}

/// An idea the person has looked at, and what they saw of it. A service that has moved on since knows they haven't seen
/// the newer answer.
public struct IdeasSeen: Codable, Sendable, Equatable {
    public var id: String
    /// Its state or place, exactly as the service sent it.
    public var state: String

    public init(id: String, state: String) {
        self.id = id
        self.state = state
    }
}

/// Thrown by an ``IdeasStore`` function when the service said no, so the person reads why instead of being told to check
/// their connection. The page loads again after one.
public struct IdeasRefusal: Error, Sendable, Equatable {
    /// One plain sentence for the person, such as "There's an answer already, so send that as a new idea."
    public var says: String
    public init(_ says: String) { self.says = says }
}

/// The app's own words for its board.
public struct IdeasWords: Sendable, Equatable {
    /// The app's name, as in "New in Poopalz".
    public var app: String
    /// Real questions that get somebody going, such as "is there a poo missing from the wheel?".
    public var questions: [String]
    /// The companies whose AI reads an idea, such as "Anthropic". Empty only when no outside company's does. The service
    /// can say for itself, in ``IdeasPage/readBy``.
    public var readBy: [String]
    /// Who sees an idea. Nil says "Everyone can see your idea, without your name.", or with no board, "Only we see your idea."
    public var whoSees: String?
    /// What it says under an idea that was just sent.
    public var sent: String

    public init(app: String, questions: [String], readBy: [String], whoSees: String? = nil,
                sent: String = "Sent. You'll usually get an answer in a few minutes.") {
        self.app = app
        self.questions = questions
        self.readBy = readBy
        self.whoSees = whoSees
        self.sent = sent
    }

    /// The line under the paper before Send.
    func beforeSend(board: Bool, readBy: [String]) -> String {
        let who = whoSees ?? (board ? "Everyone can see your idea, without your name." : "Only we see your idea.")
        guard !readBy.isEmpty else { return who }
        let owners = readBy.map { "\($0)'s" }.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
        return "\(who) \(owners) AI \(readBy.count == 1 ? "reads" : "read") it first."
    }
}

/// The parts of the idea board an app can leave out. The box itself always works.
public struct IdeasParts: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// Other people's ideas.
    public static let board = IdeasParts(rawValue: 1 << 0)
    /// Pencil drawings. Without them, the one line stands in.
    public static let drawings = IdeasParts(rawValue: 1 << 1)
    /// The person's words in a frame under the finished thing.
    public static let frame = IdeasParts(rawValue: 1 << 2)
    public static let all: IdeasParts = [.board, .drawings, .frame]
}

/// The app's own notifications, for "Tell me on my phone". The iPhone's question comes only from a tap on it.
///
/// With Ouro's service, your own server sends them, and `address` says where. <doc:Notifications> has the steps. Without
/// an `address`, that service can't tell anybody anything, so the button isn't offered. A service of your own that
/// already knows the phone needs none.
public struct IdeasPhone: Sendable {
    /// Whether the app could still ask: its notifications are off, and the iPhone would show its question.
    public var canAsk: @Sendable () async -> Bool
    /// Asks. True when the app can now tell the person.
    public var ask: @Sendable () async -> Bool
    /// Where to send this person's notifications about ideas, or nil when they don't get them: the app's are off, or they
    /// turned these off. Throw when you can't find out just now, and nothing changes until you can.
    ///
    /// Nil stops them for every phone that shares the board's id. So when that id is an account's, give the account's
    /// address for as long as any of its phones gets these, and nil only when none does.
    ///
    /// It's 32 to 200 letters, digits, `-` or `_`, made up by your server, which has to know the phone by the time it
    /// answers. This is called straight after ``ask``, so wait here for the phone's token to reach your server, and
    /// throw if that takes more than half a minute, because a later choice isn't heard until this ends. It's
    /// called only for somebody with something on the board, or whose address this copy gave before, and never shows the
    /// iPhone's question. Anybody who has the address can make the phone buzz, so keep it out of logs.
    public var address: (@Sendable () async throws -> String?)?

    /// For a service that already knows the phone.
    public init(canAsk: @escaping @Sendable () async -> Bool, ask: @escaping @Sendable () async -> Bool) {
        self.canAsk = canAsk
        self.ask = ask
    }

    public init(canAsk: @escaping @Sendable () async -> Bool, ask: @escaping @Sendable () async -> Bool,
                address: @escaping @Sendable () async throws -> String?) {
        self.canAsk = canAsk
        self.ask = ask
        self.address = address
    }
}
