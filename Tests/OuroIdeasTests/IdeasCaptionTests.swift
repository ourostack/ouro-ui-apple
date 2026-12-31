import Foundation
import Testing
@testable import OuroIdeas

/// When "Your idea" and "New: …" go: after somebody has read them and left, and never before (#954).
@MainActor @Suite struct IdeasCaptionTests {
    static let brick = IdeasMine(id: "brick", words: "put a brick on the wheel", state: .in, spot: "wheel.brick", unseen: true)
    static let gold = IdeasNew(id: "gold", spot: "wheel.gold", name: "the gold one")

    private func board(_ page: IdeasPage) async -> (ideas: Ideas, service: Service) {
        let service = Service(page)
        let ideas = Ideas(words: IdeasWords(app: "Poopalz", questions: ["what bugs you?"], readBy: []), store: service.store) { _ in }
        ideas.captionTimes = (.milliseconds(20), .milliseconds(60))
        await ideas.refresh()
        return (ideas, service)
    }

    private func wait() async { try? await Task.sleep(for: .milliseconds(400)) }

    @Test func aFrameNobodyHasSeenYetStaysUp() async {
        let (ideas, _) = await board(IdeasPage(yours: [Self.brick]))
        await ideas.show("brick")
        // A tab that isn't in front puts it up and takes it away in one go.
        let copy = UUID()
        ideas.caption(.landing(visit: ideas.visit), copy, isOnScreen: true)
        ideas.caption(.landing(visit: ideas.visit), copy, isOnScreen: false)
        await wait()
        #expect(ideas.landing?.id == "brick")
        ideas.caption(.landing(visit: ideas.visit), copy, isOnScreen: true)
        await wait()
        #expect(ideas.landing?.id == "brick")
        ideas.caption(.landing(visit: ideas.visit), copy, isOnScreen: false)
        await wait()
        #expect(ideas.landing == nil)
    }

    @Test func foldingKeepsTheFrameUp() async {
        let (ideas, _) = await board(IdeasPage(yours: [Self.brick]))
        await ideas.show("brick")
        let caption = Ideas.Caption.landing(visit: ideas.visit), shut = UUID(), open = UUID()
        ideas.caption(caption, shut, isOnScreen: true)
        await wait()
        ideas.caption(caption, open, isOnScreen: true)
        ideas.caption(caption, shut, isOnScreen: false)
        await wait()
        #expect(ideas.landing?.id == "brick")
        // The old one can go first too.
        ideas.caption(caption, open, isOnScreen: false)
        ideas.caption(caption, shut, isOnScreen: true)
        await wait()
        #expect(ideas.landing?.id == "brick")
        ideas.caption(caption, shut, isOnScreen: false)
        await wait()
        #expect(ideas.landing == nil)
    }

    @Test func leavingOneVisitNeverTakesDownTheNext() async {
        let (ideas, _) = await board(IdeasPage(yours: [Self.brick]))
        await ideas.show("brick")
        let first = Ideas.Caption.landing(visit: ideas.visit), copy = UUID()
        ideas.caption(first, copy, isOnScreen: true)
        await wait()
        ideas.caption(first, copy, isOnScreen: false)
        await ideas.show("brick")
        await wait()
        #expect(ideas.landing?.id == "brick")
    }

    @Test func theDrawingColoursInOncePerVisit() async {
        let (ideas, _) = await board(IdeasPage(yours: [Self.brick]))
        await ideas.show("brick")
        #expect(!ideas.hasColouredIn)
        ideas.colouredIn(on: ideas.visit)
        #expect(ideas.hasColouredIn)
        await ideas.show("brick")
        #expect(!ideas.hasColouredIn)
    }

    @Test func aNewThingIsMetOnlyOnceSomebodyHasReadItsLine() async {
        let (ideas, service) = await board(IdeasPage(new: Self.gold))
        let caption = Ideas.Caption.new(id: "gold"), copy = UUID()
        ideas.caption(caption, copy, isOnScreen: true)
        ideas.caption(caption, copy, isOnScreen: false)
        await wait()
        #expect(await service.seen.isEmpty)
        #expect(ideas.page?.new == Self.gold)
        ideas.caption(caption, copy, isOnScreen: true)
        await wait()
        #expect(await service.seen == [IdeasSeen(id: "gold", state: "in")])
        // The service has nothing new to send now, and the line is still being looked at.
        await service.set(IdeasPage())
        await ideas.refresh()
        #expect(ideas.page?.new == Self.gold)
        ideas.caption(caption, copy, isOnScreen: false)
        await wait()
        #expect(ideas.page?.new == nil)
    }
}
