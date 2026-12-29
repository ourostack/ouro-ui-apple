public import Foundation

/// Everything on an app's idea board, as one person sees it. It decodes the page a board's service sends: a field it
/// doesn't know is ignored, and an idea it can't read is left out, so a newer service never empties an older app's page.
///
/// No type here can hold who sent an idea, and ``IdeasOther/count`` exists only once the person wants it.
public struct IdeasPage: Codable, Sendable, Equatable {
    /// Whether the box takes ideas. Shut, it says so in place of the paper.
    public var open: Bool
    /// The person's own ideas, in the order they show.
    public var yours: [IdeasMine]
    /// Everybody else's, and the app's own, in the order they show.
    public var others: [IdeasOther]
    /// The one new thing in the whole app that gets a line under it.
    public var new: IdeasNew?
    /// The companies whose AI reads an idea, when the service says. It wins over ``IdeasWords/readBy``.
    public var readBy: [String]?
    /// There are others the service didn't send, which ``IdeasStore/find`` reaches.
    public var more: Bool

    public init(open: Bool = true, yours: [IdeasMine] = [], others: [IdeasOther] = [], new: IdeasNew? = nil,
                readBy: [String]? = nil) {
        self.init(open: open, yours: yours, others: others, new: new, readBy: readBy, more: false)
    }

    public init(open: Bool = true, yours: [IdeasMine] = [], others: [IdeasOther] = [], new: IdeasNew? = nil,
                readBy: [String]? = nil, more: Bool) {
        self.open = open
        self.yours = yours
        self.others = others
        self.new = new
        self.readBy = readBy
        self.more = more
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        open = try values.decodeIfPresent(Bool.self, forKey: .open) ?? true
        yours = try values.decodeIfPresent([Readable<IdeasMine>].self, forKey: .yours)?.compactMap(\.value) ?? []
        others = try values.decodeIfPresent([Readable<IdeasOther>].self, forKey: .others)?.compactMap(\.value) ?? []
        new = try? values.decodeIfPresent(IdeasNew.self, forKey: .new)
        readBy = try? values.decodeIfPresent([String].self, forKey: .readBy)
        more = (try? values.decodeIfPresent(Bool.self, forKey: .more)) ?? false
    }

    /// A value, or nothing when it can't be read.
    private struct Readable<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: any Decoder) throws { value = try? Value(from: decoder) }
    }
}

/// An idea this person sent.
public struct IdeasMine: Codable, Sendable, Equatable, Identifiable {
    public enum State: String, Codable, Sendable, CaseIterable {
        /// Sent, and either not answered or still being decided.
        case sent
        /// We like it, and it waits for "Yes, that!".
        case asked
        case yes
        /// Not going in, or not going on the board. ``IdeasMine/answer`` says why.
        case no
        case `in`

        /// A service can also say `kept`, for one that stays off the board, and `deciding`, for one still being decided.
        public init(from decoder: any Decoder) throws {
            let name = try decoder.singleValueContainer().decode(String.self)
            switch name {
            case "kept": self = .no
            case "deciding": self = .sent
            default:
                guard let state = State(rawValue: name) else {
                    throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "No such state: \(name)"))
                }
                self = state
            }
        }
    }

    public var id: String
    public var words: String
    public var state: State {
        didSet {
            stateAsSent = state.rawValue
            mayChange = nil
        }
    }
    /// The state in the service's own word, which can say more than ``state`` does.
    private(set) var stateAsSent: String
    /// Whether its words can change, when the service says so itself.
    private var mayChange: Bool?
    /// What the app says back, such as the reason for a no.
    public var answer: String?
    /// What would happen, in one line, for something there is nothing to draw of.
    public var line: String?
    public var drawing: IdeasDrawing?
    /// Where in the app the finished thing is, by the name the app gives ``IdeasSpot``.
    public var spot: String?
    /// Something here the person hasn't seen yet.
    public var unseen: Bool
    /// It's in a newer version than the one on this phone.
    public var update: Bool

    private enum CodingKeys: String, CodingKey {
        case id, words, answer, line, drawing, spot, unseen, update
        // Written back in the service's own word, so a page an app keeps loads as it came.
        case stateAsSent = "state"
        case mayChange = "canChange"
    }

    /// Its words can change until it's a yes or a no.
    public init(id: String, words: String, state: State = .sent, answer: String? = nil, line: String? = nil,
                drawing: IdeasDrawing? = nil, spot: String? = nil, unseen: Bool = false, update: Bool = false) {
        self.init(id: id, words: words, state: state, answer: answer, line: line, drawing: drawing, spot: spot,
                  unseen: unseen, update: update, canChange: nil)
    }

    /// A nil `canChange` means its words can change until it's a yes or a no.
    public init(id: String, words: String, state: State = .sent, answer: String? = nil, line: String? = nil,
                drawing: IdeasDrawing? = nil, spot: String? = nil, unseen: Bool = false, update: Bool = false,
                canChange: Bool?) {
        self.id = id
        self.words = words
        self.state = state
        mayChange = canChange
        stateAsSent = state.rawValue
        self.answer = answer
        self.line = line
        self.drawing = drawing
        self.spot = spot
        self.unseen = unseen
        self.update = update
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        words = try values.decode(String.self, forKey: .words)
        state = try values.decode(State.self, forKey: .stateAsSent)
        stateAsSent = try values.decode(String.self, forKey: .stateAsSent)
        mayChange = try values.decodeIfPresent(Bool.self, forKey: .mayChange)
        answer = try values.decodeIfPresent(String.self, forKey: .answer)
        line = try values.decodeIfPresent(String.self, forKey: .line)
        drawing = try? values.decodeIfPresent(IdeasDrawing.self, forKey: .drawing)
        spot = try values.decodeIfPresent(String.self, forKey: .spot)
        unseen = try values.decodeIfPresent(Bool.self, forKey: .unseen) ?? false
        update = try values.decodeIfPresent(Bool.self, forKey: .update) ?? false
    }
}

extension IdeasMine {
    /// Whether its words can still change. Once it's a yes it's on its way, and new words are a new idea. A service can
    /// say so itself, such as for an idea nobody could make out, whose answer asks for other words.
    public var canChange: Bool { mayChange ?? (state == .sent || state == .asked) }
}

/// An idea on the board that isn't this person's. Nothing says whose it is.
public struct IdeasOther: Codable, Sendable, Equatable, Identifiable {
    public enum Place: String, Codable, Sendable, CaseIterable {
        case idea, building
        case `in`
        /// Turned down. Only somebody who wanted it is still shown it.
        case no
    }

    public var id: String
    /// Missing once its writer took it back.
    public var words: String?
    public var place: Place
    public var answer: String?
    public var line: String?
    public var drawing: IdeasDrawing?
    public let wanted: Bool
    /// How many other people want it. Nil until this person does, whatever the service sent, and nil when nobody else does.
    public let count: Int?
    /// Whether the person can report it. The app's own ideas can't be.
    public var canReport: Bool
    public var spot: String?
    public var unseen: Bool
    /// It's in a newer version than the one on this phone.
    public var update: Bool

    public init(id: String, words: String?, place: Place = .idea, answer: String? = nil, line: String? = nil,
                drawing: IdeasDrawing? = nil, wanted: Bool = false, count: Int? = nil, canReport: Bool = true,
                spot: String? = nil, unseen: Bool = false, update: Bool = false) {
        self.id = id
        self.words = words
        self.place = place
        self.answer = answer
        self.line = line
        self.drawing = drawing
        self.wanted = wanted
        self.count = wanted ? count.flatMap { $0 > 0 ? $0 : nil } : nil
        self.canReport = canReport
        self.spot = spot
        self.unseen = unseen
        self.update = update
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try values.decode(String.self, forKey: .id),
            words: try values.decodeIfPresent(String.self, forKey: .words),
            place: try values.decode(Place.self, forKey: .place),
            answer: try values.decodeIfPresent(String.self, forKey: .answer),
            line: try values.decodeIfPresent(String.self, forKey: .line),
            drawing: try? values.decodeIfPresent(IdeasDrawing.self, forKey: .drawing),
            wanted: try values.decodeIfPresent(Bool.self, forKey: .wanted) ?? false,
            count: try values.decodeIfPresent(Int.self, forKey: .count),
            canReport: try values.decodeIfPresent(Bool.self, forKey: .canReport) ?? true,
            spot: try values.decodeIfPresent(String.self, forKey: .spot),
            unseen: try values.decodeIfPresent(Bool.self, forKey: .unseen) ?? false,
            update: try values.decodeIfPresent(Bool.self, forKey: .update) ?? false
        )
    }

    /// Whether "I want this" does anything. Once it's in or turned down there is nothing left to want.
    public var canWant: Bool { place == .idea || place == .building }

    /// The same idea, wanted or not. Its count comes back from the service.
    func wanting(_ wanted: Bool) -> IdeasOther {
        IdeasOther(id: id, words: words, place: place, answer: answer, line: line, drawing: drawing, wanted: wanted,
                   count: nil, canReport: canReport, spot: spot, unseen: unseen, update: update)
    }
}

/// A pencil drawing of an idea, as two pictures the app's store fetches (``IdeasStore/picture``).
public struct IdeasDrawing: Codable, Sendable, Equatable {
    /// The app's own page with the pencil on it, shown with "Is this what you meant?".
    public var screen: String
    /// The pencil lines alone on a clear background, for the board and for colouring in.
    public var alone: String?
    /// What VoiceOver reads.
    public var says: String

    public init(screen: String, alone: String? = nil, says: String) {
        self.screen = screen
        self.alone = alone
        self.says = says
    }
}

/// The one new thing in the app that gets a line under it: "New: the brick".
public struct IdeasNew: Codable, Sendable, Equatable {
    public var id: String
    public var spot: String
    /// What the thing is, as it reads after "New:", such as "the brick".
    public var name: String

    public init(id: String, spot: String, name: String) {
        self.id = id
        self.spot = spot
        self.name = name
    }
}

/// An idea on its way out.
public struct IdeasDraft: Sendable, Equatable {
    /// Made on the phone, so sending again after a dropped connection is the same idea.
    public var id: String
    public var words: String
    /// A JPEG with nothing in it but the picture: no place, date or camera.
    public var photo: Data?

    public init(id: String, words: String, photo: Data? = nil) {
        self.id = id
        self.words = words
        self.photo = photo
    }
}
