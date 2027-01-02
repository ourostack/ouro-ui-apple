import Foundation
import OuroReins
import Testing
@testable import OuroIdeas

/// What becomes of the words on the paper when a reply is lost, the service says no or the board shuts.
@MainActor @Suite(.timeLimit(.minutes(5))) struct IdeasKeptPaperTests {
    private static let hat = IdeasMine(id: "hat", words: "a hat")

    /// A board where "a hat" was sent and the reply was lost.
    private func lost(_ page: IdeasPage = IdeasPage()) async -> (Ideas, Service) {
        let service = Service(page)
        let ideas = await board(service)
        ideas.draft = "a hat"
        await service.loseReply()
        await ideas.send()
        return (ideas, service)
    }

    /// A board where "something else" was being written when new words for "a hat" were refused.
    private func refused() async -> (Ideas, Service) {
        let service = Service(IdeasPage(yours: [Self.hat]))
        let ideas = await board(service)
        ideas.draft = "something else"
        ideas.photo = Data([1])
        ideas.changeWords("hat")
        ideas.draft = "a red hat"
        await service.refuse("That one has its answer.")
        await ideas.send()
        await service.refuse(nil)
        return (ideas, service)
    }

    @Test func refusedNewWordsStayAndSendAsAnIdeaOfTheirOwn() async {
        let (ideas, service) = await refused()
        #expect(ideas.screen == .board)
        #expect(ideas.draft == "a red hat")
        #expect(ideas.photo == nil, "the picture is the other paper's")
        #expect(ideas.problem == "That one has its answer.")
        await ideas.send()
        #expect(await service.sent.map(\.words) == ["a red hat"])
        #expect(ideas.yours.map(\.words) == ["a red hat", "a hat"])
        #expect(ideas.draft == "something else")
        #expect(ideas.photo == Data([1]))
        #expect(ideas.problem == nil)
    }

    @Test func aClearedPaperStaysClearUntilTheyLeaveIt() async {
        let (ideas, _) = await refused()
        ideas.takePaper()
        ideas.draft = ""
        #expect(ideas.problem == nil, "the reason goes with the words")
        await ideas.refresh()
        #expect(ideas.draft.isEmpty)
        ideas.leavePaper()
        #expect(ideas.draft == "something else")
        #expect(ideas.photo == Data([1]))
    }

    @Test func leavingWordsOnThePaperKeepsThemThere() async {
        let (ideas, _) = await refused()
        ideas.takePaper()
        ideas.leavePaper()
        #expect(ideas.draft == "a red hat")
    }

    @Test func thePaperLetsGoOfWhatThePageShowsArrived() async {
        let (ideas, service) = await lost()
        #expect(ideas.draft == "a hat")
        await ideas.refresh()
        #expect(ideas.draft.isEmpty)
        #expect(ideas.problem == nil)
        ideas.draft = "a dark theme"
        await ideas.send()
        #expect(await service.page.yours.map(\.words) == ["a dark theme", "a hat"])
    }

    @Test func whatTheyWroteSinceIsAnIdeaOfItsOwn() async {
        let (ideas, service) = await lost()
        ideas.draft = "a dark theme"
        await ideas.refresh()
        #expect(ideas.draft == "a dark theme")
        #expect(ideas.problem == nil, "the first did send")
        await ideas.send()
        #expect(await service.page.yours.map(\.words) == ["a dark theme", "a hat"])
    }

    @Test func aWaitingPaperLetsGoOfWhatArrivedToo() async {
        let (ideas, _) = await lost(IdeasPage(yours: [IdeasMine(id: "scarf", words: "a scarf")]))
        ideas.changeWords("scarf")
        await ideas.refresh()
        #expect(ideas.draft == "a scarf")
        ideas.backToBoard()
        #expect(ideas.draft.isEmpty)
    }

    /// The service refuses new words for an idea it never got, and that idea if it comes later.
    @Test func aSendThatIsOnlyLateMakesNoSecondIdea() async throws {
        let service = Service(IdeasPage())
        let ideas = await board(service)
        ideas.draft = "a hat"
        await service.dropNext()
        await ideas.send()
        let late = try #require(await service.dropped)
        ideas.draft = "a red hat"
        await ideas.send()
        _ = try? await service.send(late)
        await ideas.refresh()
        #expect(ideas.yours.map(\.words) == ["a red hat"])
    }

    @Test func aShutBoardKeepsWhatIsOnThePaper() async {
        let service = Service(IdeasPage())
        let ideas = await board(service)
        ideas.takePaper()
        ideas.draft = "a hat"
        await service.set(IdeasPage(open: false))
        await ideas.refresh()
        #expect(ideas.hasPaper)
        #expect(!ideas.canSend)
        ideas.leavePaper()
        #expect(ideas.hasPaper)
        ideas.takePaper()
        ideas.draft = ""
        #expect(ideas.hasPaper, "it isn't taken from under them")
        ideas.leavePaper()
        #expect(!ideas.hasPaper)
    }

    @Test func aBoardThatShutKeepsRefusedWordsAndWhy() async {
        let service = Service(IdeasPage(yours: [Self.hat]))
        let ideas = await board(service)
        await service.set(IdeasPage(open: false, yours: [Self.hat]))
        await ideas.refresh()
        #expect(!ideas.hasPaper)
        ideas.changeWords("hat")
        ideas.draft = "a red hat"
        #expect(ideas.canSend)
        await service.refuse("That one has its answer.")
        await ideas.send()
        #expect(ideas.hasPaper)
        #expect(ideas.draft == "a red hat")
        #expect(ideas.problem == "That one has its answer.")
        #expect(!ideas.canSend)
    }

    @Test func newsStaysOnTheBoardWhateverIsBeingWritten() async {
        let others = (1...14).map { IdeasOther(id: "i\($0)", words: "number \($0)") }
            + [IdeasOther(id: "news", words: "a scarf", place: .building, wanted: true, unseen: true), IdeasOther(id: "hat", words: "a hat")]
        let ideas = await board(Service(IdeasPage(others: others)))
        ideas.draft = "a hat"
        #expect(ideas.sections.ideas.map(\.id) == ["hat"])
        #expect(ideas.sections.building.map(\.id) == ["news"])
    }

    @Test(arguments: [true, false])
    func aCrowdedBoardKeepsRowsTheyReadOrPressedUntilTheyLeave(_ hasNews: Bool) async {
        let others = (1...14).map { IdeasOther(id: "i\($0)", words: "number \($0)") }
            + [IdeasOther(id: "last", words: "a hat", wanted: !hasNews, unseen: hasNews)]
        let ideas = await board(Service(IdeasPage(others: others)))
        #expect(ideas.sections.ideas.contains { $0.id == "last" })
        if hasNews { await ideas.saw(["last"]) } else { await ideas.want("last", false) }
        #expect(ideas.sections.ideas.contains { $0.id == "last" })
        await ideas.refresh()
        #expect(ideas.sections.ideas.contains { $0.id == "last" })
        ideas.leftBoard()
        #expect(!ideas.sections.ideas.contains { $0.id == "last" })
    }

    @Test func sendingWaitsUntilTakingBackAndItsEarlierWantFinish() async {
        let service = Service(IdeasPage(yours: [Self.hat], others: [IdeasOther(id: "scarf", words: "a scarf")]))
        var store = service.store
        let going = Gate()
        store.want = { id, wanted in
            await going.wait()
            return try await service.want(id, wanted)
        }
        let ideas = Ideas(words: IdeasWords(app: "Poopalz", questions: [], readBy: []), store: store)
        await ideas.refresh()
        let want = Task { await ideas.want("scarf", true) }
        await going.reached()
        let back = Task { await ideas.takeAllBack() }
        for _ in 0..<600 where !ideas.isTakingBack { try? await Task.sleep(for: .milliseconds(50)) }
        ideas.draft = "a dark theme"
        #expect(!ideas.canSend)
        await ideas.send()
        #expect(await service.sent.isEmpty)
        await going.open()
        await want.value
        await back.value
        #expect(ideas.draft == "a dark theme")
        #expect(ideas.canSend)
        await ideas.send()
        #expect(ideas.yours.map(\.words) == ["a dark theme"])
    }

    @Test func theNewThingStaysUntilTheyLeaveIt() async {
        let brick = IdeasNew(id: "brick", spot: "wheel.brick", name: "the brick")
        let service = Service(IdeasPage(new: brick))
        let ideas = await board(service)
        await ideas.met(brick)
        await service.set(IdeasPage())
        await ideas.refresh()
        #expect(ideas.new(at: "wheel.brick") == brick)
        #expect(ideas.new(at: "settings") == nil)
        ideas.left(brick)
        #expect(ideas.new(at: "wheel.brick") == nil)
    }

    @Test func leavingANewThingClearsItEvenWhenAnotherHasArrived() async {
        let brick = IdeasNew(id: "brick", spot: "wheel.brick", name: "the brick")
        let hat = IdeasNew(id: "hat", spot: "wheel.hat", name: "the hat")
        let service = Service(IdeasPage(new: brick))
        let ideas = await board(service)
        ideas.captionTimes = (.milliseconds(10), .milliseconds(10))
        let copy = UUID()
        ideas.caption(.new(id: brick.id), copy, isOnScreen: true)
        try? await Task.sleep(for: .milliseconds(50))
        await service.set(IdeasPage(new: hat))
        await ideas.refresh()
        #expect(ideas.new(at: brick.spot) == brick)
        ideas.caption(.new(id: brick.id), copy, isOnScreen: false)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(ideas.new(at: brick.spot) == nil)
        #expect(ideas.new(at: hat.spot) == hat)
    }

    @Test func aPictureGoesOnThePaperItWasPickedFor() async {
        let ideas = await board(Service(IdeasPage(yours: [Self.hat])))
        ideas.draft = "something else"
        let opening = Gate()
        ideas.addPicture(to: ideas.paper.key) { await opening.wait(); return Data([1]) }
        #expect(!ideas.canSend)
        ideas.changeWords("hat")
        #expect(ideas.canSend)
        await opening.open()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(ideas.isRewording)
        #expect(ideas.photo == nil)
        ideas.backToBoard()
        for _ in 0..<600 where ideas.photo == nil { try? await Task.sleep(for: .milliseconds(50)) }
        #expect(ideas.draft == "something else")
        #expect(ideas.photo == Data([1]))
    }

    @Test func aPictureChosenWhileThePaperWasLetGoIsKept() async {
        let (ideas, _) = await lost()
        ideas.takePaper()
        let picked = ideas.paper.key
        await ideas.refresh()
        #expect(ideas.draft.isEmpty)
        ideas.addPicture(to: picked) { Data([1]) }
        for _ in 0..<600 where ideas.photo == nil { try? await Task.sleep(for: .milliseconds(50)) }
        #expect(ideas.photo == Data([1]))
    }

    // MARK: An agent's

    private func ids(_ service: Service) async -> [String] { await service.sent.map(\.id) }

    @Test func anAgentThatTriesAgainSendsTheSameIdea() async throws {
        let service = Service(IdeasPage())
        let ideas = await board(service)
        await service.dropNext()
        await #expect(throws: IdeasReinsError.self) { try await ideas.sendApart("a hat") }
        let first = try #require(await service.dropped).id
        try await ideas.sendApart("a hat")
        #expect(await ids(service) == [first])
    }

    @Test func onceThePageShowsItSendingAgainChangesNothing() async throws {
        let service = Service(IdeasPage())
        let ideas = await board(service)
        await service.loseReply()
        await #expect(throws: IdeasReinsError.self) { try await ideas.sendApart("a hat") }
        await ideas.refresh()
        try await ideas.sendApart("a hat")
        #expect(await service.page.yours.count == 1)
        // The person moved on from it, so the same words are a new idea.
        try await ideas.changeApart(ideas.yours[0].id, "a red hat")
        try await ideas.sendApart("a hat")
        #expect(await service.page.yours.map(\.words) == ["a hat", "a red hat"])
    }

    @Test(arguments: [true, false]) func oneThatWasTakenDownIsSentAsNew(_ here: Bool) async throws {
        let service = Service(IdeasPage())
        let ideas = await board(service)
        await service.loseReply()
        await #expect(throws: IdeasReinsError.self) { try await ideas.sendApart("a hat") }
        await ideas.refresh()
        let first = ideas.yours[0].id
        if here { await ideas.takeDown(first) } else { try await service.takeDown(first); await ideas.refresh() }
        try await ideas.sendApart("a hat")
        #expect(await ids(service).count == 2)
        #expect(ideas.yours.map(\.words) == ["a hat"])
        #expect(ideas.yours[0].id != first)
    }

    @Test func theSameWordsAtOnceAreOneSend() async throws {
        let service = Service(IdeasPage())
        let ideas = await board(service)
        async let one: Void = ideas.sendApart("a hat")
        async let two: Void = ideas.sendApart("a hat")
        _ = try await (one, two)
        #expect(await ids(service).count == 1)
        // That one arrived, so asking again later is another idea.
        try await ideas.sendApart("a hat")
        #expect(await ids(service).count == 2)
    }

    @Test func anAgentHearsThatTakingBackFailed() async throws {
        let service = Service(IdeasPage(yours: [Self.hat]))
        var store = service.store
        let going = Gate()
        store.takeAllBack = { await going.wait(); throw Service.Down() }
        let ideas = Ideas(words: IdeasWords(app: "Poopalz", questions: ["a?"], readBy: []), store: store)
        await ideas.refresh()
        let session = ReinsSession(ideas)
        let person = Task { await ideas.takeAllBack() }
        await going.reached()
        let agent = Task { await session.perform("takeAllBack") }
        try await Task.sleep(for: .milliseconds(50))
        await going.open()
        await person.value
        let reply = await agent.value
        #expect("\(reply)".contains("That didn't go through."))
        #expect(ideas.yours == [Self.hat])
    }
}
