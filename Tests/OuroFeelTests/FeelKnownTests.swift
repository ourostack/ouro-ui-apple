import OuroFeelCore
import Testing

@Suite("An app says only what it knows")
struct FeelKnownTests {
    private func said(_ before: [FeelKnown.Line], _ after: [FeelKnown.Line], answered: Bool = true, ignoring: [String] = []) -> FeelResult {
        FeelKnown.check(before: before, after: after, answered: answered, when: "a remembered Mac", ignoring: ignoring)
    }
    private let owner = "Only the person who owns this Mac can see its screen, from their phone."

    @Test func aGuessIsNamed() {
        let result = said([.init("Studio"), .init(owner)], [.init("Studio"), .init("Control Studio", isControl: true)])
        #expect(!result.passed)
        #expect(result.findings.map(\.what) == ["\"\(owner)\" was on screen before any answer came and gone after it, on a remembered Mac"])
        #expect(!said([.init("Nothing here yet")], [.init("Milk"), .init("Eggs")]).passed, "a list that is still loading isn't empty")
        #expect(!said([.init("Set up", isControl: true)], [.init("Studio")]).passed, "a button is a claim too")
        #expect(!said([.init("Connected")], [.init("Not connected")]).passed, "the same word in another sentence says something else")
    }

    @Test func waitingAndRememberedWordsPass() {
        for words in ["Loading…", "Connecting to Studio, which can take a minute", "Still checking your Macs", "Last heard from it 5 minutes ago.", "Awake, 2 hours ago", "Connecting… Last known: awake.", "The shelf is dusting itself off…"] {
            #expect(said([.init("Studio"), .init(words)], [.init("Studio"), .init("Up")]).passed, "\(words)")
        }
        for words in ["Updated 3:14 PM", "Offline since 3:14", "Last sync 3:14"] {
            #expect(said([.init(words)], [.init("Up")]).passed, "\(words)")
        }
        for words in ["Nothing is loading", "Connecting isn't allowed on this Mac", "Connecting isn’t allowed", "Loading failed", "No Macs yet…", "Opening hours: closed", "Last heard from: never"] {
            #expect(!said([.init(words)], [.init("Up")]).passed, "\(words)")
        }
        #expect(!said([.init("Set up this Mac…", isControl: true)], [.init("Up")]).passed, "on a button, the dots promise another step")
    }

    @Test func aRowIsJudgedByItsParts() {
        let up = FeelKnown.Line("Studio, Up", isControl: true)
        #expect(said([.init("Studio, Connecting…", isControl: true)], [up]).passed)
        #expect(said([.init("Studio, Frozen, 5 minutes ago", isControl: true)], [up]).passed)
        #expect(!said([.init("Studio, Frozen", isControl: true)], [up]).passed)
        #expect(said([.init("Studio")], [up]).passed, "its name moved into its row")
        #expect(said([.init("Studio, Connecting…")], [.init("Studio, Up")]).passed, "a row with no button in it")
        #expect(!said([.init("Studio, Offline")], [.init("Studio, Up")]).passed)
    }

    @Test func anotherRowSayingTheSameHidesNoGuess() {
        let kitchen = FeelKnown.Line("Kitchen, Offline", isControl: true)
        let result = said([.init("Studio, Offline", isControl: true), kitchen], [.init("Studio, Up", isControl: true), kitchen])
        #expect(result.findings.map(\.what) == ["the button \"Studio, Offline\" was on screen before any answer came and gone after it, on a remembered Mac"])
        #expect(said([.init("Studio, Offline", isControl: true), .init("Kitchen, Up", isControl: true)],
                     [.init("Studio, Up", isControl: true), kitchen]).findings.count == 2, "two rows that swapped")
        let words = said([.init("Studio"), .init("Offline"), .init("Kitchen"), .init("Offline")], [.init("Studio"), .init("Up"), .init("Kitchen"), .init("Offline")])
        #expect(words.findings.map(\.what) == ["\"Offline\" was there 2 times before any answer came and fewer after, on a remembered Mac"])
        let further = FeelKnown.Line("Offline", onScreen: false)
        #expect(said([.init("Offline"), further, further], [.init("Up"), further, further]).findings.count == 1, "the same words further down")
        #expect(said([.init("Studio"), further], [.init("Studio"), .init("Up")]).passed, "words nobody could see are only counted")
        #expect(said([.init("Studio, Offline", isControl: true), kitchen], [.init("Studio"), kitchen]).findings.count == 1, "only its name is left")
        #expect(said([.init("Offline"), kitchen], [.init("Up"), kitchen]).findings.map(\.what) == ["\"Offline\" was on screen before any answer came and gone after it, on a remembered Mac"])
        #expect(said([.init("Studio, Offline")], [.init("Studio"), .init("Offline")]).passed, "the row's words came apart")
        #expect(said([.init("Studio, Connecting…", isControl: true), kitchen], [.init("Studio, Offline", isControl: true), kitchen]).passed)
    }

    private func control(_ words: String, _ value: String? = nil, picked: Bool? = nil, dimmed: Bool = false) -> FeelKnown.Line {
        .init(words, isControl: true, value: value, isPicked: picked, isEnabled: !dimmed)
    }

    @Test func aValueTheAnswerChangesIsNamed() {
        #expect(said([control("Notifications", "off")], [control("Notifications", "on")]).findings.map(\.what)
            == ["\"Notifications\" said off before any answer came, and on after, on a remembered Mac"])
        #expect(said([control("Notifications", "on"), .init("Connecting…")], [control("Notifications", "on")]).passed, "what was last known, and still so")
        #expect(!said([control("Notifications", "off"), .init("Connecting…")], [control("Notifications", "on")]).passed, "a loading line elsewhere doesn't make off true")
        #expect(!said([control("Notifications, Checking…", "off")], [control("Notifications, For 3 people", "on")]).passed, "the rest of its words changed too")
        #expect(said([control("Volume", "Loading…")], [control("Volume", "50%")]).passed)
        #expect(said([control("Notifications", "off")], [control("Notifications", "on")], ignoring: ["Notifications"]).passed)
        #expect(!said([.init("Alerts"), control("Alerts", "off")], [.init("Alerts"), control("Alerts", "on")]).passed, "under a heading with its name")
        let rows = said([control("Alerts", "off"), control("Alerts", "on")], [control("Alerts", "off"), control("Alerts", "off")])
        #expect(rows.findings.map(\.what) == ["\"Alerts\" said on before any answer came, and off after, on a remembered Mac"], "two with one name")
    }

    @Test func aPickTheAnswerMovesIsNamed() {
        let off = control("Off", picked: true), on = control("On", picked: false)
        #expect(said([off, on], [control("Off", picked: false), control("On", picked: true)]).findings.map(\.what)
            == ["\"Off\" said selected before any answer came, and not selected after, with \"On\" selected instead, on a remembered Mac"], "one change, said once")
        #expect(said([control("Favorite", picked: false)], [control("Favorite", picked: true)]).findings.map(\.what)
            == ["\"Favorite\" said not selected before any answer came, and selected after, on a remembered Mac"])
        #expect(said([off, on, control("Favorite", picked: false)], [control("Off", picked: false), control("On", picked: true), control("Favorite", picked: true)]).findings.count == 3, "whose pick is whose can't be read, so each is said")
        #expect(said([control("Studio", "Offline", picked: true)], [control("Studio", picked: false)]).findings.map(\.what)
            == ["\"Studio\" said Offline, selected before any answer came, and not selected after, on a remembered Mac"])
        #expect(said([control("Studio", "Offline", picked: false)], [control("Studio", picked: false)]).findings.map(\.what)
            == ["\"Studio\" said Offline before any answer came, and nothing after, on a remembered Mac"])
        let gains = said([off, control("On", "Offline", picked: false)], [control("Off", picked: false), control("On", "Up", picked: true)])
        #expect(gains.findings.count == 2, "what the new pick says changed too")
        #expect(said([control("Inbox", picked: true)], [control("Inbox", "3 items", picked: true)]).passed, "a badge, on a tab still picked")
        #expect(said([control("Inbox", "3 new", picked: true)], [control("Inbox", picked: true)]).passed, "a badge that went")
        #expect(said([control("Inbox", "3 new", picked: true)], [control("Inbox", "0 new", picked: true)]).passed, "a badge that ran out")
        let badge = said([off, control("Inbox", "1", picked: false)], [control("Off", picked: false), control("Inbox", picked: true)])
        #expect(badge.findings.count == 1, "iOS doesn't say a badge of 1 once its tab is picked")
        #expect(!said([control("Studio", "Offline", picked: true)], [control("Studio", "3 new", picked: true)]).passed)
        #expect(said([control("Inbox", "Tab 1 of 2", picked: false)], [control("Inbox", "Tab 1 of 3", picked: false)]).passed, "another tab came")
        #expect(!said([control("Reader", "Page 1 of 12")], [control("Reader", "Page 8 of 12")]).passed, "the wrong page")
        #expect(!said([control("Inbox", "0 new", picked: true)], [control("Inbox", "3 new", picked: true)]).passed, "none, before it could know")
        #expect(!said([control("Setup", "Step 1 of 4")], [control("Setup", "Step 3 of 4")]).passed)
    }

    @Test func aValueThatWaitsOrCarriesItsTimePasses() {
        for (was, now) in [("Loading", "Up"), ("Kitchen, Connecting…", "Kitchen, Up"), ("Waking up…", "Awake"), ("Offline, 5 minutes ago", "Up")] {
            #expect(said([control("Mac", was)], [control("Mac", now)]).passed, "\(was)")
        }
        #expect(!said([control("Mac", "No Macs yet…")], [control("Mac", "Studio")]).passed)
        #expect(!said([control("Balance", "$1,000")], [control("Balance", "$1,000,000")]).passed)
        #expect(!said([control("Score", "1, 0")], [control("Score", "0, 1")]).passed)
        #expect(said([control("Mac", "Kitchen")], [control("Mac", "Kitchen, Up")]).passed, "it only says more")
        #expect(!said([control("Mac", "Kitchen, Offline")], [control("Mac", "Kitchen, Up")]).passed)
        #expect(said([control("Notifications, last checked 5 minutes ago", "off")], [control("Notifications, last checked now", "on")]).passed)
        #expect(!said([control("Notifications, Last checked: never", "off")], [control("Notifications, Last checked: never", "on")]).passed)
    }

    @Test func aNameThatMoreOrFewerControlsShareHidesNoChange() {
        let off = control("Alerts", "off"), on = control("Alerts", "on")
        #expect(said([off], [on, on]).findings.map(\.what) == ["\"Alerts\" said off before any answer came, and on after, on a remembered Mac"])
        for after in [[off, on], [on, off]] {
            let either = said([off], after)
            #expect(!either.passed && either.detections.isEmpty, "a new one came, or this one turned: \(either.text)")
        }
        #expect(said([off], [off, off]).passed)
        #expect(!said([off, off], [on]).passed)
        #expect(said([off, control("Alerts", "Loading…")], [on, on, on]).findings.count == 1, "whichever it became, off was taken back")
        let sorted = said([.init("X"), .init("Y"), off, off], [.init("Y"), .init("X"), on, on])
        #expect(sorted.findings.count == 2 && sorted.detections.count == 2, "both, whichever became which")
        #expect(!said([control("Alerts, For you", "off")], [control("Alerts, For 3 people", "on"), control("Alerts, For the house", "on")]).passed)
    }

    /// The words that stayed say which is which, for as long as they stay in their order.
    @Test func namesakesAreJudgedWhereTheyWere() {
        func list(_ rows: (String, Bool)...) -> [FeelKnown.Line] { rows.flatMap { [.init($0), control("Favorite", picked: $1)] } }
        #expect(said(list(("Milk", false), ("Eggs", true)), list(("Milk", true), ("Eggs", true))).detections.count == 1)
        #expect(said(list(("Milk", false), ("Eggs", true)), list(("Milk", true), ("Eggs", false))).detections.count == 2)
        #expect(said(list(("Milk", false)), list(("Bread", false), ("Milk", true))).detections.count == 1, "a row came in above it")
        #expect(said([.init("Shopping")] + list(("Milk", false)), [.init("Shopping")] + list(("Bread", false), ("Milk", true))).detections.count == 1, "under a title")
        #expect(said(list(("Milk", false)), list(("Bread", true), ("Milk", false))).passed)
        #expect(said(list(("Milk", false), ("Eggs", false)), list(("Eggs", false), ("Jam", false), ("Milk", false))).passed, "sorted, and all the same")
        let after = [control("Done", picked: false), .init("Milk"), control("Done", picked: true), .init("Eggs")] as [FeelKnown.Line]
        #expect(said(after, [control("Done", picked: true)] + after.dropFirst()).detections.count == 1, "a row's words can come after its control")
        #expect(said(after, after + [control("Done", picked: false), .init("Jam")]).passed)
        let kitchen = [.init("Kitchen, Connecting…"), control("Alerts", "off")], studio = [.init("Studio"), control("Alerts", "on")]
        #expect(said(kitchen + studio, [.init("Kitchen, Up"), control("Alerts", "off")] + studio).passed, "a row that says more now")
        #expect(said(kitchen + studio, [.init("Kitchen, Up"), control("Alerts", "on")] + studio).detections.count == 1)
    }

    /// Neither a pass nor a turn: a person looks at the pictures.
    @Test func whichIsWhichIsNeverGuessed() {
        let off = control("Favorite", picked: false), on = control("Favorite", picked: true), foot = FeelKnown.Line("Shared with Sam")
        let milk = FeelKnown.Line("Milk"), eggs = FeelKnown.Line("Eggs"), jam = FeelKnown.Line("Jam"), title = FeelKnown.Line("Shopping")
        let ann = FeelKnown.Line("Ann"), ben = FeelKnown.Line("Ben"), cleo = FeelKnown.Line("Cleo")
        let cases: [(String, [FeelKnown.Line], [FeelKnown.Line])] = [
            ("sorted", [milk, off, eggs, on], [eggs, on, milk, off]),
            ("sorted, and both turned", [milk, off, eggs, on], [eggs, off, milk, on]),
            ("sorted, with the words after", [title, off, milk, on, eggs], [title, on, eggs, off, milk]),
            ("one turned, and a row came in below it", [milk, off, eggs, on, foot], [milk, on, jam, off, eggs, on, foot]),
            ("a row came in, with the words after", [title, off, milk, on, eggs], [title, off, jam, on, milk, on, eggs]),
            ("two turned, and the rows were sorted", [milk, off, eggs, on, jam, off, foot], [milk, on, jam, off, eggs, off, foot]),
            ("a card came in, and the one above it turned", [ann, .init("5 minutes ago"), off, ben, .init("2 hours ago"), on],
             [ann, .init("6 minutes ago"), on, cleo, .init("9 minutes ago"), off, ben, .init("3 hours ago"), on]),
            ("a card came in, and nothing turned", [ann, .init("5 minutes ago"), off, ben, .init("2 hours ago"), on],
             [ann, .init("6 minutes ago"), off, cleo, .init("9 minutes ago"), on, ben, .init("3 hours ago"), on]),
            ("no words at all", [off, on], [on, off]),
            ("a status went from one card to the other", [ann, .init("Online"), on, ben, off], [ann, off, ben, .init("Online"), on]),
        ]
        // A tab bar or a sidebar stays where it is and decides nothing.
        for bar in [[], [FeelKnown.Line("Library"), control("Home", picked: true), control("Search", picked: false)]] {
            for (name, before, after) in cases {
                for (before, after) in [(before + bar, after + bar), (bar + before, bar + after)] {
                    let result = said(before, after)
                    #expect(!result.passed && result.detections.isEmpty, "\(name): \(result.text)")
                }
            }
        }
        let gone = said([milk, on, eggs, off], [eggs, on, .init("Bread"), off])
        #expect(!gone.passed && gone.detections.allSatisfy { !$0.what.contains("Favorite") }, "a row went and another came")
        let unclear = said([control("Alerts, Checking…", "off"), control("Alerts, Loading…", "on")], [control("Alerts, For you", "on"), control("Alerts, For the house", "off")])
        #expect(!unclear.passed && unclear.detections.isEmpty)
    }

    /// The row that went can have taken its control along, so what the new row's says isn't a change.
    @Test func aRowThatCameWhileAnotherWentIsNoChange() {
        let off = control("Favorite", picked: false), on = control("Favorite", picked: true)
        let title = FeelKnown.Line("Shopping"), milk = FeelKnown.Line("Milk"), eggs = FeelKnown.Line("Eggs"), jam = FeelKnown.Line("Jam")
        for (before, after, both) in [([title, milk, off, eggs, off], [title, jam, on, milk, off], [title, jam, on, milk, on]),
                                      ([title, off, milk, off, eggs], [title, on, jam, off, milk], [title, on, jam, on, milk])] {
            let result = said(before, after)
            #expect(!result.passed && result.detections.allSatisfy { !$0.what.contains("Favorite") }, "\(result.text)")
            #expect(result.detections.contains { $0.what.contains("Eggs") })
            #expect(said(before, both).detections.filter { $0.what.contains("Favorite") }.count == 1, "one of them stayed, and turned")
        }
    }

    /// A name can start with a number, and is no count of the other.
    @Test func aRowWhoseNameStartsWithANumberIsARow() {
        let off = control("Favorite", picked: false), on = control("Favorite", picked: true)
        let title = FeelKnown.Line("Shopping"), milk = FeelKnown.Line("Milk"), lemons = FeelKnown.Line("2 lemons")
        for went in ["6 eggs", "Eggs"].map({ FeelKnown.Line($0) }) {
            for (before, after, both) in [([title, milk, off, went, off], [title, lemons, on, milk, off], [title, lemons, on, milk, on]),
                                          ([title, off, milk, off, went], [title, on, lemons, off, milk], [title, on, lemons, on, milk])] {
                let result = said(before, after)
                #expect(!result.passed && result.detections.allSatisfy { !$0.what.contains("Favorite") }, "\(result.text)")
                #expect(said(before, both).detections.filter { $0.what.contains("Favorite") }.count == 1, "one of them stayed, and turned")
            }
        }
    }

    /// The only control of its name went with its row, and a row that came somewhere else brought one.
    @Test func theOnlyOneOfItsNameCanBeAnotherRows() {
        let off = control("Favorite", picked: false), on = control("Favorite", picked: true)
        let title = FeelKnown.Line("Shopping"), rest = [FeelKnown.Line("Recipes"), .init("Soup")]
        let result = said([title, .init("Milk"), off] + rest, [title] + rest + [.init("Jam"), on])
        #expect(!result.passed && result.detections.allSatisfy { !$0.what.contains("Favorite") }, "\(result.text)")
        #expect(said([title, off] + rest, [title] + rest + [on]).detections.count == 1, "no row went, so it is the same one")
    }

    @Test func aStatusThatSwapsCardsDoesNotSwapTheirSwitches() {
        func cards(_ rows: (String, String, String)...) -> [FeelKnown.Line] { rows.flatMap { [.init($0), .init($1), control("Alerts", $2)] } }
        let before = cards(("Kitchen", "Online", "on"), ("Studio", "Offline", "off"))
        for after in [cards(("Kitchen", "Offline", "off"), ("Studio", "Online", "on")), cards(("Studio", "Online", "on"), ("Kitchen", "Offline", "off")),
                      cards(("Kitchen", "Offline", "on"), ("Studio", "Online", "off")), cards(("Studio", "Online", "off"), ("Kitchen", "Offline", "on"))] {
            let result = said(before, after)
            #expect(!result.passed && result.detections.isEmpty, "\(result.text)")
        }
        let own = said([.init("Kitchen"), control("Alerts, Online", "on"), .init("Studio"), control("Alerts, Offline", "off")],
                       [.init("Kitchen"), control("Alerts, Offline", "off"), .init("Studio"), control("Alerts, Online", "on")])
        #expect(!own.passed, "the status is in the switch's own words")
    }

    @Test func aControlTheAnswerTakesAwayIsNamed() {
        let alerts = control("Alerts", "off")
        #expect(said([alerts], [.init("Alerts"), .init("Managed by your school")]).findings.map(\.what)
            == ["\"Alerts\" could be used before any answer came, and only its name is left after, on a remembered Mac"])
        #expect(said([.init("Kitchen"), alerts, .init("Studio"), alerts], [.init("Kitchen"), alerts, .init("Studio"), .init("Alerts")]).findings.count == 1, "another row still has its own")
        let words = [FeelKnown.Line("Alerts"), .init("Managed by your school")], studio = [FeelKnown.Line("Studio"), alerts], garage = [FeelKnown.Line("Garage"), alerts]
        let kitchen = [FeelKnown.Line("Kitchen")], had: [FeelKnown.Line] = kitchen + [alerts], lost: [FeelKnown.Line] = kitchen + words
        let cases: [([FeelKnown.Line], [FeelKnown.Line])] = [(had, lost + studio), (had + studio, lost + studio + garage)]
        for (before, after) in cases {
            let hidden = said(before, after)
            #expect(!hidden.passed && hidden.findings.contains { $0.what.contains("Alerts") }, "another row brought one: \(hidden.text)")
        }
        #expect(said([.init("Kitchen"), alerts], [.init("Kitchen"), alerts] + studio).passed, "a row came, and nothing went")
        #expect(said([alerts, .init("Kitchen")], [.init("Kitchen"), alerts]).passed, "it only moved")
        #expect(said([control("Studio")], [control("Studio, Up")]).passed)
        #expect(said([control("Studio")], [control("Studio", dimmed: true)]).findings.map(\.what)
            == ["\"Studio\" could be used before any answer came, and is dimmed after, on a remembered Mac"])
    }

    /// The words that came are a heading or the page's title, and the control is where it was.
    @Test func aHeadingWithAControlsNameTakesNothingAway() {
        let title = FeelKnown.Line("Notifications"), kitchen = FeelKnown.Line("Kitchen")
        let off = control("Notifications", "off"), on = control("Notifications", "on")
        #expect(said([kitchen, on], [title, kitchen, on]).passed)
        #expect(said([kitchen, off], [title, kitchen, on]).detections.count == 1)
        #expect(said([on], [title, on]).passed)
        let heard = [kitchen, FeelKnown.Line("Last heard 5 minutes ago")], hears = [kitchen, FeelKnown.Line("Last heard just now")]
        for (before, after) in [([FeelKnown.Line("Connecting…")], [title, .init("Choose what you hear about")]), (heard, [title] + hears)] {
            #expect(said(before + [on], after + [on]).passed, "nothing that stayed is beside it")
            #expect(said(before + [off], after + [on]).detections.count == 1)
        }
        let inbox = control("Inbox", picked: true), sent = control("Sent", picked: false)
        let nowInbox = control("Inbox", picked: false), nowSent = control("Sent", picked: true)
        #expect(said([inbox, sent], [inbox, sent, .init("Inbox")]).passed)
        #expect(said([.init("Edit"), inbox, sent], [.init("Edit"), .init("Inbox"), .init("From Ann"), inbox, sent]).passed, "with the tabs at the foot")
        for after in [[nowInbox, nowSent, .init("Sent")], [.init("Sent"), .init("From Ann"), nowInbox, nowSent]] {
            #expect(said([inbox, sent], after).findings.map(\.what)
                == ["\"Inbox\" said selected before any answer came, and not selected after, with \"Sent\" selected instead, on a remembered Mac"])
        }
    }

    /// A control that went, or a row, accounts for one change and no more.
    @Test func whatWentExcusesOneChangeOnly() {
        func row(_ name: String, _ value: String) -> [FeelKnown.Line] { [.init(name), control("Alerts", value)] }
        let managed: [FeelKnown.Line] = [.init("Kitchen"), .init("Alerts"), .init("Managed by your school")]
        let before: [FeelKnown.Line] = row("Kitchen", "off") + row("Studio", "off") + row("Den", "off")
        let one = said(before, managed + row("Studio", "on") + row("Den", "on"))
        #expect(one.detections.filter { $0.what.contains("said off") }.count == 2, "\(one.text)")
        let another = said(before, managed + row("Studio", "on") + row("Den", "on") + row("Garage", "off"))
        #expect(another.detections.count == 1 && another.findings.count > 1, "Den's or Garage's, for the last two: \(another.text)")
        let off = control("Favorite", picked: false), on = control("Favorite", picked: true)
        let list: [FeelKnown.Line] = [.init("Shopping"), .init("Milk"), off, .init("Eggs"), off, .init("Ham"), off]
        let both = said(list, [.init("Shopping"), .init("Tea"), on, .init("Jam"), on, .init("Ham"), off, .init("Milk"), .init("Favorite")])
        #expect(!both.passed && both.detections.allSatisfy { !$0.what.contains("Favorite") }, "a row went and a control did: \(both.text)")
    }

    @Test func aCountThatChangedOnASortedPageHidesNothing() {
        let off = control("Notifications", "off"), on = control("Notifications", "on"), milk = FeelKnown.Line("Milk"), eggs = FeelKnown.Line("Eggs")
        for words in [("3 items", "4 items"), ("Offline", "Online")] {
            let alone = said([off, milk, eggs, .init(words.0)], [on, eggs, milk, .init(words.1)])
            #expect(alone.detections.filter { $0.what.contains("Notifications") }.map(\.what)
                == ["\"Notifications\" said off before any answer came, and on after, on a remembered Mac"])
        }
        let rows = said([.init("3 items"), milk, off, eggs, off], [.init("4 items"), eggs, on, milk, on])
        #expect(rows.detections.filter { $0.what.contains("Notifications") }.count == 2)
    }

    @Test func aSpinnerInAControlWhoseNameSoundsLikeWaiting() {
        for name in ["Checking", "Updating apps"] {
            for words in ["In progress, \(name)", "\(name), In progress", name] {
                let spinning = FeelKnown.words(words, holdingSpinner: "In progress")
                #expect(said([control(spinning, dimmed: true), .init("Studio")], [control(name), .init("Studio")]).passed, "\(words)")
                #expect(said([control(spinning, "off"), .init("Studio")], [control(name, "on"), .init("Studio")]).detections.count == 1, "\(words)")
            }
        }
    }

    @Test func aNameThatSoundsLikeWaitingIsNoSpinner() {
        #expect(!FeelKnown.isSign("Checking", inside: "Checking") && !FeelKnown.isSign("Finding Nemo", inside: "Finding Nemo, 3 new"))
        #expect(FeelKnown.isSign("Checking…", inside: "Kitchen"))
        let picks = [control("Checking", picked: true), control("Savings", picked: false)], after = [control("Checking", picked: false), control("Savings", picked: true)]
        #expect(said(picks, after).findings.map(\.what)
            == ["\"Checking\" said selected before any answer came, and not selected after, with \"Savings\" selected instead, on a remembered Mac"])
        #expect(said(picks, after, ignoring: ["Checking", "Savings"]).passed)
    }

    @Test func aDimmedButtonHasToSayWhy() {
        let dimmed = control("Wake it up", dimmed: true), works = control("Wake it up")
        #expect(said([.init("Studio"), dimmed], [.init("Studio"), works]).findings.map(\.what)
            == ["\"Wake it up\" was dimmed before any answer came and works after it, with nothing on screen saying the app was still finding out, on a remembered Mac"])
        #expect(said([.init("Connecting…"), dimmed], [.init("Up"), works]).passed)
        #expect(!said([.init("Connecting…", onScreen: false), dimmed], [.init("Up"), works]).passed, "nobody could see that it was connecting")
        #expect(said([dimmed, .init("Loading…")], [dimmed, .init("Up")]).passed, "still dimmed")
        #expect(!said([.init("Looking forward to Saturday"), dimmed], [.init("Up"), works]).passed, "words about something else")
        #expect(!said([.init("Checking your spelling"), dimmed], [.init("Checking your spelling"), works]).passed, "it still stands, so it was about something else")
        #expect(said([.init("Loading…"), dimmed], [.init("Studio, Loading…"), works]).passed, "a row loads now, and the page doesn't")
        #expect(said([.init("Checking your spelling"), dimmed], [.init("Checking your spelling"), works]).detections.first?.what.contains("\"Checking your spelling\" was on screen all along") == true)
        for after in [[FeelKnown.Line("Studio"), .init("Loading…"), works], [.init("Studio"), .init("Loading…"), .init("Kitchen"), .init("Loading…"), works]] {
            let replaced = said([.init("Loading…"), dimmed], after)
            #expect(!replaced.passed && replaced.detections.isEmpty, "another line may have taken its place: \(replaced.text)")
        }
        #expect(!said([.init("Updating 3 of 10 apps"), dimmed], [.init("Updating 7 of 10 apps"), works]).passed, "it is still updating")
        #expect(!said([.init("Loading…"), dimmed], [.init("Still loading…"), works]).passed)
        #expect(said([.init("Loading…"), .init("Kitchen, Updating 3 of 10 apps"), dimmed], [.init("Kitchen, Updating 7 of 10 apps"), works]).passed, "the page's own line went")
        for words in ["In progress, Wake it up", "Wake it up, In progress", "Wake it up"] {
            let spins = control(FeelKnown.words(words, holdingSpinner: "In progress"), dimmed: true)
            #expect(said([spins, .init("Studio")], [works, .init("Studio"), .init("Loading…")]).passed, "the spinner inside it says it, whatever else loads: \(words)")
        }
        #expect(said([control(FeelKnown.words("Kitchen, In progress", holdingSpinner: "In progress"))], [control("Kitchen, Up")]).passed)
        for (value, own) in [("1", ""), ("3 new, 1", "3 new"), ("1, 3 new", "3 new"), ("1, 1", "1"), ("12 new", "12 new"), ("1,000", "1,000")] {
            #expect(FeelKnown.value(value, holdingSpinnersSetTo: ["1"]) == own, "iOS gives a button its spinner's value: \(value)")
        }
        #expect(FeelKnown.value("3 new, 1, 1", holdingSpinnersSetTo: ["1", "1"]) == "3 new")
        #expect(FeelKnown.value("1", holdingSpinnersSetTo: []) == "1")
        for (value, own) in [("0, 1", "0"), ("1, 1", "1"), ("1", "1"), ("0", "0")] {
            #expect(FeelKnown.value(value, holdingSpinnersSetTo: ["1"], hasOwn: true) == own, "a switch is always on or off: \(value)")
        }
        #expect(!said([control("Order 12, In progress", dimmed: true)], [control("Order 12, In progress")]).passed, "an order's state is no spinner")
        #expect(!said([control("Order 12, In progress")], [control("Order 12, Shipped")]).passed)
        #expect(said([control("Studio", "Connecting…"), dimmed], [control("Studio", "Up"), works]).passed, "another control's value says it")
        #expect(said([control("Wake it up", "Loading", dimmed: true)], [control("Wake it up", "Ready")]).passed, "its own value says it")
        #expect(!said([control("Inbox", dimmed: true)], [control("Inbox", "3 new")]).passed, "what it says after doesn't say why it was dimmed")
    }

    @Test func nothingToJudgeIsNoPass() {
        #expect(!said([.init("Studio")], [], answered: false).passed)
        #expect(!said([], [.init("Studio")]).passed)
        #expect(!FeelKnown.check(before: [.init("Studio")], after: nil, answered: true, when: "a first launch").passed)
        let same = said([.init("Studio")], [.init("Studio")])
        #expect(same.passed && same.findings.contains { $0.note }, "answers that changed nothing may never have been held")
        #expect(said([.init("Tip: drag to reorder")], [.init("Studio")], ignoring: ["Tip: drag to reorder"]).passed)
    }
}
