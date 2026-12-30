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

    @Test func namesakesAreJudgedWithTheirOwnRow() {
        func list(_ first: String, _ one: Bool, _ second: String, _ two: Bool) -> [FeelKnown.Line] {
            [.init(first), control("Favorite", picked: one), .init(second), control("Favorite", picked: two)]
        }
        #expect(said(list("Milk", false, "Eggs", true), list("Eggs", true, "Milk", false)).passed, "only sorted")
        #expect(said(list("Milk", false, "Eggs", true), list("Eggs", false, "Milk", true)).findings.count == 2, "both turned, and sorted")
        #expect(said(list("Milk", false, "Eggs", true), list("Milk", true, "Eggs", true)).findings.count == 1)
        #expect(said([.init("Milk"), control("Favorite", picked: false)], list("Bread", false, "Milk", true)).findings.count == 1, "a row came in above it")
        #expect(said([.init("Shopping"), .init("Milk"), control("Favorite", picked: false)], [.init("Shopping")] + list("Bread", false, "Milk", true)).findings.count == 1, "under a title")
        #expect(said([.init("Milk"), control("Favorite", picked: false)], list("Bread", true, "Milk", false)).passed)
        #expect(said(list("Milk", true, "Eggs", false), list("Eggs", true, "Bread", false)).findings.map(\.what).filter { $0.contains("Favorite") }
            == ["\"Favorite\" said not selected before any answer came, and selected after, on a remembered Mac"], "the row that stayed, and not the one that went")
        let kitchen = [.init("Kitchen, Connecting…"), control("Alerts", "off")], studio = [.init("Studio"), control("Alerts", "on")]
        #expect(said(kitchen + studio, studio + [.init("Kitchen, Up"), control("Alerts", "off")]).passed, "a row that says more now, sorted")
        #expect(said(kitchen + studio, studio + [.init("Kitchen, Up"), control("Alerts", "on")]).findings.count == 1)
        let unclear = said([control("Alerts, Checking…", "off"), control("Alerts, Loading…", "on")], [control("Alerts, For you", "on"), control("Alerts, For the house", "off")])
        #expect(!unclear.passed && unclear.detections.isEmpty, "which is which can't be told")
    }

    @Test func aRowsWordsCanComeAfterItsControl() {
        func ticks(_ rows: [(String, Bool)]) -> [FeelKnown.Line] { rows.flatMap { [control("Done", picked: $1), .init($0)] } }
        let milk = ("Milk", false), eggs = ("Eggs", true), jam = ("Jam", false)
        for title in [[], [FeelKnown.Line("Shopping")]] {
            for sorted in [said(title + ticks([milk, eggs]), title + ticks([eggs, milk])), said(title + ticks([milk, eggs, jam]), title + ticks([eggs, milk, jam]))] {
                #expect(sorted.passed == title.isEmpty && sorted.detections.isEmpty, "only sorted; under a title it reads just as rows that turned over a footer")
            }
            #expect(said(title + ticks([milk, eggs]), title + ticks([eggs, ("Milk", true)])).findings.count == 1)
        }
    }

    @Test func aTurnIsNeverPassedWhenRowsCanBeReadTwoWays() {
        let off = control("Favorite", picked: false), on = control("Favorite", picked: true), foot = FeelKnown.Line("Shared with Sam")
        let cases: [([FeelKnown.Line], [FeelKnown.Line])] = [
            ([.init("Milk"), off, .init("Eggs"), on, foot], [.init("Milk"), on, .init("Jam"), off, .init("Eggs"), on, foot]),
            ([.init("Shopping"), off, .init("Milk"), on, .init("Eggs")], [.init("Shopping"), off, .init("Jam"), on, .init("Milk"), on, .init("Eggs")]),
            ([.init("Milk"), off, .init("Eggs"), on, .init("Jam"), off, foot], [.init("Milk"), on, .init("Jam"), off, .init("Eggs"), off, foot]),
        ]
        for (before, after) in cases {
            let result = said(before, after)
            #expect(!result.passed && result.detections.isEmpty, "it can't be told, and that is said: \(result.text)")
        }
    }

    /// Where the words and controls are on screen says which side of its control a row's words are on.
    @Test func whereARowIsTellsWhichWordsAreIts() {
        func placed(_ rows: [[FeelKnown.Line]]) -> [FeelKnown.Line] {
            rows.enumerated().flatMap { row, lines in
                lines.map { line in
                    var line = line
                    line.middle = Double(row * 44)
                    return line
                }
            }
        }
        let off = control("Favorite", picked: false), on = control("Favorite", picked: true)
        let title = [FeelKnown.Line("Shopping")], foot = [FeelKnown.Line("Shared with Sam")]
        let milk = FeelKnown.Line("Milk"), eggs = FeelKnown.Line("Eggs"), jam = FeelKnown.Line("Jam")
        #expect(said(placed([title, [off, milk], [on, eggs], [off, jam]]), placed([title, [on, eggs], [off, milk], [off, jam]])).passed, "only sorted, under a title")
        #expect(said(placed([[milk, off], [eggs, on], [jam, off], foot]), placed([[milk, on], [jam, off], [eggs, off], foot])).detections.count == 2, "two turned, over a footer")
        #expect(said(placed([[milk, off], [eggs, on], foot]), placed([[milk, on], [jam, off], [eggs, on], foot])).detections.count == 1, "one turned, and a row came in below it")
        #expect(said(placed([[milk, off], [eggs, on], foot]), placed([[milk, off], [jam, off], [eggs, on], foot])).passed, "a row came in, and nothing turned")
        // A heading or a status line between two controls is no part of the next row.
        let fruit = [[.init("Fruit")], [.init("Apple"), off], [.init("Veg")]] as [[FeelKnown.Line]]
        let carrot = FeelKnown.Line("Carrot"), beet = FeelKnown.Line("Beet")
        #expect(said(placed(fruit + [[carrot, on]]), placed(fruit + [[beet, off], [carrot, on]])).passed, "beet came in")
        #expect(said(placed(fruit + [[carrot, on]]), placed(fruit + [[beet, on], [carrot, off]])).detections.count == 1, "beet came in, and the carrots' turned")
        func at(_ line: FeelKnown.Line, _ middle: Double) -> FeelKnown.Line {
            var line = line
            line.middle = middle
            return line
        }
        func home(_ name: String, _ control: FeelKnown.Line, _ status: String, _ top: Double) -> [FeelKnown.Line] { [at(.init(name), top), at(control, top), at(.init(status), top + 20)] }
        let homes = home("Kitchen", off, "On Main Street", 0) + home("Studio", on, "In the garden", 80)
        #expect(said(homes, home("Kitchen", off, "On Main Street", 0) + home("Attic", off, "Upstairs", 80) + home("Studio", on, "In the garden", 160)).passed)
        #expect(said(homes, home("Kitchen", off, "On Main Street", 0) + home("Attic", on, "Upstairs", 80) + home("Studio", off, "In the garden", 160)).detections.count == 1)
        // A name between two cards' controls can be either's, so what turned can't be told over a footer.
        func cards(_ rows: [(String, FeelKnown.Line)]) -> [FeelKnown.Line] {
            var lines: [FeelKnown.Line] = [], top = 0.0
            for (name, control) in rows {
                lines += [at(.init(name), top), at(control, top + 30)]
                top += 80
            }
            return lines + [at(foot[0], top)]
        }
        for after in [[("Milk", off), ("Eggs", off), ("Jam", on)], [("Milk", off), ("Eggs", on), ("Jam", off)]] {
            let result = said(cards([("Checking…", off), ("Eggs", on)]), cards(after))
            #expect(!result.passed && result.detections.isEmpty, "\(result.text)")
        }
        #expect(said([control("Alerts, Kitchen", "off"), control("Alerts, Studio", "on")], [control("Alerts, Studio", "on"), control("Alerts, Kitchen", "off")]).passed, "each says its own row")
        // The footer finds one more row on the wrong side, where nothing turned.
        #expect(said(placed([[FeelKnown.Line("Oat milk"), off], [eggs, on], foot]), placed([[milk, off], [eggs, off], [jam, on], foot])).detections.contains { $0.what.contains("\"Favorite\" said selected") }, "the eggs' own turned")
    }

    @Test func aControlFarDownItsSectionStaysInIt() {
        func page(_ sections: [(String, String)]) -> [FeelKnown.Line] {
            var lines: [FeelKnown.Line] = [], top = 0.0
            func add(_ line: FeelKnown.Line, _ middle: Double) {
                var line = line
                line.middle = middle
                lines.append(line)
            }
            for (name, alerts) in sections {
                add(.init(name), top)
                add(control("Doorbell", "on"), top + 44)
                add(control("Visitors", "on"), top + 88)
                add(control("Alerts", alerts), top + 132)
                top += 188
            }
            add(.init("Alerts reach every phone in the house"), top - 18)
            return lines
        }
        let before = page([("Kitchen", "on"), ("Studio", "on")])
        #expect(!said(before, page([("Kitchen", "on"), ("Studio", "off"), ("Attic", "on")])).passed)
        #expect(said(before, page([("Kitchen", "on"), ("Studio", "on"), ("Attic", "off")])).detections.isEmpty)
        #expect(said(page([("Kitchen", "off"), ("Studio", "on")]), page([("Studio", "on"), ("Kitchen", "off")])).detections.isEmpty)
    }

    @Test func aStatusThatSwapsCardsDoesNotSwapTheirSwitches() {
        /// `beside`: how far above its switch each card's name and status are.
        func cards(_ rows: [(String, String, String)], beside: (Double, Double), foot: Bool) -> [FeelKnown.Line] {
            var lines: [FeelKnown.Line] = [], middle = 60.0
            func add(_ line: FeelKnown.Line, _ middle: Double) {
                var line = line
                line.middle = middle
                lines.append(line)
            }
            for (name, status, alerts) in rows {
                add(.init(name), middle - beside.0)
                add(.init(status), middle - beside.1)
                add(control("Alerts", alerts), middle)
                middle += 100
            }
            if foot { add(.init("Shared with Sam"), middle - 40) }
            return lines
        }
        for beside in [(44.0, 22.0), (22, 0), (60, 0)] {
            for foot in [false, true] {
                func turned(_ after: [(String, String, String)]) -> FeelResult {
                    said(cards([("Kitchen", "Online", "on"), ("Studio", "Offline", "off")], beside: beside, foot: foot), cards(after, beside: beside, foot: foot))
                }
                #expect(!turned([("Kitchen", "Offline", "off"), ("Studio", "Online", "on")]).passed, "both turned: \(beside)")
                #expect(turned([("Kitchen", "Offline", "on"), ("Studio", "Online", "off")]).detections.allSatisfy { !$0.what.contains("Alerts") }, "neither did: \(beside)")
            }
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
        #expect(said([control("Studio")], [control("Studio, Up")]).passed)
        #expect(said([control("Studio")], [control("Studio", dimmed: true)]).findings.map(\.what)
            == ["\"Studio\" could be used before any answer came, and is dimmed after, on a remembered Mac"])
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
