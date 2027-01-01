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

    @Test func aBoxThatMayGoOnHoldsMoreAndOneThatFitsDoesNot() {
        func holds(_ height: CGFloat, _ rows: [(y: CGFloat, height: CGFloat)]) -> Bool {
            let box = CGRect(x: 0, y: 100, width: 400, height: height)
            let frames = rows.map { CGRect(x: 0, y: 100 + $0.y, width: 400, height: $0.height) }
            return FeelIdeas.holdsMore(box, showing: frames + [box], items: frames)
        }
        #expect(holds(80, [(0, 44), (44, 44)]))
        #expect(holds(88, [(0, 44), (44, 44)]))
        #expect(holds(200, [(0, 44), (52, 44), (104, 44), (156, 44)]))
        #expect(holds(206, [(0, 44), (52, 44), (104, 44), (156, 44)]))
        #expect(!holds(44, [(0, 44), (0, 44)]))
        #expect(!holds(80, [(0, 20)]))
        #expect(!holds(300, [(0, 44), (44, 44)]))

        // Tall rows with their words at the top.
        let tall = CGRect(x: 0, y: 0, width: 400, height: 240), rows = [0, 120].map { CGRect(x: 0, y: $0, width: 400, height: 120) }
        #expect(FeelIdeas.holdsMore(tall, showing: rows, items: rows.map { CGRect(x: 0, y: $0.minY, width: 90, height: 20) }))
        #expect(FeelIdeas.holdsMore(tall, showing: rows.map { CGRect(x: 0, y: $0.minY, width: 90, height: 20) }, items: rows.map { CGRect(x: 0, y: $0.minY, width: 90, height: 20) }))
        // Three pictures with names under them, and two rows of a name and its value.
        let low = CGRect(x: 0, y: 0, width: 400, height: 80)
        func across(_ y: CGFloat, _ height: CGFloat) -> [CGRect] { [20, 120, 220].map { CGRect(x: $0, y: y, width: 44, height: height) } }
        let pictures = across(4, 44) + across(56, 18), values = across(4, 36) + across(44, 36)
        #expect(!FeelIdeas.holdsMore(low, showing: pictures, items: pictures))
        let icons = across(8, 60) + across(76, 18)
        #expect(!FeelIdeas.holdsMore(CGRect(x: 0, y: 0, width: 400, height: 112), showing: icons, items: icons))
        #expect(FeelIdeas.holdsMore(low, showing: values, items: values))
    }

    @Test func aBoxLikeTheOneThatLeftIsNotTheSameBox() {
        let box = CGRect(x: 0, y: 300, width: 400, height: 220), twin = CGRect(x: 0, y: 340, width: 400, height: 220)
        #expect(!FeelIdeas.lost([box], among: [box.offsetBy(dx: 0, dy: -150), twin], up: 150))
        #expect(FeelIdeas.lost([box], among: [twin], up: 460))
        #expect(FeelIdeas.lost([box], among: [box], up: nil))
        #expect(!FeelIdeas.lost([], among: [twin], up: nil))
    }
}
