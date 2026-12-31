import Foundation
import Testing
@testable import OuroIdeas
#if os(macOS)
import AppKit
import OuroHX
import SwiftUI
#endif

/// What the service hears about where a person's notifications go.
@MainActor @Suite(.serialized, .timeLimit(.minutes(5))) struct IdeasNewsTests {
    /// The app's side: where this copy's notifications go, or nowhere.
    private actor Phone {
        struct NoSignal: Error {}
        var address: String?
        var isDown = false
        /// How often the app was asked for it.
        private(set) var asks = 0
        private var gate: Gate?
        init(_ address: String?) { self.address = address }
        func set(_ address: String?) { self.address = address }
        func set(down: Bool) { isDown = down }
        func hold(_ gate: Gate) { self.gate = gate }
        func find() async throws -> String? {
            asks += 1
            await gate?.wait()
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
        /// The next call about where to tell them arrives, and the phone never hears so.
        var losesReply = false
        /// How many "seen"s get lost first.
        var losesSeen = 0
        var news: Gate?, seen: Gate?, allBack: Gate?
        func set(down: Bool) { isDown = down }
        func refuse() { refuses = true }
        func loseReply() { losesReply = true }
        func loseSeen(_ times: Int) { losesSeen = times }
        func hold(news: Gate? = nil, seen: Gate? = nil, allBack: Gate? = nil) {
            self.news = news
            self.seen = seen
            self.allBack = allBack
        }
        func news(_ address: String?) async throws {
            await news?.wait()
            if isDown { throw Service.Down() }
            calls.append("news \(address ?? "nowhere")")
            if refuses { throw IdeasRefusal("This app's server doesn't take news yet.") }
            if losesReply {
                losesReply = false
                throw Service.Down()
            }
        }
        func saw(_ ids: String) async throws {
            await seen?.wait()
            if losesSeen > 0 {
                losesSeen -= 1
                throw Service.Down()
            }
            calls.append("seen \(ids)")
        }
        func takingAllBack() async { await allBack?.wait() }
        func tookAllBack() { calls.append("all back") }
    }

    private static let mine = IdeasMine(id: "a", words: "a hat")
    private static let answered = IdeasMine(id: "a", words: "a hat", state: .no, answer: "It's too big.", unseen: true)

    /// `gave` is what the phone remembers from before the app was last closed.
    private func make(_ page: IdeasPage, _ phone: Phone, _ heard: Heard, gave: Bool? = nil, losesBackReply: Bool = false, asking: Gate? = nil,
                      show: (@MainActor (String) -> Void)? = nil) -> (Ideas, Service) {
        let service = Service(page)
        var store = service.store
        store.news = { try await heard.news($0) }
        if let gave { store.gaveAddress = { gave } }
        store.saw = { ideas in
            try await heard.saw(ideas.map(\.id).joined())
            try await service.see(ideas)
        }
        store.takeAllBack = {
            await heard.takingAllBack()
            try await service.takeAllBack()
            await heard.tookAllBack()
            if losesBackReply { throw Service.Down() }
        }
        let ideas = Ideas(words: IdeasWords(app: "Poopalz", questions: ["a?"], readBy: []), store: store,
                          phone: IdeasPhone(canAsk: { await asking?.wait(); return await phone.address == nil }, ask: { await phone.turnOn() },
                                            address: { try await phone.find() }), show: show)
        // Only a slow machine gets near it.
        ideas.patience = .seconds(60)
        return (ideas, service)
    }

    private func refresh(_ ideas: Ideas) async {
        await ideas.refresh()
        await ideas.telling?.value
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

    // MARK: Who's told, and when

    @Test func somebodyWithNothingOnTheBoardIsNeverGivenAway() async {
        let phone = Phone("phone"), heard = Heard()
        let (ideas, _) = make(IdeasPage(others: [IdeasTests.gold]), phone, heard)
        await refresh(ideas)
        #expect(await heard.calls.isEmpty)
        #expect(await phone.asks == 0)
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

    /// Two copies can share an id. Only the one that gave an address, now or before it was closed, takes it away.
    @Test(arguments: [(nil, []), (false, []), (true, ["news nowhere"])] as [(Bool?, [String])])
    func onlyTheCopyThatTurnedThemOnTurnsThemOff(_ gave: Bool?, _ calls: [String]) async {
        let heard = Heard()
        let (ideas, _) = make(IdeasPage(yours: [Self.mine]), Phone(nil), heard, gave: gave)
        await refresh(ideas)
        #expect(await heard.calls == calls)
    }

    @Test func somebodyWhoUndidTheirOnlyWantCanStillTurnThemOff() async {
        let phone = Phone("phone"), heard = Heard()
        let (ideas, _) = make(IdeasPage(others: [IdeasTests.gold.wanting(true)]), phone, heard)
        await refresh(ideas)
        await ideas.want("gold", false)
        await phone.set(nil)
        await refresh(ideas)
        #expect(await heard.calls == ["news phone", "news nowhere"])
    }

    /// Not knowing isn't a no, so their notifications stay as they were.
    @Test func notFindingTheAddressTurnsNothingOff() async {
        let phone = Phone("phone"), heard = Heard()
        let (ideas, _) = make(IdeasPage(yours: [Self.mine]), phone, heard, gave: true)
        await phone.set(down: true)
        await refresh(ideas)
        #expect(await heard.calls.isEmpty)
        await phone.set(down: false)
        await refresh(ideas)
        #expect(await heard.calls == ["news phone"])
    }

    @Test func aNoFromTheServiceIsNotSaidAgain() async {
        let heard = Heard()
        let (ideas, _) = make(IdeasPage(yours: [Self.mine]), Phone("phone"), heard)
        await heard.refuse()
        await refresh(ideas)
        await refresh(ideas)
        #expect(await heard.calls == ["news phone"])
        #expect(ideas.problem == nil)
        #expect(ideas.retell == nil)
    }

    @Test func tellMeOnMyPhoneIsHeardAtOnce() async {
        let heard = Heard()
        let (ideas, _) = make(IdeasPage(yours: [Self.mine]), Phone(nil), heard)
        await refresh(ideas)
        #expect(ideas.canAskPhone)
        await ideas.askPhone()
        await ideas.telling?.value
        #expect(await heard.calls == ["news phone"])
        #expect(!ideas.canAskPhone)
    }

    /// A service that needs an address could never tell a phone that gives none.
    @Test func turningThemOffNeverWaitsForTheButton() async {
        let heard = Heard(), asking = Gate()
        let (ideas, _) = make(IdeasPage(yours: [Self.mine]), Phone(nil), heard, gave: true, asking: asking)
        let opening = Task { await ideas.refresh() }
        #expect(await comes { await heard.calls == ["news nowhere"] })
        await asking.open()
        await opening.value
    }

    @Test(arguments: [true, false]) func theButtonIsOfferedOnlyWhenItCanWork(_ needsAddress: Bool) async {
        var store = Service(IdeasPage(yours: [Self.mine])).store
        if needsAddress { store.news = { _ in } }
        let ideas = Ideas(words: IdeasWords(app: "Poopalz", questions: ["a?"], readBy: []), store: store,
                          phone: IdeasPhone(canAsk: { true }, ask: { true }))
        await ideas.refresh()
        #expect(ideas.canAskPhone == !needsAddress)
    }

    // MARK: No signal

    /// They choose once, with no signal, and do nothing more.
    @Test(arguments: [("phone", "news phone"), (nil, "news nowhere")] as [(String?, String)])
    func aChoiceMadeWithNoSignalArrivesByItself(_ address: String?, _ call: String) async {
        let heard = Heard()
        let (ideas, _) = make(IdeasPage(yours: [Self.mine]), Phone(address), heard, gave: true)
        ideas.retellsAfter = [.milliseconds(50)]
        await heard.set(down: true)
        await refresh(ideas)
        #expect(await heard.calls.isEmpty)
        await heard.set(down: false)
        #expect(await comes { await heard.calls == [call] })
    }

    /// Turning them off doesn't wait for a page, and turning them on asks for one again.
    @Test(arguments: [nil, "phone"] as [String?]) func aPageThatDidNotLoadHoldsUpNoChoice(_ address: String?) async {
        let heard = Heard()
        let (ideas, service) = make(IdeasPage(yours: [Self.mine]), Phone(address), heard, gave: true)
        ideas.retellsAfter = [.milliseconds(50)]
        await service.set(down: true)
        await refresh(ideas)
        #expect(await heard.calls == (address == nil ? ["news nowhere"] : []))
        guard address != nil else { return }
        await service.set(down: false)
        #expect(await comes { await heard.calls == ["news phone"] })
    }

    /// They change their mind before the try after a call that arrived with no answer back.
    @Test(arguments: [(nil, "phone", nil), (nil, "phone", "phone 2"), ("phone", nil, "phone"), ("phone", "phone 2", "phone")] as [(String?, String?, String?)])
    func aChoiceChangedBackAfterALostReplyArrives(_ first: String?, _ lost: String?, _ last: String?) async {
        let phone = Phone(first), heard = Heard()
        let (ideas, _) = make(IdeasPage(yours: [Self.mine]), phone, heard)
        ideas.retellsAfter = [.seconds(600)]
        await refresh(ideas)
        await phone.set(lost)
        await heard.loseReply()
        await refresh(ideas)
        await phone.set(last)
        await refresh(ideas)
        #expect(await heard.calls.suffix(2) == ["news \(lost ?? "nowhere")", "news \(last ?? "nowhere")"])
    }

    // MARK: What's on screen

    /// Or the phone would buzz about what they're looking at. Each window has a board of its own.
    @Test func whatIsOnScreenIsSeenFirst() async {
        let heard = Heard(), seen = Gate()
        await heard.hold(seen: seen)
        let (ideas, _) = make(IdeasPage(yours: [Self.answered]), Phone("phone"), heard)
        let one = UUID(), two = UUID(), place = UUID()
        ideas.drew(one)
        ideas.drew(two)
        await ideas.refresh()
        ideas.drew(one)
        await aMoment()
        #expect(await heard.calls.isEmpty, "the second window hasn't drawn the page")
        ideas.drew(two)
        ideas.place(place, shows: "a")
        await aMoment()
        #expect(await heard.calls.isEmpty, "its answer is on screen and isn't read yet")
        let reading = Task { await ideas.saw(["a"]) }
        await seen.reached()
        ideas.drew(one)
        ideas.closed(two)
        await aMoment()
        #expect(await heard.calls.isEmpty, "the service hasn't heard that it's read")
        await seen.open()
        await reading.value
        await ideas.telling?.value
        #expect(await heard.calls == ["seen a", "news phone"])
    }

    /// Lost once, it's said again first. Lost for good, it doesn't keep them from being told anything else.
    @Test(arguments: [(1, ["seen a", "news phone"]), (1000, ["news phone"])])
    func aSeenThatGetsLostHoldsNothingUpForGood(_ times: Int, _ calls: [String]) async {
        let phone = Phone("phone"), heard = Heard(), find = Gate()
        await phone.hold(find)
        await heard.loseSeen(times)
        let (ideas, _) = make(IdeasPage(yours: [Self.answered]), phone, heard)
        ideas.retellsAfter = [.milliseconds(50)]
        await ideas.refresh()
        await ideas.saw(["a"])
        await find.open()
        #expect(await comes { await heard.calls.contains("news phone") })
        #expect(await heard.calls == calls)
    }

    #if os(macOS)
    /// The real board, with an answer on it, or a question whose drawing takes two seconds not to come.
    @Test(arguments: [true, false]) func theRealBoardIsReadFirst(_ isQuestion: Bool) async {
        let phone = Phone("phone"), heard = Heard(), find = Gate()
        await phone.hold(find)
        let question = IdeasMine(id: "a", words: "a hat", state: .asked, drawing: IdeasDrawing(screen: "a.png", says: "a hat"), unseen: true)
        let (ideas, service) = make(IdeasPage(yours: [isQuestion ? question : Self.answered]), phone, heard)
        await service.losePictures(after: .seconds(2))
        await ideas.refresh()
        #expect(await ideas.open())
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 390, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: IdeasBoard(ideas).ouroTheme(.pearl))
        window.layoutIfNeeded()
        defer { window.close() }
        #expect(await comes { !ideas.places.isEmpty })
        await find.open()
        #expect(await comes { await heard.calls.contains("news phone") })
        #expect(await heard.calls == ["seen a", "news phone"])
    }
    #endif

    // MARK: Take back my ideas

    @Test func nothingIsSaidAfterTheyTakeItAllBackUntilTheySendAgain() async {
        let phone = Phone("phone"), heard = Heard()
        let (ideas, _) = make(IdeasPage(yours: [Self.mine]), phone, heard)
        await refresh(ideas)
        await ideas.takeAllBack()
        await refresh(ideas)
        #expect(await phone.asks == 1)
        #expect(await heard.calls == ["news phone", "all back"])
        ideas.draft = "a hat"
        await ideas.send()
        await ideas.telling?.value
        #expect(await heard.calls == ["news phone", "all back", "news phone"])
    }

    @Test func theNextIdeaSaysItAgainThoughNoPageLoadedSince() async {
        let heard = Heard(), allBack = Gate()
        let (ideas, service) = make(IdeasPage(yours: [Self.mine]), Phone("phone"), heard)
        await refresh(ideas)
        await heard.hold(allBack: allBack)
        let taking = Task { await ideas.takeAllBack() }
        await allBack.reached()
        // Everything is deleted, and then the signal goes before the page is back.
        await service.goDownAfterTakingBack()
        await allBack.open()
        await taking.value
        await ideas.telling?.value
        #expect(ideas.didNotLoad)
        await service.set(down: false)
        ideas.draft = "a hat"
        await ideas.send()
        await ideas.telling?.value
        #expect(await heard.calls == ["news phone", "all back", "news phone"])
    }

    /// Everything is gone, the reply is lost, and no page has loaded since.
    @Test func theNextWantSaysItAtOnceThoughTakingBackNeverAnswered() async {
        let heard = Heard()
        let (ideas, service) = make(IdeasPage(yours: [Self.mine], others: [IdeasTests.gold]), Phone("phone"), heard, losesBackReply: true)
        ideas.retellsAfter = [.seconds(600)]
        await refresh(ideas)
        await service.goDownAfterTakingBack()
        await ideas.takeAllBack()
        await ideas.telling?.value
        await service.set(down: false)
        await ideas.want("gold", true)
        await ideas.telling?.value
        #expect(await heard.calls == ["news phone", "all back", "news phone"])
        #expect(ideas.yours.isEmpty)
    }

    @Test func takingBackThatFailedStillLetsThemTurnThemOff() async {
        let phone = Phone("phone"), heard = Heard()
        let (ideas, service) = make(IdeasPage(yours: [Self.mine]), phone, heard)
        ideas.retellsAfter = [.seconds(600)]
        await refresh(ideas)
        await service.set(down: true)
        await ideas.takeAllBack()
        await ideas.telling?.value
        await phone.set(nil)
        await service.set(down: false)
        await refresh(ideas)
        #expect(await heard.calls == ["news phone", "news nowhere"])
    }

    /// Sent now, it would be deleted with the rest.
    @Test func nothingIsSentWhileEverythingIsBeingDeleted() async {
        let heard = Heard(), allBack = Gate()
        await heard.hold(allBack: allBack)
        let (ideas, service) = make(IdeasPage(yours: [Self.mine]), Phone(nil), heard)
        await refresh(ideas)
        let taking = Task { await ideas.takeAllBack() }
        await allBack.reached()
        ideas.draft = "a cap"
        #expect(!ideas.canSend)
        await ideas.send()
        await #expect(throws: IdeasReinsError.self) { try await ideas.sendApart("a scarf") }
        // An agent asked for the same thing hears how it went.
        let again = Task {
            await ideas.takeAllBack()
            return ideas.yours.isEmpty
        }
        await aMoment()
        await allBack.open()
        #expect(await again.value)
        await taking.value
        #expect(await service.sent.isEmpty)
        #expect(ideas.canSend)
    }

    /// The address was asked for before they took everything back, and comes once they've sent something new.
    @Test func anAddressThatComesLateIsStillGivenForTheNextIdea() async {
        let phone = Phone("phone"), heard = Heard(), find = Gate()
        let (ideas, _) = make(IdeasPage(yours: [Self.mine]), phone, heard)
        await refresh(ideas)
        await phone.hold(find)
        await ideas.refresh()
        await find.reached()
        await ideas.takeAllBack()
        ideas.draft = "a cap"
        await ideas.send()
        await find.open()
        await ideas.telling?.value
        #expect(await heard.calls == ["news phone", "all back", "news phone"])
    }

    @Test func takingBackThatFailedLeavesThemTold() async {
        let heard = Heard()
        let (ideas, service) = make(IdeasPage(yours: [Self.mine]), Phone("phone"), heard)
        ideas.retellsAfter = [.milliseconds(50)]
        await refresh(ideas)
        await service.set(down: true)
        await ideas.takeAllBack()
        #expect(ideas.failure == .takeAllBack)
        await service.set(down: false)
        // It may have arrived, so once the page shows that it didn't, the address is given once more.
        #expect(await comes { await heard.calls == ["news phone", "news phone"] })
        #expect(ideas.yours.count == 1)
    }

    /// An address that arrived after everything was deleted would be kept for somebody who left.
    @Test func anAddressOnItsWayArrivesBeforeEverythingIsDeleted() async {
        let heard = Heard(), news = Gate()
        await heard.hold(news: news)
        let (ideas, _) = make(IdeasPage(yours: [Self.mine]), Phone("phone"), heard)
        await ideas.refresh()
        await news.reached()
        let taking = Task { await ideas.takeAllBack() }
        #expect(await comes { ideas.isTakingBack })
        await aMoment()
        #expect(await heard.calls.isEmpty)
        await news.open()
        await taking.value
        #expect(await heard.calls == ["news phone", "all back"])
    }

    @Test func noAddressGoesWhileEverythingIsBeingDeleted() async {
        let phone = Phone("phone"), heard = Heard(), find = Gate(), allBack = Gate()
        await phone.hold(find)
        await heard.hold(allBack: allBack)
        let (ideas, _) = make(IdeasPage(yours: [Self.mine]), phone, heard)
        await ideas.refresh()
        await find.reached()
        let taking = Task { await ideas.takeAllBack() }
        await allBack.reached()
        await find.open()
        await ideas.telling?.value
        #expect(await heard.calls.isEmpty)
        await allBack.open()
        await taking.value
        await ideas.telling?.value
        #expect(await heard.calls == ["all back"])
    }

    // MARK: A tap on a notification

    /// The app was closed, open with an older page, or loading an older one.
    @Test(arguments: ["closed", "open", "loading"]) func aTapGoesToWhatIsNew(_ was: String) async {
        var shown: [String] = []
        let older = IdeasPage(yours: [Self.mine])
        let newer = IdeasPage(yours: [IdeasMine(id: "a", words: "a hat", state: .in, spot: "hats", unseen: true)])
        let (ideas, service) = make(older, Phone("phone"), Heard()) { shown.append($0) }
        ideas.longestTap = .seconds(60)
        var loading: Task<Void, Never>?
        switch was {
        case "closed": await service.set(newer)
        case "open":
            await ideas.refresh()
            await service.set(newer)
        default:
            let held = Gate()
            await service.onLoad { await held.wait() }
            loading = Task { await ideas.refresh() }
            await held.reached()
            await service.set(newer)
            Task {
                await aMoment()
                await held.open()
            }
        }
        #expect(await ideas.openFromNotification() == false)
        #expect(shown == ["hats"])
        await loading?.value
    }

    /// Their phone would buzz about what they're on the way to.
    @Test func aTapIsReadBeforeAnyAddressGoes() async {
        let heard = Heard()
        let (ideas, _) = make(IdeasPage(yours: [Self.answered]), Phone("phone"), heard)
        #expect(await ideas.openFromNotification())
        await aMoment()
        #expect(await heard.calls.isEmpty)
        let board = UUID()
        ideas.place(UUID(), shows: "a")
        ideas.drew(board)
        await ideas.saw(["a"])
        ideas.drew(board)
        await ideas.telling?.value
        #expect(await heard.calls == ["seen a", "news phone"])
    }

    /// The board is still open where they scrolled to, and starts at the same idea again.
    @Test func openingItAgainAtTheSameNewsStartsThereAgain() async {
        let (ideas, _) = make(IdeasPage(yours: [Self.answered]), Phone(nil), Heard())
        await ideas.refresh()
        #expect(await ideas.open())
        let start = ideas.start
        #expect(await ideas.open())
        #expect(ideas.start.id == "a")
        #expect(ideas.start != start)
    }

    /// With no signal, or a page that never comes.
    @Test(arguments: [true, false]) func aTapOpensTheBoardWithoutThePage(_ isDown: Bool) async {
        let (ideas, service) = make(IdeasPage(yours: [Self.mine]), Phone("phone"), Heard())
        let never = Gate()
        if isDown { await service.set(down: true) } else { await service.onLoad { await never.wait() } }
        ideas.longestTap = isDown ? .seconds(60) : .milliseconds(200)
        #expect(await ideas.openFromNotification())
        #expect(ideas.screen == .board)
        await never.open()
    }
}
