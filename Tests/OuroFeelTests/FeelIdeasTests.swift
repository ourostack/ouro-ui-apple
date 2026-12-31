import OuroFeelCore
import Testing

@Suite("There's a way to send an idea")
struct FeelIdeasTests {
    private func looked(_ look: FeelIdeas.Look, _ through: String...) -> FeelResult {
        FeelIdeas.check(look, through: through, called: "Got an idea?")
    }

    @Test func onePressAwayPasses() {
        #expect(looked(.found).passed)
        #expect(looked(.found, "Settings").passed)
    }

    @Test func noneIsSaid() {
        let result = looked(.missing, "Settings")
        #expect(!result.passed)
        #expect(result.summary == "no way to send an idea was found")
        #expect(result.detections.map(\.what) == ["nothing called \"Got an idea?\" was found through \"Settings\""])
    }

    @Test func twoPressesAwayIsBuried() {
        let result = looked(.found, "Settings", "About")
        #expect(!result.passed)
        #expect(result.summary == "the way to send an idea is buried")
        #expect(result.detections.map(\.what) == ["\"Got an idea?\" is through \"Settings\", then \"About\", 2 presses from where the app opens"])
    }

    @Test func aPageNotSeenWholeIsNotAnAppWithoutOne() {
        for look in [FeelIdeas.Look.noButton("Settings"), .cannotPress("Settings"), .notAllSeen, .unreadable] {
            let result = looked(look, "Settings")
            #expect(!result.passed)
            #expect(result.detections.isEmpty)
            #expect(result.summary.hasPrefix("could not check: "))
        }
    }
}
