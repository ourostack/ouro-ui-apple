import Foundation
import Testing
@testable import OuroIdeas

/// What the service hears about where a person's notifications go.
@MainActor @Suite struct IdeasNewsTests {
    /// The app's side: where this copy's notifications go, or nowhere.
    private actor Phone {
        struct NoSignal: Error {}
        var address: String?
        var isDown = false
        init(_ address: String?) { self.address = address }
        func set(_ address: String?) { self.address = address }
        func set(down: Bool) { isDown = down }
        func find() throws -> String? {
            if isDown { throw NoSignal() }
            return address
        }
        /// The iPhone's question, answered yes.
        func turnOn() -> Bool { address = "phone"; return true }
    }

    /// What reached the service, in order.
    private actor Heard {
        var calls: [String] = []
        var isDown = false
        var refuses = false
        var during: (@Sendable () async -> Void)?
        func add(_ call: String) { calls.append(call) }
        func set(down: Bool) { isDown = down }
        func refuse() { refuses = true }
        func onNews(_ work: @escaping @Sendable () async -> Void) { during = work }
        func news(_ address: String?) async throws {
            if let work = during {
                during = nil
                await work()
            }
            if isDown { throw Service.Down() }
            calls.append("news \(address ?? "nowhere")")
            if refuses { throw IdeasRefusal("This app's server doesn't take news yet.") }
        }
    }

    private static let mine = IdeasMine(id: "a", words: "a hat")

    private func make(_ page: IdeasPage, _ phone: Phone, _ heard: Heard) -> (Ideas, Service) {
        let service = Service(page)
        var store = service.store
        store.news = { try await heard.news($0) }
        store.saw = { ideas in
            // Slow, so anything that doesn't wait for it goes first.
            try await Task.sleep(for: .milliseconds(200))
            await heard.add("seen \(ideas.map(\.id).joined())")
        }
        store.takeAllBack = {
            await heard.add("all back")
            try await service.takeAllBack()
        }
        let ideas = Ideas(words: IdeasWords(app: "Poopalz", questions: ["a?"], readBy: []), store: store,
                          phone: IdeasPhone(canAsk: { await phone.address == nil }, ask: { await phone.turnOn() },
                                            address: { try await phone.find() }))
        return (ideas, service)
    }

    private func refresh(_ ideas: Ideas) async {
        await ideas.refresh()
        await ideas.telling?.value
    }

    @Test func somebodyWithNothingOnTheBoardIsNeverGivenAway() async {
        let heard = Heard()
        let (ideas, _) = make(IdeasPage(others: [IdeasTests.gold]), Phone("phone"), heard)
        await refresh(ideas)
        #expect(await heard.calls.isEmpty)
    }

    @Test(arguments: ["send", "want", "agent"]) func theFirstThingTheyDoSaysWhereToTellThem(_ how: String) async throws {
        let heard = Heard()
        let (ideas, _) = make(IdeasPage(others: [IdeasTests.gold]), Phone("phone"), heard)
        await refresh(ideas)
        switch how {
        case "send":
            ideas.draft = "a hat"
            await ideas.send()
        case "want": await ideas.want("gold", true)
        default: try await ideas.sendApart("a hat")
        }
        await ideas.telling?.value
        #expect(await heard.calls == ["news phone"])
    }

    @Test func aLaunchSaysItOnceAndAChangeSaysItAgain() async {
        let phone = Phone("phone"), heard = Heard()
        let (ideas, _) = make(IdeasPage(yours: [Self.mine]), phone, heard)
        await refresh(ideas)
        await refresh(ideas)
        #expect(await heard.calls == ["news phone"])
        await phone.set(nil)
        await refresh(ideas)
        await phone.set("phone")
        await refresh(ideas)
        #expect(await heard.calls == ["news phone", "news nowhere", "news phone"])
    }

    /// Not knowing isn't a no, so their notifications stay as they were.
    @Test func notFindingTheAddressTurnsNothingOff() async {
        let phone = Phone("phone"), heard = Heard()
        let (ideas, _) = make(IdeasPage(yours: [Self.mine]), phone, heard)
        await phone.set(down: true)
        await refresh(ideas)
        #expect(await heard.calls.isEmpty)
        await phone.set(down: false)
        await refresh(ideas)
        #expect(await heard.calls == ["news phone"])
    }

    @Test func whatNeverArrivedIsSaidAgainAndANoIsNot() async {
        let heard = Heard()
        let (ideas, _) = make(IdeasPage(yours: [Self.mine]), Phone("phone"), heard)
        await heard.set(down: true)
        await refresh(ideas)
        await heard.set(down: false)
        await heard.refuse()
        await refresh(ideas)
        await refresh(ideas)
        #expect(await heard.calls == ["news phone"])
        #expect(ideas.problem == nil)
    }

    @Test func tellMeOnMyPhoneIsHeardAtOnce() async {
        let heard = Heard()
        let (ideas, _) = make(IdeasPage(yours: [Self.mine]), Phone(nil), heard)
        await refresh(ideas)
        #expect(ideas.canAskPhone)
        await ideas.askPhone()
        await ideas.telling?.value
        #expect(await heard.calls == ["news nowhere", "news phone"])
        #expect(!ideas.canAskPhone)
    }

    /// Or the phone would buzz about what they're looking at.
    @Test func whatIsOnScreenIsSeenFirst() async {
        let heard = Heard()
        let (ideas, _) = make(IdeasPage(yours: [IdeasMine(id: "a", words: "a hat", state: .no, answer: "It's too big.", unseen: true)]),
                              Phone("phone"), heard)
        ideas.isBoardOpen = true
        await ideas.refresh()
        // The board marks it a moment after it's drawn.
        try? await Task.sleep(for: .milliseconds(300))
        await ideas.sawBoard()
        await ideas.telling?.value
        #expect(await heard.calls == ["seen a", "news phone"])
    }

    @Test func nothingIsSaidAfterTheyTakeItAllBackUntilTheySendAgain() async {
        let heard = Heard()
        let (ideas, _) = make(IdeasPage(yours: [Self.mine]), Phone("phone"), heard)
        await refresh(ideas)
        await ideas.takeAllBack()
        await refresh(ideas)
        #expect(await heard.calls == ["news phone", "all back"])
        ideas.draft = "a hat"
        await ideas.send()
        await ideas.telling?.value
        #expect(await heard.calls == ["news phone", "all back", "news phone"])
    }

    /// An address that arrived after everything was deleted would be kept for somebody who left.
    @Test func anAddressOnItsWayArrivesBeforeEverythingIsDeleted() async {
        let heard = Heard()
        let (ideas, _) = make(IdeasPage(yours: [Self.mine]), Phone("phone"), heard)
        await heard.onNews {
            Task { await ideas.takeAllBack() }
            try? await Task.sleep(for: .milliseconds(300))
        }
        await refresh(ideas)
        for _ in 0..<100 where await !heard.calls.contains("all back") { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(await heard.calls == ["news phone", "all back"])
    }
}
