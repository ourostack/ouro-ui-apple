import CoreGraphics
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

    @Test func aDragStartsWhereNothingElseTakesIt() {
        let page = CGRect(x: 0, y: 100, width: 400, height: 600)
        #expect(FeelIdeas.dragStart(in: page, taken: []) == 548)
        let wheel = CGRect(x: 0, y: 450, width: 400, height: 220)
        let start = FeelIdeas.dragStart(in: page, taken: [wheel])
        #expect(start.map { $0 < wheel.minY && $0 > page.minY + 100 } == true)
        #expect(FeelIdeas.dragStart(in: page, taken: [page]) == nil)
    }

    @Test func aSheetThatGrewIsTheSamePageAndABoxInsideItIsNot() {
        let half = CGRect(x: 8, y: 450, width: 384, height: 410), whole = CGRect(x: 0, y: 60, width: 400, height: 812)
        let box = CGRect(x: 0, y: 600, width: 400, height: 120)
        #expect(FeelIdeas.page(half, among: [whole, box]) == whole)
        #expect(FeelIdeas.page(half, among: [box]) == nil)
        #expect(!FeelIdeas.isSame(half, whole))
    }

    @Test func aBoxWithARowPastItsFootHoldsMoreAndOneThatFitsDoesNot() {
        func row(_ y: CGFloat) -> CGRect { CGRect(x: 0, y: y, width: 400, height: 44) }
        let small = CGRect(x: 0, y: 100, width: 400, height: 80), tall = CGRect(x: 0, y: 100, width: 400, height: 176)
        #expect(FeelIdeas.holdsMore(small, showing: [row(100), row(144)]))
        #expect(!FeelIdeas.holdsMore(small, showing: [row(100), small]))
        #expect(FeelIdeas.holdsMore(tall, showing: [row(100), row(144), row(188), row(232)]))
        #expect(!FeelIdeas.holdsMore(tall, showing: [row(100), row(144), tall]))
    }
}
