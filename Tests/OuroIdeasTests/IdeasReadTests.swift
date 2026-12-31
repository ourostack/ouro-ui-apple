#if os(macOS)
import AppKit
import OuroHX
import SwiftUI
import Testing
@testable import OuroIdeas

/// The real board in a window, where only what has been on screen is read. Its service hears a "seen" half a second
/// late, and never hears one that was stopped on its way.
@MainActor @Suite(.serialized) struct IdeasReadTests {
    private func open(_ page: IdeasPage, height: CGFloat = 700, picturesAfter: Duration = .zero, writing: String = "") async -> (Ideas, Service, NSWindow) {
        let service = Service(page)
        await service.see(after: .milliseconds(500))
        await service.losePictures(after: picturesAfter)
        let ideas = await board(service)
        #expect(await ideas.open())
        ideas.draft = writing
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 390, height: height), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: IdeasBoard(ideas).ouroTheme(.pearl))
        window.layoutIfNeeded()
        return (ideas, service, window)
    }

    private func heard(_ service: Service, _ seen: IdeasSeen) async -> Bool {
        for _ in 0..<300 {
            if await service.seen.contains(seen) { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    static let question = IdeasMine(id: "q", words: "a hat", state: .asked, line: "A tall one.", unseen: true, canChange: true)

    @Test(arguments: ["yes", "new words", "not now", "closing it"])
    func aQuestionIsReadHoweverTheyLeaveIt(_ leaves: String) async {
        let (ideas, service, window) = await open(IdeasPage(yours: [Self.question]))
        defer { window.close() }
        #expect(await heard(service, IdeasSeen(id: "q", state: "asked")))
        switch leaves {
        case "yes": await ideas.yes("q")
        case "new words":
            ideas.changeWords("q")
            ideas.draft = "a red hat"
            await ideas.send()
        case "not now": ideas.backToBoard()
        default: window.contentView = nil
        }
        await ideas.refresh()
        #expect(!ideas.hasUnseen)
    }

    /// Its drawing is what's asked about, so it isn't read before the drawing, or the words that stand in for it, is there.
    @Test(arguments: [true, false]) func aQuestionIsReadOnceItsDrawingIsThere(_ stays: Bool) async {
        let drawn = IdeasMine(id: "q", words: "a hat", state: .asked, drawing: IdeasDrawing(screen: "q.png", says: "a hat"), unseen: true)
        let (ideas, service, window) = await open(IdeasPage(yours: [drawn]), picturesAfter: .seconds(3))
        defer { window.close() }
        try? await Task.sleep(for: .seconds(1))
        #expect(ideas.hasUnseen)
        if stays {
            #expect(await heard(service, IdeasSeen(id: "q", state: "asked")))
        } else {
            window.contentView = nil
            try? await Task.sleep(for: .seconds(4))
            #expect(ideas.hasUnseen, "they closed it before the drawing came")
        }
    }

    /// The second question's row is on screen, and its question isn't.
    @Test func aQuestionTheyWerentShownStaysNews() async {
        let (ideas, service, window) = await open(IdeasPage(yours: [Self.question, IdeasMine(id: "second", words: "a cap", state: .asked, unseen: true),
                                                                    IdeasMine(id: "no", words: "stars", state: .no, answer: "No.", unseen: true)]), height: 1000)
        defer { window.close() }
        #expect(await heard(service, IdeasSeen(id: "q", state: "asked")))
        ideas.backToBoard()
        #expect(await heard(service, IdeasSeen(id: "no", state: "no")))
        #expect(ideas.yours.filter(\.unseen).map(\.id) == ["second"])
    }

    /// It's in, and there's no answer, no newer version to get and nowhere to go.
    /// Writing narrows a long list to what matches, so news that doesn't match isn't in front of them until they stop.
    @Test func newsASearchHidesStaysNews() async {
        let news = [IdeasOther(id: "scarf", words: "a scarf", unseen: true), IdeasOther(id: "hat", words: "a hat", unseen: true)]
        let page = IdeasPage(others: news + (1...14).map { IdeasOther(id: "i\($0)", words: "number \($0)") })
        let (ideas, service, window) = await open(page, writing: "a hat")
        defer { window.close() }
        #expect(await heard(service, IdeasSeen(id: "hat", state: "idea")))
        #expect(await !service.seen.contains(IdeasSeen(id: "scarf", state: "idea")))
        ideas.draft = ""
        #expect(await heard(service, IdeasSeen(id: "scarf", state: "idea")))
    }

    @Test func newsWithNoWordsOfItsOwnCanBeRead() async {
        let (ideas, service, window) = await open(IdeasPage(yours: [IdeasMine(id: "in", words: "a hat", state: .in, unseen: true)]))
        defer { window.close() }
        #expect(await heard(service, IdeasSeen(id: "in", state: "in")))
        #expect(!ideas.hasUnseen)
    }

    @Test func anAnswerToOneTheyWantedIsReadWithoutATap() async {
        let wanted = IdeasOther(id: "o", words: "a hat", answer: "It's next.", wanted: true, unseen: true)
        let (ideas, service, window) = await open(IdeasPage(others: [wanted]))
        defer { window.close() }
        #expect(await heard(service, IdeasSeen(id: "o", state: "idea")))
        #expect(!ideas.hasUnseen)
    }
}
#endif
