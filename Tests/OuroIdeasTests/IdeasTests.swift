import Foundation
import OuroReins
import Testing
@testable import OuroIdeas

@Suite struct IdeasPageTests {
    /// The page as the service sends it, with a sender's name and a count it should never have sent.
    static let sent = """
    {"open": true, "from": "tomorrow",
     "yours": [{"id": "a", "words": "a brick", "state": "asked", "drawing": {"screen": "a.png", "alone": "a-alone.png", "says": "a brick on the wheel"}, "unseen": true},
               {"id": "b", "words": "a hat", "state": "a state from tomorrow"}],
     "others": [{"id": "c", "words": "gold", "place": "idea", "count": 7, "name": "Eytan", "sender": "Eytan"},
                {"id": "d", "place": "building", "line": "You'd get a nudge at 9pm", "wanted": true, "count": 2},
                {"id": "e", "words": "alone", "place": "idea", "wanted": true, "count": 0},
                {"id": "f", "words": "odd", "place": "a place from tomorrow"}],
     "new": {"id": "g", "spot": "wheel.brick", "name": "the brick"}}
    """

    private func page() throws -> IdeasPage { try JSONDecoder().decode(IdeasPage.self, from: Data(Self.sent.utf8)) }

    @Test func aNewerServiceNeverEmptiesAnOlderAppsBoard() throws {
        let page = try page()
        #expect(page.yours.map(\.id) == ["a"])
        #expect(page.others.map(\.id) == ["c", "d", "e"])
        #expect(page.new?.name == "the brick")
    }

    /// Ari: "no names". Nothing about who sent an idea survives reading the page, whatever the service sent.
    @Test func nobodysNameIsKept() throws {
        let kept = String(decoding: try JSONEncoder().encode(try page()), as: UTF8.self)
        #expect(!kept.contains("Eytan"))
        #expect(Set(Mirror(reflecting: try page().others[0]).children.compactMap(\.label))
            == ["id", "words", "place", "answer", "line", "drawing", "wanted", "count", "canReport", "spot", "unseen", "update"])
    }

    @Test func anIdeaKeptOffTheBoardStillSaysWhy() throws {
        let sent = """
        {"readBy": ["Cloudflare", "Anthropic"], "yours": [
          {"id": "a", "words": "rude", "state": "kept", "answer": "It has somebody's phone number in it.", "canChange": true},
          {"id": "b", "words": "a hat", "state": "deciding", "answer": "Still thinking about this one."},
          {"id": "c", "words": "a brick", "state": "in", "spot": "wheel.brick", "update": true}]}
        """
        let page = try JSONDecoder().decode(IdeasPage.self, from: Data(sent.utf8))
        #expect(page.yours.map(\.state) == [.no, .sent, .in])
        // Told back in the service's own words, or it would take a "kept" that was read for something still unread.
        #expect(page.yours.map(\.stateAsSent) == ["kept", "deciding", "in"])
        // An app can keep the page and load it again.
        #expect(try JSONDecoder().decode(IdeasPage.self, from: JSONEncoder().encode(page)).yours.map(\.stateAsSent) == ["kept", "deciding", "in"])
        #expect(page.yours.map { IdeasText.back($0, sent: "Sent.") }
            == ["It has somebody's phone number in it.", "Still thinking about this one.", IdeasText.newer])
        // The service says when other words would help, whatever the answer was.
        #expect(page.yours.map(\.canChange) == [true, true, false])
        #expect(page.readBy == ["Cloudflare", "Anthropic"])
    }

    @Test func aCountShowsOnlyOnceYouWantItAndNeverSaysNobodyElseDoes() throws {
        let others = try page().others
        #expect(others.map(\.count) == [nil, 2, nil])
        #expect(IdeasText.status(others[0]) == nil)
        #expect(IdeasText.status(others[1]) == "You and 2 others want this. We'll tell you when it's in the app.")
        #expect(IdeasText.status(others[2]) == "We'll tell you when it's in the app.")
        #expect(IdeasText.count(1) == "You and 1 other want this.")
    }
}

@MainActor @Suite struct IdeasTests {
    static let brick = IdeasMine(id: "brick", words: "put a brick\non the wheel", state: .in, spot: "wheel.brick", unseen: true)
    static let gold = IdeasOther(id: "gold", words: "a gold one")

    /// Ari: no popups, ever. Whatever is waiting, loading the page only changes what the row says.
    @Test func nothingOpensByItself() async {
        var shown: [String] = []
        let service = Service(IdeasPage(yours: [IdeasMine(id: "q", words: "a hat", state: .asked, unseen: true), Self.brick]))
        let ideas = await board(service) { shown.append($0) }
        await ideas.refresh()
        #expect(ideas.screen == .board)
        #expect(ideas.landing == nil)
        #expect(shown.isEmpty)
        #expect(ideas.news == "There's an answer")
    }

    /// The place isn't in this phone's copy yet, so going there would show nothing.
    @Test func somethingInANewerVersionIsNotOpened() async {
        var brick = Self.brick
        brick.update = true
        let ideas = await board(Service(IdeasPage(yours: [brick]))) { _ in Issue.record("nothing to show") }
        #expect(!ideas.canShow("brick"))
        #expect(await ideas.open())
    }

    @Test func wordsThatComeTooLateAreReadyToSendAsANewIdea() async {
        let service = Service(IdeasPage(yours: [IdeasMine(id: "q", words: "a hat", state: .asked)]))
        let ideas = await board(service)
        await service.refuse("There's an answer already, so send that as a new idea.")
        ideas.changeWords("q")
        ideas.draft = "a red hat"
        await ideas.send()
        #expect(ideas.problem == "There's an answer already, so send that as a new idea.")
        #expect(ideas.screen == .board)
        #expect(ideas.draft == "a red hat")
        #expect(ideas.yours.map(\.words) == ["a hat"])
        await ideas.send()
        #expect(ideas.problem == nil)
        #expect(ideas.yours.map(\.words) == ["a red hat", "a hat"])
    }

    @Test func everyCompanyThatReadsItIsNamed() async {
        let ideas = await board(Service(IdeasPage(readBy: ["Cloudflare", "Anthropic"])))
        #expect(ideas.beforeSend == "Everyone can see your idea, without your name. Cloudflare's and Anthropic's AI read it first.")
    }

    @Test func theRowOpensTheQuestionFirst() async {
        let ideas = await board(Service(IdeasPage(yours: [IdeasMine(id: "q", words: "a hat", state: .asked, unseen: true), Self.brick]))) { _ in }
        #expect(await ideas.open())
        #expect(ideas.screen == .question("q"))
        await ideas.yes("q")
        #expect(ideas.screen == .board)
        #expect(ideas.yours.first?.state == .yes)
    }

    /// Ari: "never bury anything". The answer that lit the row is what the board starts at.
    @Test func theBoardStartsAtTheNews() async {
        let waiting = (1...4).map { IdeasMine(id: "w\($0)", words: "one more \($0)") }
        let answered = IdeasMine(id: "no", words: "stars", state: .no, answer: "No.", unseen: true)
        let crowd = (0..<20).map { IdeasOther(id: "o\($0)", words: "leftover rice \($0)") }
        let league = IdeasOther(id: "league", words: "a chart", place: .no, answer: "No.", wanted: true, unseen: true)

        let ideas = await board(Service(IdeasPage(yours: waiting + [answered], others: crowd + [league])))
        #expect(ideas.opensAt == nil)
        #expect(await ideas.open())
        #expect(ideas.opensAt == "no")
        await ideas.saw(["no"])
        #expect(ideas.opensAt == "no", "reading it moves the page")
        ideas.leftBoard()
        #expect(await ideas.open())
        #expect(ideas.opensAt == "league", "the other answer hasn't been read")
        await ideas.saw(["league"])
        ideas.leftBoard()
        #expect(await ideas.open())
        #expect(ideas.opensAt == nil, "with no news it starts at the top")

        // Half-written words that don't find it don't hide it either.
        let wanted = await board(Service(IdeasPage(others: crowd + [league])))
        wanted.draft = "leftover rice"
        #expect(await wanted.open())
        #expect(wanted.opensAt == "league")
        await wanted.saw(["league"])
        #expect(wanted.sections.ideas.contains { $0.id == "league" }, "it went while they looked at it")
        wanted.leftBoard()
        #expect(!wanted.sections.ideas.contains { $0.id == "league" })

        // Somebody else's news is nobody's reason to move the page.
        let looking = await board(Service(IdeasPage(others: crowd + [IdeasOther(id: "x", words: "x", unseen: true)])))
        #expect(await looking.open())
        #expect(looking.opensAt == nil)
    }

    /// Two answers far apart, or one behind a question, are each still news until they've been read.
    @Test func moreNewsStaysNewsUntilItIsRead() async {
        let crowd = (0..<20).map { IdeasOther(id: "o\($0)", words: "leftover rice \($0)") }
        let noes = ["a", "b"].map { IdeasOther(id: $0, words: "a chart", place: .no, answer: "No.", wanted: true, unseen: true) }
        let service = Service(IdeasPage(others: crowd + noes))
        let wanted = await board(service)
        wanted.draft = "leftover rice"
        #expect(await wanted.open())
        #expect(wanted.sections.ideas.filter { $0.place == .no }.map(\.id) == ["a", "b"])
        await wanted.saw(["a"])
        #expect(await service.seen == [IdeasSeen(id: "a", state: "no")])
        #expect(wanted.hasUnseen)
        #expect(await wanted.open())
        #expect(wanted.opensAt == "b")

        let question = IdeasMine(id: "q", words: "a hat", state: .asked, unseen: true)
        let no = IdeasMine(id: "no", words: "stars", state: .no, answer: "No.", unseen: true)
        for leaves in ["not now", "yes"] {
            let ideas = await board(Service(IdeasPage(yours: [question, no])))
            #expect(await ideas.open())
            #expect(ideas.opensAt == nil)
            await ideas.saw(["q"])
            if leaves == "yes" { await ideas.yes("q") } else { ideas.backToBoard() }
            #expect(ideas.screen == .board)
            #expect(ideas.opensAt == "no", "after \(leaves) the board doesn't start at the other answer")
            #expect(ideas.yours.filter(\.unseen).map(\.id) == ["no"], "after \(leaves)")
        }

        let reworded = await board(Service(IdeasPage(yours: [question, no])))
        reworded.changeWords("q")
        #expect(reworded.opensAt == nil)
        reworded.draft = "a red hat"
        await reworded.send()
        #expect(reworded.screen == .board)
        #expect(reworded.opensAt == "no", "after new words the board doesn't start at the other answer")
    }

    /// What somebody does themselves is no news to them. What comes back with it is.
    @Test func onlyAnAnswerIsNewsAfterAYesOrAWant() async {
        let question = IdeasMine(id: "q", words: "a hat", state: .asked, answer: "A tall one.", unseen: true)
        let yes = Service(IdeasPage(yours: [question]))
        let said = await board(yes)
        await said.yes("q")
        #expect(!said.hasUnseen)
        #expect(await yes.seen == [IdeasSeen(id: "q", state: "yes")])
        await said.refresh()
        #expect(!said.hasUnseen, "their own yes is news once the page loads again")

        let more = Service(IdeasPage(yours: [question]))
        let told = await board(more)
        await more.replyNext("It's on its way already.")
        await told.yes("q")
        #expect(told.hasUnseen)

        let gold = IdeasOther(id: "gold", words: "a gold one", answer: "We like it.", unseen: true)
        let want = Service(IdeasPage(others: [gold]))
        let wants = await board(want)
        await wants.want("gold", true)
        #expect(!wants.hasUnseen, "wanting one is news")
        #expect(await want.seen == [IdeasSeen(id: "gold", state: "idea")])
        await wants.refresh()
        #expect(!wants.hasUnseen, "wanting one is news once the page loads again")

        let later = Service(IdeasPage(others: [gold]))
        let hears = await board(later)
        await later.replyNext("It's being built.")
        await hears.want("gold", true)
        #expect(hears.hasUnseen, "an answer that came with the want is lost")

        let down = Service(IdeasPage(others: [gold]))
        let fails = await board(down)
        await down.set(down: true)
        await fails.want("gold", true)
        #expect(!fails.hasUnseen)
        #expect(fails.others == [gold], "a want that didn't go through left something behind")
    }

    /// The answer to one they wanted is on its row until they leave, not behind a tap.
    @Test func anAnswerToOneTheyWantedIsOnItsRow() async {
        let ideas = await board(Service(IdeasPage(others: [IdeasOther(id: "o", words: "a hat", answer: "It's next.", wanted: true, unseen: true)])))
        #expect(await ideas.open())
        #expect(ideas.isNews(ideas.others[0]))
        await ideas.saw(["o"])
        #expect(ideas.isNews(ideas.others[0]), "it went while they read it")
        ideas.leftBoard()
        #expect(!ideas.isNews(ideas.others[0]))
    }

    /// They read the question and closed the page. The dot is for the other answer, so the row says and opens that one.
    @Test func aQuestionTheyveReadLetsWhatIsNewComeFirst() async {
        let question = IdeasMine(id: "q", words: "a hat", state: .asked, drawing: IdeasDrawing(screen: "q", says: "a hat"))
        let ideas = await board(Service(IdeasPage(yours: [question, IdeasMine(id: "no", words: "stars", state: .no, answer: "No.", unseen: true)])))
        #expect(ideas.news == "There's an answer")
        #expect(await ideas.open())
        #expect(ideas.screen == .board)
        #expect(ideas.opensAt == "no")
        await ideas.saw(["no"])
        #expect(ideas.news == "There's a drawing of your idea")
        #expect(await ideas.open())
        #expect(ideas.screen == .question("q"))
    }

    @Test func anAnswerStaysOnItsRowWhenTheyStopWantingIt() async {
        let gold = IdeasOther(id: "gold", words: "a gold one", answer: "We like it.", wanted: true, unseen: true)
        for isRead in [true, false] {
            let ideas = await board(Service(IdeasPage(others: [gold])))
            #expect(await ideas.open())
            if isRead { await ideas.saw(["gold"]) }
            await ideas.want("gold", false)
            #expect(ideas.isNews(ideas.others[0]), "it folded away while they looked at it")
            ideas.leftBoard()
            #expect(!ideas.isNews(ideas.others[0]))
        }
        // One they never wanted doesn't open by itself.
        let looking = await board(Service(IdeasPage(others: [IdeasOther(id: "x", words: "x", answer: "We like it.", unseen: true)])))
        await looking.saw(["x"])
        #expect(!looking.isNews(looking.others[0]))
    }

    /// Two questions: the one they said "Not now" to doesn't keep the other from opening.
    @Test func aQuestionTheyHaventMetOpensFirst() async {
        let ideas = await board(Service(IdeasPage(yours: ["a", "b"].map { IdeasMine(id: $0, words: "a hat", state: .asked, unseen: true) })))
        #expect(await ideas.open())
        #expect(ideas.screen == .question("a"))
        await ideas.saw(["a"])
        ideas.backToBoard()
        #expect(ideas.opensAt == "b")
        #expect(await ideas.open())
        #expect(ideas.screen == .question("b"))
    }

    @Test func aFinishedIdeaOpensWhereItIsAndIsFramedOnce() async {
        var shown: [String] = []
        let service = Service(IdeasPage(yours: [Self.brick]))
        let ideas = await board(service) { shown.append($0) }
        #expect(ideas.news == "It's in: put a brick on the wheel")
        #expect(await ideas.open() == false)
        #expect(shown == ["wheel.brick"])
        #expect(ideas.landing?.isYours == true)
        ideas.left("wheel.brick")
        #expect(ideas.landing == nil)
        #expect(ideas.news == nil)
        #expect(await service.seen == [IdeasSeen(id: "brick", state: "in")])
        #expect(await ideas.open())
    }

    @Test func acknowledgementKeepsTheStatesTheServiceSent() async throws {
        let page = try JSONDecoder().decode(IdeasPage.self, from: Data("""
        {"yours":[{"id":"a","words":"a","state":"kept","unseen":true},
                  {"id":"b","words":"b","state":"deciding","unseen":true}],
         "others":[{"id":"c","words":"c","place":"building","unseen":true}]}
        """.utf8))
        let service = Service(page)
        let ideas = await board(service)
        await ideas.saw(["a", "b", "c"])
        #expect(await service.seen == [IdeasSeen(id: "a", state: "kept"),
                                       IdeasSeen(id: "b", state: "deciding"),
                                       IdeasSeen(id: "c", state: "building")])
    }

    @Test func somebodyWhoNeverAskedGetsNoFrame() async {
        let ideas = await board(Service(IdeasPage(others: [IdeasOther(id: "o", words: "a hat", place: .in, spot: "hat")]))) { _ in }
        await ideas.show("o")
        #expect(ideas.landing == nil)
    }

    @Test func aNewThingsLineIsMetOnceAndGoesWhenYouLeave() async {
        let new = IdeasNew(id: "gold", spot: "wheel.gold", name: "the gold one")
        let service = Service(IdeasPage(new: new))
        let ideas = await board(service)
        await ideas.met(new)
        #expect(await service.seen == [IdeasSeen(id: "gold", state: "in")])
        #expect(ideas.page?.new == new)
        ideas.left(new)
        #expect(ideas.page?.new == nil)
    }

    @Test func aFailedSendKeepsTheWordsAndIsTheSameIdeaNextTime() async {
        let service = Service(IdeasPage())
        let ideas = await board(service)
        ideas.draft = "  a hat "
        await service.set(down: true)
        await ideas.send()
        #expect(ideas.failure == .send)
        #expect(ideas.draft == "  a hat ")
        await service.set(down: false)
        await ideas.send()
        #expect(ideas.failure == nil)
        #expect(ideas.draft.isEmpty)
        let sent = await service.sent
        #expect(sent.map(\.words) == ["a hat", "a hat"])
        #expect(Set(sent.map(\.id)).count == 1)
        #expect(ideas.yours.map(\.words) == ["a hat"])
    }

    @Test func changingYourWordsHandsYourOtherWritingBack() async {
        let ideas = await board(Service(IdeasPage(yours: [IdeasMine(id: "q", words: "a hat", state: .asked)])))
        ideas.draft = "something else"
        ideas.changeWords("q")
        #expect(ideas.draft == "a hat")
        // Closing the page and coming back finds it as it was left.
        #expect(await ideas.open())
        #expect(ideas.screen == .rewording("q"))
        ideas.draft = "a tall hat"
        await ideas.send()
        #expect(ideas.yours.map(\.words) == ["a tall hat"])
        #expect(ideas.draft == "something else")
    }

    @Test func aPageAskedForBeforeAChangeNeverUndoesIt() async {
        let service = Service(IdeasPage(others: [Self.gold]))
        let ideas = await board(service)
        await service.onLoad { await ideas.want("gold", true) }
        await ideas.refresh()
        #expect(ideas.others.first?.wanted == true)
        // It ends by loading the page itself, so this load can't wait for the end of it.
        await service.onLoad {
            Task { await ideas.takeAllBack() }
            for _ in 0..<600 where await service.page.others.contains(where: \.wanted) { try? await Task.sleep(for: .milliseconds(50)) }
        }
        await ideas.refresh()
        #expect(ideas.others.allSatisfy { !$0.wanted })
        #expect(!ideas.hasSomethingToTakeBack)
    }

    @Test func anEditAfterALostReplyIsStillOneIdea() async {
        let service = Service(IdeasPage())
        let ideas = await board(service)
        ideas.draft = "a hat"
        await service.loseReply()
        await ideas.send()
        #expect(ideas.failure == .send)
        ideas.draft = "a red hat"
        await ideas.send()
        #expect(ideas.draft.isEmpty)
        #expect(await service.page.yours.map(\.words) == ["a red hat"])
        #expect(ideas.yours.map(\.words) == ["a red hat"])
    }

    @Test func anEditAfterALostReplyReplacesEveryPartOfIt() async throws {
        let service = Service(IdeasPage())
        let ideas = await board(service)
        ideas.draft = "a hat and a scarf"
        await service.loseReply()
        await ideas.send()
        await service.split(try #require(await service.sent.first?.id), into: ["a hat", "and a scarf"])
        await ideas.refresh()
        #expect(ideas.yours.count == 2)
        ideas.draft = "a red hat"
        await ideas.send()
        #expect(await service.page.yours.map(\.words) == ["a red hat"])
        #expect(ideas.yours.map(\.words) == ["a red hat"])
        #expect(await service.sent.count == 1)
    }

    @Test func wordsPutBackAfterTwoLostRepliesAreWhatsOnTheBoard() async {
        let service = Service(IdeasPage())
        let ideas = await board(service)
        for words in ["a hat", "a red hat"] {
            ideas.draft = words
            await service.loseReply()
            await ideas.send()
            #expect(ideas.failure == .send)
        }
        ideas.draft = "a hat"
        await ideas.send()
        #expect(await service.page.yours.map(\.words) == ["a hat"])
        #expect(ideas.yours.map(\.words) == ["a hat"])
    }

    /// The page shows the first one arrived, so what they write next is another idea.
    @Test func aRefusedEditAfterALostReplyLeavesTheFirstAlone() async {
        let service = Service(IdeasPage())
        let ideas = await board(service)
        ideas.draft = "a hat"
        await service.loseReply()
        await ideas.send()
        ideas.draft = String(repeating: "a very tall hat ", count: 200)
        await ideas.send()
        #expect(ideas.problem == "That's too long.")
        ideas.draft = "a tall hat"
        await ideas.send()
        #expect(ideas.yours.map(\.words) == ["a tall hat", "a hat"])
        #expect(await service.page.yours.count == 2)
    }

    @Test func whatWasTakenOffThePaperIsNeverSentAgain() async {
        let service = Service(IdeasPage())
        await service.set(down: true)
        let ideas = await board(service)
        ideas.draft = "a hat"
        ideas.photo = Data([1])
        await ideas.send()
        await service.set(down: false)
        ideas.photo = nil
        await ideas.send()
        #expect(await service.sent.map(\.photo) == [Data([1]), nil])
        #expect(ideas.yours.map(\.words) == ["a hat"])

        await service.set(down: true)
        ideas.draft = "my secret"
        await ideas.send()
        await service.set(down: false)
        ideas.draft = "a scarf"
        await ideas.send()
        #expect(await service.sent.map(\.words) == ["a hat", "a hat", "my secret", "a scarf"])
        #expect(ideas.yours.map(\.words) == ["a scarf", "a hat"])
    }

    @Test(arguments: [true, false]) func anIdeaTakenBackCanBeSentAgain(_ takesAllBack: Bool) async throws {
        let service = Service(IdeasPage())
        let ideas = await board(service)
        ideas.draft = "a hat"
        await service.loseReply()
        await ideas.send()
        await ideas.refresh()
        let id = try #require(ideas.yours.first?.id)
        if takesAllBack { await ideas.takeAllBack() } else { await ideas.takeDown(id) }
        #expect(ideas.yours.isEmpty)
        ideas.draft = "a hat"
        await ideas.send()
        #expect(ideas.failure == nil)
        #expect(ideas.yours.map(\.words) == ["a hat"])
    }

    @Test func oneSendThatBecomesTwoIdeasShowsBoth() async {
        let service = Service(IdeasPage())
        let ideas = await board(service)
        ideas.readTime = .milliseconds(20)
        await service.readNext(into: ["a hat", "a scarf"])
        ideas.draft = "a hat and a scarf"
        await ideas.send()
        // The paper sticking to the board must not stop it.
        if let id = ideas.justSent { ideas.stuck(id) }
        for _ in 0..<500 where ideas.yours.count < 2 { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(ideas.yours.map(\.words) == ["a hat", "a scarf"])
    }

    @Test func anEditAfterALostReplyAndAnAnswerIsAnIdeaOfItsOwn() async {
        let service = Service(IdeasPage())
        let ideas = await board(service)
        ideas.draft = "a hat"
        await service.loseReply()
        await ideas.send()
        await service.refuse("That one has its answer.")
        ideas.draft = "a red hat"
        await ideas.send()
        #expect(ideas.failure == nil)
        #expect(await service.page.yours.map(\.words) == ["a red hat", "a hat"])
    }

    @Test func sendingBeforeTheBoardLoadsStillLoadsIt() async {
        let service = Service(IdeasPage(others: [Self.gold]))
        await service.set(down: true)
        let ideas = await board(service)
        #expect(ideas.didNotLoad && ideas.needsLoad)
        await service.set(down: false)
        ideas.draft = "a hat"
        await ideas.send()
        #expect(!ideas.needsLoad)
        #expect(ideas.yours.map(\.words) == ["a hat"])
        #expect(ideas.others.map(\.id) == ["gold"])
    }

    @Test func wantingIsUndoneWhenItDoesntGoThrough() async {
        let service = Service(IdeasPage(others: [Self.gold]))
        let ideas = await board(service)
        await service.set(down: true)
        await ideas.want("gold", true)
        #expect(ideas.others == [Self.gold])
        #expect(ideas.failure == .idea("gold"))
        await service.set(down: false)
        await ideas.want("gold", true)
        #expect(ideas.others.first?.count == 2)
        await ideas.want("gold", false)
        #expect(ideas.others.first?.count == nil)
    }

    @Test func aReportHidesItAndOursCantBeReported() async {
        let ideas = await board(Service(IdeasPage(others: [Self.gold, IdeasOther(id: "ours", words: "a hat", canReport: false)])))
        await ideas.report("gold")
        await ideas.report("ours")
        #expect(ideas.others.map(\.id) == ["ours"])
    }

    @Test func aReportThatDoesntGoThroughPutsItBack() async {
        let service = Service(IdeasPage(others: [Self.gold]))
        let ideas = await board(service)
        await service.set(down: true)
        await ideas.report("gold")
        #expect(ideas.others == [Self.gold])
        #expect(ideas.failure == .idea("gold"))
    }

    @Test func takingBackEverythingLeavesNothingOfTheirs() async {
        let ideas = await board(Service(IdeasPage(yours: [Self.brick], others: [Self.gold])))
        await ideas.takeAllBack()
        #expect(ideas.yours.isEmpty)
        #expect(!ideas.hasSomethingToTakeBack)
    }

    @Test func onlyIdeasYouSentAreYoursToTakeBack() async {
        let ideas = await board(Service(IdeasPage(others: [IdeasOther(id: "gold", words: "a gold one", wanted: true)])))
        #expect(!ideas.hasSomethingToTakeBack)
    }

    @Test func partsAnAppLeavesOutDontShow() async {
        let drawing = IdeasDrawing(screen: "s", says: "a hat")
        let ideas = await board(Service(IdeasPage(yours: [IdeasMine(id: "q", words: "a hat", state: .asked, drawing: drawing)], others: [Self.gold])), parts: [])
        #expect(ideas.others.isEmpty)
        #expect(ideas.drawing(drawing) == nil)
        #expect(ideas.news == "There's an answer")
        #expect(ideas.beforeSend == "Only we see your idea. Anthropic's AI reads it first.")
        #expect(ideas.words.beforeSend(board: true, readBy: ["Anthropic"]) == "Everyone can see your idea, without your name. Anthropic's AI reads it first.")
    }

    @Test func aNewThingIsNamedOnlyWhereTheAppShowsWhatOthersAskedFor() async {
        let brick = IdeasNew(id: "brick", spot: "wheel.brick", name: "the brick")
        #expect(await board(Service(IdeasPage(new: brick))).new(at: "wheel.brick") == brick)
        #expect(await board(Service(IdeasPage(new: brick))).new(at: "hats") == nil)
        #expect(await board(Service(IdeasPage(new: brick)), parts: []).new(at: "wheel.brick") == nil)
    }

    @Test func aCrowdedBoardIsCutUntilWritingFindsTheRest() {
        let crowd = (0..<40).map { IdeasOther(id: "\($0)", words: $0 == 30 ? "a sparkly unicorn" : "idea number \($0)", wanted: $0 == 35) }
        let sections = IdeasSections(yours: [], others: crowd)
        #expect(sections.showing("").ideas.count == IdeasSections.limit + 1)
        #expect(sections.showing("").isCut)
        #expect(sections.showing("unicorns").ideas.isEmpty == false)
        #expect(sections.showing("a unicorn please").ideas.map(\.id) == ["30"])
        let short = IdeasSections(yours: [], others: Array(crowd.prefix(5)))
        #expect(short.showing("unicorn") == short)
    }

    /// A page with more than it can show, and one idea only a search finds.
    private static func big(_ left: IdeasOther) async -> Service {
        let service = Service(IdeasPage(others: (0..<20).map { IdeasOther(id: "\($0)", words: "idea number \($0)") }))
        await service.leaveOut([left])
        return service
    }

    @Test func writingFindsAndWantsAnIdeaThePageLeftOut() async {
        // The phone's own match wouldn't pick this one, because its words were taken back.
        let service = await Self.big(IdeasOther(id: "hat", words: nil, line: "Every poo gets a hat."))
        let ideas = await board(service)
        #expect(await service.searches.isEmpty)
        ideas.draft = "something for its head"
        await ideas.find()
        #expect(ideas.sections.ideas.map(\.id) == ["hat"])
        await ideas.want("hat", true)
        #expect(ideas.others.first { $0.id == "hat" }?.wanted == true)
        await ideas.find()
        #expect(await service.searches == ["something for its head"])
        ideas.draft = ""
        #expect(ideas.sections.isCut)
    }

    @Test func aSearchNeverBringsBackAnIdeaReportedWhileItLooked() async {
        let service = await Self.big(IdeasOther(id: "hat", words: "a hat"))
        let ideas = await board(service)
        ideas.draft = "a hat"
        await ideas.find()
        ideas.draft = "a top hat"
        await service.onFind { await ideas.report("hat") }
        await ideas.find()
        #expect(!ideas.others.contains { $0.id == "hat" })
    }

    @Test func aSearchNeverBringsBackAnIdeaWhoseReportWasOnItsWay() async {
        let service = await Self.big(IdeasOther(id: "hat", words: "a hat"))
        let ideas = await board(service)
        ideas.draft = "a hat"
        await ideas.find()
        ideas.draft = "a top hat"
        // The report starts first. Unless the search waits for it, it finishes while the search looks.
        await service.holdReport()
        let reporting = Task { await ideas.report("hat") }
        for _ in 0..<3000 where ideas.others.contains(where: { $0.id == "hat" }) { try? await Task.sleep(for: .milliseconds(10)) }
        await service.onFind { await reporting.value }
        await ideas.find()
        #expect(!ideas.others.contains { $0.id == "hat" })
    }

    @Test func aSearchKeepsThePageThatLoadedWhileItLooked() async {
        let service = await Self.big(IdeasOther(id: "hat", words: "a hat"))
        let ideas = await board(service)
        ideas.draft = "a hat"
        await service.onFind {
            await service.set(IdeasPage(others: [Self.gold], more: true))
            await ideas.refresh()
        }
        await ideas.find()
        #expect(ideas.others.map(\.id) == ["gold", "hat"])
    }

    @Test func aSearchThatFailsLeavesWhatTheLastOneFound() async {
        let service = await Self.big(IdeasOther(id: "hat", words: "a hat"))
        let ideas = await board(service)
        ideas.draft = "a hat"
        await ideas.find()
        await service.failSearches()
        await ideas.refresh()
        #expect(ideas.sections.ideas.map(\.id) == ["hat"])
    }

    @Test func aWholePageIsNeverSearchedFor() async {
        let service = Service(IdeasPage(others: [Self.gold]))
        let ideas = await board(service)
        ideas.draft = "a hat"
        await ideas.find()
        #expect(await service.searches.isEmpty)
    }

    @Test func onlyANoYouWantedIsShown() {
        let sections = IdeasSections(yours: [Self.brick], others: [
            IdeasOther(id: "n", words: "x", place: .no, answer: "It would cost too much."), IdeasOther(id: "w", words: "y", place: .no, answer: "It would cost too much.", wanted: true),
        ])
        #expect(sections.ideas.map(\.id) == ["w"])
        #expect(sections.waiting.isEmpty)
        #expect(sections.arrived.map(\.id) == ["brick"])
    }
}

@Suite struct IdeasPaperTests {
    @Test(arguments: [320.0, 440, 744, 992, 1300])
    func aWidePapersLowCornerStaysOffTheWordsUnderIt(width: Double) {
        let drop = sin(-IdeasPaper.tilt(width: width).radians) * width / 2
        #expect(drop > 1.5 && drop <= 2.2, "still crooked, and never far down")
    }
}

@MainActor @Suite struct IdeasReinsTests {
    @Test func anAgentSendsWantsAndTakesBack() async throws {
        let service = Service(IdeasPage(others: [IdeasTests.gold]))
        let ideas = await board(service)
        ideas.draft = "what the person was writing"
        let session = ReinsSession(ideas)
        #expect(session.ls().actions.map(\.name).sorted() == ["report", "send", "want"])
        _ = await session.perform("send", input: ["words": "a hat"])
        #expect(ideas.yours.map(\.words) == ["a hat"])
        #expect(ideas.draft == "what the person was writing")
        let id = try #require(ideas.yours.first?.id)
        _ = await session.perform("changeWords", input: ["id": .string(id), "words": "a tall hat"])
        #expect(ideas.yours.map(\.words) == ["a tall hat"])
        #expect(ideas.draft == "what the person was writing")
        _ = await session.perform("want", input: ["id": "gold", "on": true])
        #expect(ideas.others.first?.wanted == true)
        _ = await session.perform("takeDown", input: ["id": .string(id)])
        #expect(ideas.yours.isEmpty)
    }
}
