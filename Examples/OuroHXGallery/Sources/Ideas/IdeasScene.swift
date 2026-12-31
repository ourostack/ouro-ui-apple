import OuroIdeas

/// One side of the idea board, as one person meets it: every row of the design's "From every side" table that is a screen.
/// `-ideas <side> -crowd <one|three|lots> -signal <on|none|lost>` opens it, and nothing on it is a real person's idea.
struct IdeasScene {
    enum Side: String, CaseIterable {
        /// Just sent one, and nothing has come back.
        case sends
        /// Theirs is a yes with a drawing, and with one line when there's nothing to draw.
        case asked, askedLine = "asked-line"
        /// Theirs is in the app.
        case arrived
        /// Wants somebody else's, and then it's in the app.
        case wants, wanted
        /// Only looks.
        case reads
        /// Meets a new thing somebody else asked for.
        case meets
        /// Theirs is turned down, kept off the board, or somebody else's that they wanted is turned down.
        case no, kept, wantedNo = "wanted-no"
        /// Has sent a lot, and the answer is to the oldest.
        case answeredLast = "answered-last"
        /// The same, and theirs at the top is a yes to answer first; or the answer comes once the board is open; or
        /// everything above it has a drawing.
        case askedAndNo = "asked-and-no", answersLate = "answers-late", underDrawings = "under-drawings"
        /// Wanted one whose writer took it back.
        case takenBack = "taken-back"
        /// Wanted one that has an answer and isn't built yet.
        case wantedAnswer = "wanted-answer"
        /// The box is shut.
        case shut
    }

    /// How many people use the app.
    enum Crowd: String, CaseIterable { case one, three, lots }

    /// `none` from the start, or `lost` once the board has loaded.
    enum Signal: String { case on, none, lost }

    var side: Side
    var crowd: Crowd = .three
    var signal: Signal = .on
    /// The recipe and the row are in tabs of their own.
    var isInTabs = false
    /// Theirs is as long as an idea can be.
    var isLong = false
    /// How long the first page takes to come.
    var wait: Duration = .zero

    static let mine = "a timer on each step so i stop burning the garlic"
    static let long = String((0..<60).map { _ in mine }.joined(separator: ", and ").prefix(2000))
    static let drawing = IdeasDrawing(screen: "timer.screen", alone: "timer.alone", says: "A kitchen timer under the steps")

    /// The timer is in the app, so the app shows it.
    var hasTimer: Bool { [.arrived, .wanted, .meets].contains(side) }

    var page: IdeasPage {
        var page = IdeasPage(open: side != .shut, others: others)
        switch side {
        case .reads, .shut: break
        case .sends: page.yours = [IdeasMine(id: "mine", words: Self.mine)]
        case .asked: page.yours = [IdeasMine(id: "mine", words: Self.mine, state: .asked, line: "Every step with a time gets a timer. Tap it to start.",
                                    drawing: Self.drawing, unseen: true)]
        case .askedLine:
            page.yours = [IdeasMine(id: "mine", words: "tell me to take the butter out", state: .asked,
                                    line: "You'd get a nudge an hour before you start cooking.", unseen: true)]
        case .arrived:
            page.yours = [IdeasMine(id: "mine", words: isLong ? Self.long : Self.mine, state: .in, drawing: Self.drawing, spot: "recipe.timer", unseen: true)]
        case .no:
            page.yours = [IdeasMine(id: "mine", words: "let me star recipes out of 5", state: .no,
                                    answer: "No. The heart already keeps the ones you like, and stars wouldn't help you pick dinner.", unseen: true)]
        case .kept:
            page.yours = [IdeasMine(id: "mine", words: "share my shopping with my neighbour at number 12", state: .no,
                                    answer: "This one isn't going on the board, because it says where somebody lives. Send it without that and we'll look again.", unseen: true, canChange: true)]
        case .answeredLast, .askedAndNo, .answersLate:
            let waiting = ["a list of what's in the freezer", "bigger letters when i'm cooking", "tell me when the oven's hot", "a photo of every step", "what goes with leftover rice", "sort my list by aisle"]
            page.yours = waiting.enumerated().map { IdeasMine(id: "waiting-\($0)", words: $1) }
                + [IdeasMine(id: "mine", words: "let me star recipes out of 5", state: .no, answer: "No. The heart already keeps the ones you like.", unseen: true)]
            if side == .askedAndNo {
                page.yours.insert(IdeasMine(id: "asked", words: Self.mine, state: .asked, line: "Every step with a time gets a timer.", drawing: Self.drawing, unseen: true), at: 0)
            }
        case .underDrawings:
            // One drawing is wide and one never comes.
            page.yours = [("a timer for the oven", "timer.wide"), ("a timer for the rice", "timer.gone"), ("a timer for the eggs", "timer.alone")].enumerated().map {
                IdeasMine(id: "yes-\($0)", words: $1.0, state: .yes, drawing: IdeasDrawing(screen: "timer.screen", alone: $1.1, says: Self.drawing.says))
            }
                + [IdeasMine(id: "mine", words: Self.mine, state: .in, unseen: true, update: true)]
        case .wanted:
            page.others.insert(IdeasOther(id: "timer", words: "can the steps have a timer", place: .in, drawing: Self.drawing, wanted: true,
                                          spot: "recipe.timer", unseen: true), at: 0)
        case .meets:
            page.others.insert(IdeasOther(id: "timer", words: "can the steps have a timer", place: .in, drawing: Self.drawing, spot: "recipe.timer"), at: 0)
            page.new = IdeasNew(id: "timer", spot: "recipe.timer", name: "the timer")
        case .wants:
            page.others = page.others.map { $0.id == Self.wantable ? $0.wanting(true, count: count(of: $0.id)) : $0 }
        case .wantedNo:
            page.others.insert(IdeasOther(id: "league", words: "a chart of who cooks the most", place: .no,
                                          answer: "No. Somebody would have to come last, and they fed you.", wanted: true, unseen: true), at: 0)
        case .wantedAnswer:
            page.others.insert(IdeasOther(id: "scale", words: "weigh things in spoons", answer: "We like it. It's after cups to grams.", wanted: true, unseen: true), at: 0)
        case .takenBack:
            page.others.insert(IdeasOther(id: "gone", words: nil, place: .building, line: "The list would sort itself by aisle.", wanted: true, count: count(of: "gone")), at: 0)
        }
        return page
    }

    /// What the first load brings, before the answer.
    var firstPage: IdeasPage {
        var first = page
        if side == .answersLate, let last = first.yours.popLast() { first.yours.append(IdeasMine(id: last.id, words: last.words)) }
        return first
    }

    /// The app's own idea, which is there with one person too.
    static let wantable = "pantry"

    /// How many others want one. The service sends it only to somebody who does.
    func count(of id: String) -> Int { crowd == .one ? 0 : crowd == .three ? 1 : 212 }

    private var others: [IdeasOther] {
        let ours = [
            IdeasOther(id: Self.wantable, words: "tell me what i can cook with what's in", canReport: false),
            IdeasOther(id: "halves", words: "halve a recipe", line: "One tap, and every amount changes.", canReport: false),
        ]
        guard crowd != .one else { return ours }
        let few = [
            IdeasOther(id: "bright", words: "keep the screen on while i'm cooking", place: .in),
            IdeasOther(id: "read", words: "read the steps out loud, my hands are always covered in flour", place: .building),
            IdeasOther(id: "grams", words: "cups to grams please", answer: "We like it. It's after the reading out loud."),
        ]
        guard crowd == .lots else { return few + ours }
        let things = ["leftover rice", "one pan", "no oven", "a toddler", "a slow cooker", "ten minutes", "no onions", "an air fryer"]
        let wants = ["something for", "remember what i did with", "plan a week around", "a shopping list for", "a photo of every step for"]
        let crowd = wants.flatMap { want in things.map { "\(want) \($0)" } }.enumerated().map { IdeasOther(id: "crowd-\($0)", words: $1) }
        return few + crowd + ours
    }
}

extension IdeasOther {
    func wanting(_ wanted: Bool, count: Int) -> IdeasOther {
        IdeasOther(id: id, words: words, place: place, answer: answer, line: line, drawing: drawing, wanted: wanted, count: count,
                   canReport: canReport, spot: spot, unseen: unseen)
    }
}
