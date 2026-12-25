#if os(macOS)
import AppKit
@testable import OuroHX
import SwiftUI
import Testing

/// Sending shows your own message, wherever you had scrolled to (`OuroMessageList`).
@MainActor @Suite(.serialized) struct MessageListEndTests {
    @Observable final class Chat {
        var words = (0..<40).map { "\($0): " + String(repeating: "a few more words ", count: $0 % 7 * 6 + 1) }
        var sent: Int?
    }

    struct Page: View {
        let chat: Chat
        var body: some View {
            OuroMessageList("Chat", sent: chat.sent) {
                ForEach(Array(chat.words.enumerated()), id: \.offset) { row in
                    OuroMessage(role: row.offset % 2 == 0 ? .user : .assistant) { Text(row.element) }
                }
            }
        }
    }

    /// A chat as Housesitter keeps it: your message waits, then is sent with a row under it that says it is being worked on,
    /// and the answer takes that row's place.
    @Observable final class Work {
        var waiting: String?
        var turn: Int?
        var working = false
    }
    struct WorkPage: View {
        let chat: Chat, work: Work
        var body: some View {
            OuroMessageList("Chat", sent: work.turn) {
                ForEach(Array(chat.words.enumerated()), id: \.offset) { row in
                    if row.offset % 2 == 0 {
                        OuroMessage(role: .user) { Text(row.element) } footer: { Text(work.working ? "Not read yet" : "Read").font(.footnote) }
                    } else {
                        OuroMessage(role: .assistant, name: "Ouro") { OuroMarkdown(row.element) }
                    }
                }
                if let waiting = work.waiting { OuroMessage(role: .user) { Text(waiting) }.pending(true) }
                if work.working { OuroMessage(role: .assistant, name: "Ouro", streaming: true) { Text("Has your message and is working on it").font(.subheadline) } }
            }
        }
    }

    /// The answer comes into view when it takes the place of the row that says it is being worked on. On a shut iPhone Duo
    /// it stayed below, under "Jump to latest", after 9 of 10 sends (Housesitter on 1.19.0, 2026-12-25).
    @Test(arguments: [DynamicTypeSize.large, .accessibility5], [0.7, 2])
    func anAnswerThatTakesTheWorkingRowsPlaceIsInView(size: DynamicTypeSize, seconds: Double) async throws {
        let chat = Chat(), work = Work()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 390, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: WorkPage(chat: chat, work: work).ouroTheme(.pearl).environment(\.dynamicTypeSize, size))
        try await settle(window, 0.5)
        let scroll = try #require(scroller(window.contentView!))
        for turn in 0..<5 {
            OuroListTrace.log("=== size \(size) seconds \(seconds) SEND \(turn)")
            (work.waiting, work.turn) = ("tell me in full", turn)
            try await settle(window, 0.3)
            OuroListTrace.log("TAKEN")
            chat.words.append("tell me in full")
            (work.waiting, work.turn, work.working) = (nil, nil, true)
            try await settle(window, seconds)
            #expect(abs(left(scroll)) < 40, "send \(turn): your message is \(left(scroll)) points from the end")
            OuroListTrace.log("ANSWER")
            chat.words.append("Here is **all** of it.\n\n- " + String(repeating: "The dough is resting. ", count: 6) + "\n- The oven is warm.\n\n" + reply + reply)
            work.working = false
            try await settle(window, 1.5)
            OuroListTrace.log("LEFT \(left(scroll))")
            #expect(abs(left(scroll)) < 40, "send \(turn): the answer is \(left(scroll)) points from the end")
        }
    }

    private func scroller(_ view: NSView) -> NSScrollView? {
        (view as? NSScrollView) ?? view.subviews.lazy.compactMap { scroller($0) }.first
    }

    /// How far the newest message is from being in view.
    private func left(_ scroll: NSScrollView) -> CGFloat { (scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.maxY }

    private func settle(_ window: NSWindow, _ seconds: Double) async throws {
        for _ in 0..<Int(seconds * 50) { window.contentView?.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(20)) }
    }

    /// A wheel, as a person scrolls: a list may take back what is only set.
    private func scrollUp(_ scroll: NSScrollView, _ points: Int32, in window: NSWindow) async throws {
        for _ in 0..<points / 75 {
            let turn = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 75, wheel2: 0, wheel3: 0))
            scroll.scrollWheel(with: try #require(NSEvent(cgEvent: turn)))
            try await settle(window, 0.02)
        }
    }

    /// A long chat at its newest message.
    private func open(_ chat: Chat, _ size: DynamicTypeSize) async throws -> (NSWindow, NSScrollView) {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 390, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Page(chat: chat).ouroTheme(.pearl).environment(\.dynamicTypeSize, size))
        try await settle(window, 0.5)
        let scroll = try #require(scroller(window.contentView!))
        #expect(abs(left(scroll)) < 40, "it opens at the newest message")
        return (window, scroll)
    }

    private func send(_ chat: Chat) {
        chat.words.append("Will I lose my work if you restart it?")
        chat.sent = chat.words.count
    }

    private let reply = String(repeating: "It still has power. ", count: 20)

    /// When the reply comes, as points the scroll still has to go: on the way, or once it looks done but its spring
    /// hasn't stopped (#456).
    @Test(arguments: [DynamicTypeSize.large, .accessibility5], [nil, 800, 18, 4, 1] as [CGFloat?])
    func sendingShowsYourMessageWhereverYouWere(size: DynamicTypeSize, answeredWithin: CGFloat?) async throws {
        let chat = Chat()
        let (window, scroll) = try await open(chat, size)
        try await scrollUp(scroll, 1500, in: window)
        try await settle(window, 0.3)
        #expect(left(scroll) > 1000, "scrolled up, \(left(scroll)) to go")
        send(chat)
        if let answeredWithin {
            try await settle(window, 0.02)
            let start = ContinuousClock.now
            while left(scroll) > answeredWithin, start.duration(to: .now) < .seconds(5) { try await Task.sleep(for: .milliseconds(2)) }
            chat.words.append(reply)
        }
        try await settle(window, 1.5)
        #expect(abs(left(scroll)) < 40, "\(size), answered within \(answeredWithin ?? -1): \(left(scroll)) points from the end")
    }

    /// An answer that comes seconds after your message, once the list has settled, comes into view. On a shut iPhone Duo it
    /// stayed below, under "Jump to latest", after 9 of 10 sends (Housesitter on 1.19.0, 2026-12-25).
    @Test(arguments: [DynamicTypeSize.large, .accessibility5], [0.7, 2])
    func anAnswerThatComesLaterIsInView(size: DynamicTypeSize, seconds: Double) async throws {
        let chat = Chat()
        let (window, scroll) = try await open(chat, size)
        for turn in 0..<5 {
            send(chat)
            try await settle(window, seconds)
            #expect(abs(left(scroll)) < 40, "send \(turn): your message is \(left(scroll)) points from the end")
            chat.words.append(reply + reply)
            try await settle(window, 1.5)
            #expect(abs(left(scroll)) < 40, "send \(turn): the answer is \(left(scroll)) points from the end")
        }
    }

    /// The list is as tall as its messages, not as tall as a guess: at the end of a guess the chat rested on blank space
    /// until Ari dragged it (2026-12-24).
    @Test func theListIsAsTallAsItsMessages() async throws {
        let chat = Chat()
        chat.words = (0..<200).map { "\($0): " + String(repeating: "a few more words ", count: $0 % 9 == 4 ? 60 : $0 * 7 % 12) }
        let shown = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 390, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        shown.contentView = NSHostingView(rootView: Page(chat: chat).ouroTheme(.pearl))
        try await settle(shown, 0.5)
        let scroll = try #require(scroller(shown.contentView!))
        let rows = VStack(spacing: 0) { ForEach(Array(chat.words.enumerated()), id: \.offset) { row in OuroMessage(role: row.offset % 2 == 0 ? .user : .assistant) { Text(row.element) } } }
        let real = NSHostingView(rootView: rows.padding(.horizontal, 16).padding(.bottom, 16).frame(width: scroll.contentView.bounds.width).ouroTheme(.pearl)).fittingSize.height
        let guess = scroll.documentView?.frame.height ?? 0
        // Its end marker, and the space above that, are the few points more.
        #expect(abs(guess - real) < 20, "\(guess) points tall, and its messages take \(real)")
    }

    /// In a page that scrolls, it takes its messages' height: measuring its sides folded it to nothing (the gallery, 2026-12-25).
    @Test func inAPageThatScrollsItKeepsItsHeight() {
        let page = Page(chat: Chat()).frame(width: 390).fixedSize(horizontal: false, vertical: true).ouroTheme(.pearl)
        #expect(NSHostingView(rootView: page).fittingSize.height > 2000)
    }

    /// Messages that arrive after the chat opened still open it at the newest: it stayed at the oldest (the iPhone Duo's
    /// cover, 2026-12-25).
    @Test func messagesThatArriveLateOpenAtTheNewest() async throws {
        let chat = Chat(), all = chat.words
        chat.words = ["Getting your conversation"]
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 390, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Page(chat: chat).ouroTheme(.pearl))
        try await settle(window, 0.5)
        chat.words = all
        try await settle(window, 1)
        let scroll = try #require(scroller(window.contentView!))
        #expect(abs(left(scroll)) < 40, "\(left(scroll)) points from the end")
    }

    @Observable final class Room { var height: CGFloat = 500 }
    struct Card: View {
        let chat: Chat, room: Room
        var body: some View { Page(chat: chat).frame(height: room.height).frame(maxHeight: .infinity, alignment: .top) }
    }

    /// The keyboard takes room from a card that holds the chat, and the newest message stays in view (an open iPhone Duo,
    /// 2026-12-25).
    @Test(arguments: [0, 0.25, 0.5], [40, 120, 250] as [CGFloat])
    func theNewestMessageStaysAsTheRoomShrinks(seconds: Double, by: CGFloat) async throws {
        let chat = Chat(), room = Room()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 390, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Card(chat: chat, room: room).ouroTheme(.pearl))
        try await settle(window, 0.5)
        withAnimation(seconds == 0 ? nil : .spring(duration: seconds)) { room.height -= by }
        try await settle(window, 1.5)
        let scroll = try #require(scroller(window.contentView!))
        #expect(abs(left(scroll)) < 40, "\(left(scroll)) points from the end")
    }

    struct Notified: View {
        let chat: Chat
        var body: some View {
            ScrollViewReader { page in
                Page(chat: chat).onChange(of: chat.words.count) { page.scrollTo(20, anchor: .top) }
            }
        }
    }

    /// A tapped notification opens its message, not the newest, even when both arrive at once.
    @Test func aMessageTheAppJumpsToAsTheyArriveStaysInView() async throws {
        let chat = Chat(), all = chat.words
        chat.words = ["Getting your conversation"]
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 390, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Notified(chat: chat).ouroTheme(.pearl))
        try await settle(window, 0.5)
        chat.words = all
        try await settle(window, 1)
        let scroll = try #require(scroller(window.contentView!))
        #expect(left(scroll) > 200 && scroll.contentView.bounds.minY > 200, "at \(scroll.contentView.bounds.minY), \(left(scroll)) from the end")
    }

    /// A chat shorter than its room has blank space whatever it does, so it's never past its end.
    @Test func onlyAChatLongerThanItsRoomCanBePastItsEnd() {
        #expect(!OuroMessageMetrics.isPastEnd(offset: 0, container: 500, content: 68, topInset: 28))
        #expect(!OuroMessageMetrics.isPastEnd(offset: 6364, container: 500, content: 6864))
        #expect(OuroMessageMetrics.isPastEnd(offset: 6408, container: 500, content: 6864))
    }

    /// A scroll still aimed at the end from before "Jump to latest" folded away landed its height past it, and stayed
    /// there: 2 of 192 tries on a slowed Mac (2026-12-25).
    @Test func aListLeftPastItsEndGoesBackToIt() async throws {
        let (window, scroll) = try await open(Chat(), .large)
        try await settle(window, 0.5)
        let clip = scroll.contentView
        for past in [44, 20] as [CGFloat] {
            clip.scroll(to: CGPoint(x: 0, y: clip.bounds.minY + left(scroll) + past))
            #expect(left(scroll) < -10, "the test left it past its end")
            try await settle(window, 1)
            #expect(abs(left(scroll)) < 2, "left \(past) past, it rests at \(left(scroll))")
        }
    }

    @Test func aReplyDoesNotPullYouBackWhenYouScrolledAwayFromYourMessage() async throws {
        let chat = Chat()
        let (window, scroll) = try await open(chat, .large)
        send(chat)
        try await settle(window, 0.1)
        try await scrollUp(scroll, 750, in: window)
        chat.words.append(reply)
        try await settle(window, 1.5)
        #expect(left(scroll) > 400, "pulled back to \(left(scroll)) points from the end")
    }
}
#endif
