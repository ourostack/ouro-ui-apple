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

    @Test func nothingToJudgeIsNoPass() {
        #expect(!said([.init("Studio")], [], answered: false).passed)
        #expect(!said([], [.init("Studio")]).passed)
        #expect(!FeelKnown.check(before: [.init("Studio")], after: nil, answered: true, when: "a first launch").passed)
        let same = said([.init("Studio")], [.init("Studio")])
        #expect(same.passed && same.findings.contains { $0.note }, "answers that changed nothing may never have been held")
        #expect(said([.init("Tip: drag to reorder")], [.init("Studio")], ignoring: ["Tip: drag to reorder"]).passed)
    }
}
