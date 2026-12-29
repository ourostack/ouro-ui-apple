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

    private func control(_ words: String, _ value: String? = nil, dimmed: Bool = false) -> FeelKnown.Line {
        .init(words, isControl: true, value: value, isEnabled: !dimmed)
    }

    @Test func aValueTheAnswerChangesIsNamed() {
        #expect(said([control("Notifications", "off")], [control("Notifications", "on")]).findings.map(\.what)
            == ["\"Notifications\" said off before any answer came, and on after, on a remembered Mac"])
        #expect(said([control("Notifications", "on"), .init("Connecting…")], [control("Notifications", "on")]).passed, "what was last known, and still so")
        #expect(!said([control("Notifications", "off"), .init("Connecting…")], [control("Notifications", "on")]).passed, "a loading line elsewhere doesn't make off true")
        #expect(!said([control("Notifications, Checking…", "off")], [control("Notifications, For 3 people", "on")]).passed, "the rest of its words changed too")
        #expect(said([control("Volume", "Loading…")], [control("Volume", "50%")]).passed)
        #expect(said([control("Notifications", "off")], [control("Notifications", "on")], ignoring: ["Notifications"]).passed)
        let choices = said([control("Off", "selected"), control("On", "not selected")], [control("Off", "not selected"), control("On", "selected")])
        #expect(choices.findings.map(\.what) == ["\"Off\" said selected before any answer came, and not selected after, on a remembered Mac"], "one change, said once")
        #expect(said([control("Inbox", "selected")], [control("Inbox", "3 items")]).passed, "a badge, on a tab still picked")
        #expect(!said([.init("Alerts"), control("Alerts", "off")], [.init("Alerts"), control("Alerts", "on")]).passed, "under a heading with its name")
        let rows = said([control("Alerts", "off"), control("Alerts", "on")], [control("Alerts", "off"), control("Alerts", "off")])
        #expect(rows.findings.map(\.what) == ["\"Alerts\" said on before any answer came, and off after, on a remembered Mac"], "two with one name")
    }

    @Test func aDimmedButtonHasToSayWhy() {
        let dimmed = control("Wake it up", dimmed: true), works = control("Wake it up")
        #expect(said([.init("Studio"), dimmed], [.init("Studio"), works]).findings.map(\.what)
            == ["\"Wake it up\" was dimmed before any answer came and works after it, with nothing on screen saying the app was still finding out, on a remembered Mac"])
        #expect(said([.init("Connecting…"), dimmed], [.init("Up"), works]).passed)
        #expect(!said([.init("Connecting…", onScreen: false), dimmed], [.init("Up"), works]).passed, "nobody could see that it was connecting")
        #expect(said([dimmed, .init("Loading…")], [dimmed, .init("Up")]).passed, "still dimmed")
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
