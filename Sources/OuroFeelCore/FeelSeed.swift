/// The spec's random numbers (mulberry32): one seed gives the same sequence on every platform.
public struct FeelRandom: Sendable {
    private var state: UInt32

    public init(seed: UInt32) { state = seed }

    /// The next number, from 0 up to 1.
    public mutating func next() -> Double {
        state &+= 0x6d2b_79f5
        var t = state
        t = (t ^ (t >> 15)) &* (t | 1)
        t ^= t &+ (t ^ (t >> 7)) &* (t | 61)
        return Double(t ^ (t >> 14)) / 4_294_967_296
    }

    mutating func pick<T>(_ from: [T]) -> T { from[Int(next() * Double(from.count))] }
}

/// One made-up chat message.
public struct FeelMessage: Identifiable, Equatable, Sendable {
    public let id: String
    public let isFromUser: Bool
    public let name: String
    /// "9:41 AM", from the message's place in the history.
    public let time: String
    public let text: String

    /// `count` messages, oldest first, numbered from `first`: the same ones, to the letter, that the web driver's
    /// `conversation` makes from this seed (ourostack/ouro-ui, `feel/data/seed.ts`), so both platforms lay out the same words.
    public static func conversation(seed: UInt32, count: Int, first: Int = 0) -> [FeelMessage] {
        var cast = FeelRandom(seed: seed)
        let person = cast.pick(people), agent = cast.pick(agents)
        var random = FeelRandom(seed: seed &* 100_003 &+ UInt32(truncatingIfNeeded: first))
        return (first..<first + count).map { n in
            let isFromUser = random.next() < 0.5
            let roll = random.next()
            let sentences = roll < 0.6 ? 1 + Int(random.next() * 2) : roll < 0.9 ? 3 + Int(random.next() * 4) : 8 + Int(random.next() * 10)
            let minutes = 8 * 60 + n * 3
            let hour = minutes / 60 % 12 == 0 ? 12 : minutes / 60 % 12
            let minute = minutes % 60
            return FeelMessage(id: "m\(n)", isFromUser: isFromUser, name: isFromUser ? person : agent,
                               time: "\(hour):\(minute < 10 ? "0" : "")\(minute) \(minutes / 60 % 24 < 12 ? "AM" : "PM")",
                               text: (0..<sentences).map { _ in sentence(&random) }.joined(separator: " "))
        }
    }

    private static func sentence(_ random: inout FeelRandom) -> String {
        let length = 4 + Int(random.next() * 14)
        let text = (0..<length).map { _ in random.pick(words) }.joined(separator: " ")
        return text.prefix(1).uppercased() + text.dropFirst() + "."
    }

    private static let people = ["Ana Lind", "Rui Okafor", "Mira Sato", "Joel Haddad", "Ines Varga"]
    private static let agents = ["inbox-agent", "calendar-agent", "notes-agent", "travel-agent"]
    private static let words = ("the a plan draft note list room week time table call page team park lunch train bread oven map trip "
        + "review send move check share open close start finish build test write read update order book "
        + "quick later today soon early small long fresh clear warm green blue quiet busy ready "
        + "and but so then also maybe still just again first next last").split(separator: " ").map(String.init)
}
