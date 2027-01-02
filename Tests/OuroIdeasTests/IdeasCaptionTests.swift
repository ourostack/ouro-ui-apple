import Foundation
import SwiftUI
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

    /// Waits for something that's on its way, for as long as a slow machine may take.
    private func comes(_ isHere: () async -> Bool) async -> Bool {
        for _ in 0..<600 {
            if await isHere() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    /// Long enough for something that mustn't happen to have happened.
    private func aMoment() async { try? await Task.sleep(for: .milliseconds(400)) }

    @Test func aFrameNobodyHasSeenYetStaysUp() async {
        let (ideas, _) = await board(IdeasPage(yours: [Self.brick]))
        await ideas.show("brick")
        // A tab that isn't in front puts it up and takes it away in one go.
        let copy = UUID()
        ideas.caption(.landing(visit: ideas.visit), copy, isOnScreen: true)
        ideas.caption(.landing(visit: ideas.visit), copy, isOnScreen: false)
        await aMoment()
        #expect(ideas.landing?.id == "brick")
        ideas.caption(.landing(visit: ideas.visit), copy, isOnScreen: true)
        #expect(await comes { ideas.readCaptions.contains(.landing(visit: ideas.visit)) })
        #expect(ideas.landing?.id == "brick")
        ideas.caption(.landing(visit: ideas.visit), copy, isOnScreen: false)
        #expect(await comes { ideas.landing == nil })
    }

    @Test func foldingKeepsTheFrameUp() async {
        let (ideas, _) = await board(IdeasPage(yours: [Self.brick]))
        await ideas.show("brick")
        let caption = Ideas.Caption.landing(visit: ideas.visit), shut = UUID(), open = UUID()
        ideas.caption(caption, shut, isOnScreen: true)
        #expect(await comes { ideas.readCaptions.contains(caption) })
        ideas.caption(caption, open, isOnScreen: true)
        ideas.caption(caption, shut, isOnScreen: false)
        await aMoment()
        #expect(ideas.landing?.id == "brick")
        // The old one can go first too.
        ideas.caption(caption, open, isOnScreen: false)
        ideas.caption(caption, shut, isOnScreen: true)
        await aMoment()
        #expect(ideas.landing?.id == "brick")
        ideas.caption(caption, shut, isOnScreen: false)
        #expect(await comes { ideas.landing == nil })
    }

    @Test func leavingOneVisitNeverTakesDownTheNext() async {
        let (ideas, _) = await board(IdeasPage(yours: [Self.brick]))
        await ideas.show("brick")
        let first = Ideas.Caption.landing(visit: ideas.visit), copy = UUID()
        ideas.caption(first, copy, isOnScreen: true)
        #expect(await comes { ideas.readCaptions.contains(first) })
        ideas.caption(first, copy, isOnScreen: false)
        await ideas.show("brick")
        await aMoment()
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
        await aMoment()
        #expect(await service.seen.isEmpty)
        #expect(ideas.page?.new == Self.gold)
        ideas.caption(caption, copy, isOnScreen: true)
        #expect(await comes { await service.seen == [IdeasSeen(id: "gold", state: "in")] })
        // The service has nothing new to send now, and the line is still being looked at.
        await service.set(IdeasPage())
        await ideas.refresh()
        #expect(ideas.page?.new == Self.gold)
        ideas.caption(caption, copy, isOnScreen: false)
        #expect(await comes { ideas.page?.new == nil })
    }

    @Test func leavingANewThingClearsItEvenWhenAnotherHasArrived() async {
        let hat = IdeasNew(id: "hat", spot: "wheel.hat", name: "the hat")
        let (ideas, service) = await board(IdeasPage(new: Self.gold))
        let caption = Ideas.Caption.new(id: Self.gold.id), copy = UUID()
        ideas.caption(caption, copy, isOnScreen: true)
        #expect(await comes { ideas.readCaptions.contains(caption) })
        await service.set(IdeasPage(new: hat))
        await ideas.refresh()
        #expect(ideas.new(at: Self.gold.spot) == Self.gold)
        ideas.caption(caption, copy, isOnScreen: false)
        #expect(await comes { ideas.new(at: Self.gold.spot) == nil })
        #expect(ideas.new(at: hat.spot) == hat)
    }

#if os(macOS)
    /// A line further down the page isn't read by somebody who never scrolls there.
    @Test(arguments: [true, false]) func aLineBelowTheFoldIsReadOnlyOnceTheyScrollToIt(scrolls: Bool) async {
        let (ideas, service) = await board(IdeasPage(new: Self.gold))
        let place = Place()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 390, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = NSHostingView(rootView: LongPage(ideas: ideas, place: place, scrolls: scrolls))
        window.layoutIfNeeded()
        if scrolls {
            await aMoment()
            #expect(await service.seen.isEmpty)
            place.isAtSpot = true
        }
        #expect(await comes { await service.seen == [IdeasSeen(id: "gold", state: "in")] })
        // Scrolling past it isn't leaving.
        place.isAtSpot = false
        await aMoment()
        #expect(ideas.page?.new == Self.gold)
        window.contentView = nil
        #expect(await comes { ideas.page?.new == nil })
    }

    @Observable final class Place { var isAtSpot = false }

    private struct LongPage: View {
        let ideas: Ideas
        let place: Place
        let scrolls: Bool

        var body: some View {
            if scrolls {
                ScrollViewReader { page in
                    ScrollView {
                        VStack {
                            Color.red.frame(height: 2000).id("top")
                            IdeasSpot("wheel.gold", ideas) { Color.yellow.frame(height: 50) }.id("spot")
                            Color.red.frame(height: 2000)
                        }
                    }
                    .onChange(of: place.isAtSpot) { _, isAtSpot in page.scrollTo(isAtSpot ? "spot" : "top", anchor: .top) }
                }
            } else {
                IdeasSpot("wheel.gold", ideas) { Color.yellow.frame(height: 50) }
            }
        }
    }
#endif
}
