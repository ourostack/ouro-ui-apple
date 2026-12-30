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

    private func scroller(_ view: NSView) -> NSScrollView? {
        (view as? NSScrollView) ?? view.subviews.lazy.compactMap { scroller($0) }.first
    }

    /// How far the newest message is from being in view.
    private func left(_ scroll: NSScrollView) -> CGFloat { (scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.maxY }

    /// Lays the window out 50 times for each second. On a busy Mac a pass takes far longer than its 20 ms, so it stops once the
    /// seconds have passed and the list has rested for ten passes less than `within` points from its end. A list anywhere else
    /// gets every pass. So does one that must have stopped watching its end (`everyPass`).
    private func settle(_ window: NSWindow, _ seconds: Double, within: CGFloat = 40, everyPass: Bool = false) async throws {
        let start = ContinuousClock.now
        var rested = 0, last: CGFloat?
        for _ in 0..<Int(seconds * 50) {
            window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
            guard !everyPass, let scroll = window.contentView.flatMap(scroller) else { continue }
            let top = scroll.contentView.bounds.minY
            rested = top == last && abs(left(scroll)) < within ? rested + 1 : 0
            last = top
            if rested >= 10, start.duration(to: .now) >= .seconds(seconds) { return }
        }
    }

    /// A wheel, as a person scrolls: a list may take back what is only set.
    private func scrollUp(_ scroll: NSScrollView, _ points: Int32, in window: NSWindow) async throws {
        for _ in 0..<abs(points) / 75 {
            let turn = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: points < 0 ? -75 : 75, wheel2: 0, wheel3: 0))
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

    struct Sending: View {
        let chat: Chat, room: Room
        var body: some View {
            Card(chat: chat, room: room).onChange(of: chat.sent) { room.height += chat.sent == nil ? 30 : -30 }
        }
    }

    /// The message box grows by a line just after it sends and shrinks once the message is taken, so the end moves twice while the
    /// list goes to it. Your message, then the answer, still come into view (Housesitter, 2026-12-25).
    @Test(arguments: [0.02, 0.06, 0.1, 0.15, 0.2, 0.3, 0.4])
    func anAnswerComesIntoViewAsTheMessageBoxGrowsAndShrinks(taken: Double) async throws {
        let chat = Chat(), room = Room()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 390, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Sending(chat: chat, room: room).ouroTheme(.pearl))
        try await settle(window, 0.5)
        let scroll = try #require(scroller(window.contentView!))
        for turn in 1...4 {
            send(chat)
            try await settle(window, taken)
            chat.sent = nil
            chat.words.append("Has your message and is working on it")
            try await settle(window, 1.5)
            #expect(abs(left(scroll)) < 40, "send \(turn), taken after \(taken) s: \(left(scroll)) points from the end")
            chat.words[chat.words.count - 1] = reply
            try await settle(window, 0.5)
            #expect(abs(left(scroll)) < 40, "answer \(turn), taken after \(taken) s: \(left(scroll)) points from the end")
        }
    }

    /// Just after a send SwiftUI puts back the place the list had before it, with no finger on it, and it rested there with the
    /// answer out of view (Housesitter on 1.19.0, 2 of 60 sends, 2026-12-25). Timed by the clock: a busy Mac settles slowly.
    @Test(arguments: [0.02, 0.08, 0.16, 0.3, 0.6])
    func aJumpBackJustAfterASendDoesNotLeaveYouThere(after: Double) async throws {
        let chat = Chat(), room = Room()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 390, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Sending(chat: chat, room: room).ouroTheme(.pearl))
        try await settle(window, 0.5)
        let scroll = try #require(scroller(window.contentView!))
        let clip = scroll.contentView, before = clip.bounds.minY, sent = ContinuousClock.now
        send(chat)
        repeat { try await settle(window, 0.02) } while ContinuousClock.now - sent < .seconds(after)
        clip.scroll(to: CGPoint(x: 0, y: before))
        #expect(left(scroll) > 40, "the test moved it back")
        try await settle(window, 1.5)
        #expect(abs(left(scroll)) < 40, "moved back \(after) s after the send, it rests \(left(scroll)) points from the end")
        chat.sent = nil
        chat.words.append(reply)
        try await settle(window, 1)
        #expect(abs(left(scroll)) < 40, "then the answer came: \(left(scroll)) points from the end")
    }

    /// The app can take a message long after the list has come to rest at its end. The list had stopped watching by then, so a
    /// scroll lost at that moment would have left the answer out of view (#529).
    @Test(arguments: [0.02, 0.08, 0.3, 0.6])
    func aJumpBackAsALateMessageIsTakenDoesNotLeaveYouThere(after: Double) async throws {
        let chat = Chat(), room = Room()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 390, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Sending(chat: chat, room: room).ouroTheme(.pearl))
        try await settle(window, 0.5)
        let scroll = try #require(scroller(window.contentView!))
        let clip = scroll.contentView, before = clip.bounds.minY
        send(chat)
        try await settle(window, 3, everyPass: true)
        #expect(abs(left(scroll)) < 40, "it came to rest \(left(scroll)) points from the end")
        let taken = ContinuousClock.now
        chat.sent = nil
        chat.words.append("Has your message and is working on it")
        repeat { try await settle(window, 0.02) } while ContinuousClock.now - taken < .seconds(after)
        clip.scroll(to: CGPoint(x: 0, y: before))
        #expect(left(scroll) > 40, "the test moved it back")
        try await settle(window, 1.5)
        #expect(abs(left(scroll)) < 40, "moved back \(after) s after the message was taken, it rests \(left(scroll)) points from the end")
        chat.words[chat.words.count - 1] = reply
        try await settle(window, 1)
        #expect(abs(left(scroll)) < 40, "then the answer came: \(left(scroll)) points from the end")
    }

    @Test func aLateMessageBeingTakenDoesNotPullYouBackWhenYouScrolledUp() async throws {
        let chat = Chat()
        let (window, scroll) = try await open(chat, .large)
        send(chat)
        try await settle(window, 3, everyPass: true)
        try await scrollUp(scroll, 750, in: window)
        try await settle(window, 0.3)
        let place = scroll.contentView.bounds.minY
        #expect(left(scroll) > 400, "scrolled up, \(left(scroll)) to go")
        chat.sent = nil
        chat.words.append(reply)
        try await settle(window, 1.5)
        #expect(abs(scroll.contentView.bounds.minY - place) < 2, "it moved from \(place) to \(scroll.contentView.bounds.minY)")
    }

    /// It rests before it is there, starts over when the end moves, and gives up after three seconds away from it, so "Jump
    /// to latest" comes back. An answer that keeps growing is no reason to give up.
    @Test func aListThatCannotReachItsEndGivesUp() {
        let start = ContinuousClock.now
        func looks(_ short: [Bool], moving: Bool = false) -> [OuroWayToEnd.Step] {
            var way = OuroWayToEnd(away: start, last: 0)
            return short.enumerated().map { way.look(short: $1, top: moving ? CGFloat($0 + 1) : 0, at: start + .milliseconds(100 * ($0 + 1))) }
        }
        let rest = Array(repeating: OuroWayToEnd.Step.wait, count: 9) + [.there]
        #expect(looks(Array(repeating: false, count: 10)) == rest)
        #expect(looks([false, false, true] + Array(repeating: false, count: 10)) == [.wait, .wait, .again] + rest)
        #expect(looks(Array(repeating: true, count: 30)) == Array(repeating: .again, count: 29) + [.givenUp])
        #expect(!looks((0..<100).map { $0 % 3 != 0 }).contains(.givenUp))
        // A list that never stops moving: it waits, never rests, and still gives up.
        #expect(looks(Array(repeating: true, count: 30), moving: true) == Array(repeating: .wait, count: 29) + [.givenUp])
        #expect(looks(Array(repeating: false, count: 30), moving: true) == Array(repeating: .wait, count: 30))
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
            try await settle(window, 1, within: 2)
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

    @MainActor @Observable final class History {
        var rows = (100..<160).map { Row($0) }
        var hit: Int?
        /// How many rows go in each container of the app's, if it uses any.
        var group: Int?
        @ObservationIgnored var views: [Int: NSView] = [:]
    }

    struct Row: Identifiable {
        static let note = 3000
        /// A card's height, and whether it is in a message.
        var id: Int, card: CGFloat?, said: Bool
        init(_ id: Int, card: CGFloat? = nil, said: Bool = false) { (self.id, self.card, self.said) = (id, card, said) }
    }

    /// Says where its row is drawn.
    struct Mark: NSViewRepresentable {
        let id: Int, history: History
        func makeNSView(context: Context) -> NSView { NSView() }
        func updateNSView(_ view: NSView, context: Context) { history.views[id] = view }
    }

    struct Reading: View {
        let history: History, bar: CGFloat
        var composer: CGFloat = 0
        var body: some View {
            ScrollViewReader { page in
                OuroMessageList("Chat") {
                    if let group = history.group {
                        ForEach(Set(history.rows.map { $0.id / group }).sorted(), id: \.self) { day in
                            VStack(spacing: 0) {
                                Text("Day \(day)")
                                ForEach(history.rows.filter { $0.id / group == day }) { drawn($0) }
                            }
                        }
                    } else {
                        ForEach(history.rows) { drawn($0) }
                    }
                }
                .onChange(of: history.hit) { if let hit = history.hit { page.scrollTo(hit, anchor: .top) } }
            }
            .safeAreaInset(edge: .top, spacing: 0) { Color.gray.frame(height: bar) }
            .safeAreaInset(edge: .bottom, spacing: 0) { Color.gray.frame(height: composer) }
        }

        private func drawn(_ row: Row) -> some View {
            Group {
                if let card = row.card {
                    if row.said { OuroMessage { Color.blue.frame(height: card) } } else { Color.blue.frame(height: card) }
                } else if row.id == Row.note { OuroMessage(role: .system) { Text("Today") } } else {
                    OuroMessage(role: row.id % 2 == 0 ? .user : .assistant) { Text("\(row.id): " + String(repeating: "a few more words ", count: row.id % 7 * 6 + 1)) }
                }
            }
            .background { Mark(id: row.id, history: history) }
        }
    }

    /// How far a row is drawn below the bar.
    private func drawn(_ id: Int, _ history: History, _ bar: CGFloat, _ window: NSWindow) -> CGFloat? {
        guard let view = history.views[id], view.window === window, let content = window.contentView else { return nil }
        return content.bounds.height - view.convert(view.bounds, to: nil).maxY - bar
    }

    /// The row at the top of the view.
    private func reading(_ history: History, _ bar: CGFloat, _ window: NSWindow) throws -> Int {
        let tops = history.rows.compactMap { row in drawn(row.id, history, bar, window).map { (row.id, $0) } }
        return try #require(tops.last { $0.1 <= 0.5 }?.0)
    }

    /// The furthest a row is drawn from where it was, in every frame until the list has rested.
    private func strays(_ id: Int, _ history: History, _ bar: CGFloat, _ window: NSWindow, as change: () -> Void) async throws -> CGFloat {
        let was = try #require(drawn(id, history, bar, window))
        var most: CGFloat = 0
        // After Core Animation has taken the frame, which it does at order 2,000,000.
        let watch = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 3_000_000) { _, _ in
            MainActor.assumeIsolated { most = max(most, self.drawn(id, history, bar, window).map { abs($0 - was) } ?? .infinity) }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), watch, .commonModes)
        defer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), watch, .commonModes) }
        change()
        try await settle(window, 0.6)
        return most
    }

    private func open(_ history: History, bar: CGFloat, composer: CGFloat = 0, up: Int32, rest: Bool = true) async throws -> (NSWindow, NSScrollView) {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 390, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Reading(history: history, bar: bar, composer: composer).ouroTheme(.pearl))
        try await settle(window, 0.5)
        let scroll = try #require(scroller(window.contentView!))
        try await scrollUp(scroll, up, in: window)
        if rest { try await settle(window, 0.5) }
        return (window, scroll)
    }

    /// Whatever arrives, goes or grows, the row at the top of the view is drawn where it was in every frame (#874).
    @Test(arguments: [0, 50] as [CGFloat], [true, false])
    func nothingMovesTheRowBeingRead(bar: CGFloat, rest: Bool) async throws {
        let history = History()
        let (window, scroll) = try await open(history, bar: bar, up: 1500, rest: rest)
        #expect(left(scroll) > 1000)
        let read = try reading(history, bar, window)
        func below(_ rows: Int) -> Int { history.rows.firstIndex { $0.id == read }! + rows }
        let changes: [(String, () -> Void)] = [
            ("older messages load", { history.rows = (0..<100).map { Row($0) } + history.rows }),
            ("a new message comes", { history.rows.append(Row(160)) }),
            ("the next row goes", { history.rows.remove(at: below(1)) }),
            ("a card comes in under it", { history.rows.insert(Row(1000, card: 60), at: below(1)) }),
            ("the card grows", { history.rows[below(1)].card = 200 }),
            ("older messages go as the card shrinks", { history.rows[below(1)].card = 40; history.rows.removeFirst(50) }),
            ("one arrives above and one below at once", { history.rows.insert(Row(1001, card: 90), at: 0); history.rows.append(Row(161)) }),
        ]
        for (what, change) in changes {
            let most = try await strays(read, history, bar, window, as: change)
            #expect(most < 1, "\(what): row \(read) was drawn \(most) points away")
        }
    }

    /// A row that isn't a message fills the view as older ones load.
    @Test(arguments: [0, 50] as [CGFloat]) func aTallCardBeingReadStays(bar: CGFloat) async throws {
        let history = History()
        history.rows.append(Row(1000, card: 2000))
        let (window, _) = try await open(history, bar: bar, up: 750)
        #expect(try reading(history, bar, window) == 1000)
        let most = try await strays(1000, history, bar, window) { history.rows = (0..<100).map { Row($0) } + history.rows }
        #expect(most < 1, "it was drawn \(most) points away")
    }

    /// An app that loads older messages to show one of them still gets there, in the same update or just after.
    @Test(arguments: [0, 50] as [CGFloat], [true, false]) func aJumpToAnOlderMessageStillLandsOnIt(bar: CGFloat, atOnce: Bool) async throws {
        let history = History()
        let (window, _) = try await open(history, bar: bar, up: 1500)
        history.rows = (0..<100).map { Row($0) } + history.rows
        if !atOnce { try await settle(window, 0.1) }
        history.hit = 20
        try await settle(window, 1)
        let top = try #require(drawn(20, history, bar, window))
        #expect(abs(top) < 1, "message 20 is \(top) points from the top")
    }

    /// Messages in a container for each day, or all in one: older ones come into the day being read, then as a day of their own.
    @Test(arguments: [80, 1000]) func messagesInTheAppsOwnContainersStay(group: Int) async throws {
        let history = History()
        history.group = group
        let (window, scroll) = try await open(history, bar: 0, up: 1500)
        #expect(left(scroll) > 1000)
        let read = try reading(history, 0, window)
        for older in [80..<100, 0..<80] {
            let most = try await strays(read, history, 0, window) { history.rows = older.map { Row($0) } + history.rows }
            #expect(most < 1, "\(older) loaded: row \(read) was drawn \(most) points away")
        }
    }

    /// The tall row someone is far into goes, or comes back under a new id: what they could see under it stays.
    @Test(arguments: [false, true], [false, true]) func theRowUnderATallOneThatGoesStays(older: Bool, renamed: Bool) async throws {
        let history = History()
        history.rows.insert(Row(1000, card: 2000), at: 40)
        let (window, scroll) = try await open(history, bar: 0, up: 1500)
        let next = history.rows[41].id
        try await bring(next, to: 200, history, scroll, window)
        #expect(try reading(history, 0, window) == 1000)
        let under = try #require(drawn(next, history, 0, window))
        #expect((50..<400).contains(under), "it is \(under) points down")
        let most = try await strays(next, history, 0, window) {
            if renamed { history.rows[40] = Row(1001, card: 2000) } else { history.rows.remove(at: 40) }
            if older { history.rows = (0..<100).map { Row($0) } + history.rows }
        }
        #expect(most < 1, "row \(next) was drawn \(most) points away")
    }

    /// Scrolls until a row is drawn this far down.
    private func bring(_ id: Int, to place: CGFloat, _ history: History, bar: CGFloat = 0, _ scroll: NSScrollView, _ window: NSWindow) async throws {
        for _ in 0..<200 {
            let off = place - (try #require(drawn(id, history, bar, window)))
            guard abs(off) > 2 else { break }
            let turn = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(min(max(off, -75), 75)), wheel2: 0, wheel3: 0))
            scroll.scrollWheel(with: try #require(NSEvent(cgEvent: turn)))
            try await settle(window, 0.02)
        }
        try await settle(window, 0.5)
        #expect(abs(try #require(drawn(id, history, bar, window)) - place) < 10)
    }

    enum Loader: CaseIterable { case stays, goes, grows }

    /// A "Load earlier" row is first, with a day's heading over it when the app groups its messages. Older ones load under both.
    @Test(arguments: Loader.allCases, [nil, 10_000]) func olderMessagesThatLoadUnderALoadEarlierRowMoveNothing(loader: Loader, group: Int?) async throws {
        let history = History()
        history.group = group
        history.rows.insert(Row(1000, card: 44), at: 0)
        let (window, scroll) = try await open(history, bar: 0, up: 1500)
        try await bring(100, to: 40, history, scroll, window)
        let most = try await strays(100, history, 0, window) {
            history.rows.insert(contentsOf: (0..<50).map { Row($0) }, at: 1)
            if loader == .grows { history.rows[0].card = 90 }
            if loader == .goes { history.rows.removeFirst() }
        }
        #expect(most < 1, "it was drawn \(most) points away")
    }

    /// They load under a system note as well, and the message can be low in the view, just over the message box.
    @Test(arguments: [44, 250] as [CGFloat], [nil, 10_000]) func olderMessagesThatLoadUnderANoteMoveNothing(loader: CGFloat, group: Int?) async throws {
        let history = History()
        history.group = group
        history.rows.insert(contentsOf: [Row(1000, card: loader), Row(Row.note)], at: 0)
        let (window, scroll) = try await open(history, bar: 50, composer: 130, up: 1500)
        try await bring(1000, to: -4, history, bar: 50, scroll, window)
        let low = try #require(drawn(100, history, 50, window))
        #expect(low < 320, "message 100 is out of view")
        let most = try await strays(100, history, 50, window) { history.rows.insert(contentsOf: (0..<50).map { Row($0) }, at: 2) }
        #expect(most < 1, "it was drawn \(most) points away")
    }

    /// Nothing but a card shows under the row that older messages load under.
    @Test(arguments: [44, nil] as [CGFloat?]) func aCardStaysAsOlderMessagesLoadAboveIt(loader: CGFloat?) async throws {
        let history = History()
        history.rows.insert(contentsOf: [loader.map { Row(1001, card: $0) } ?? Row(Row.note), Row(1000, card: 2000)], at: 0)
        let (window, scroll) = try await open(history, bar: 0, up: 1500)
        try await bring(1000, to: 20, history, scroll, window)
        let most = try await strays(1000, history, 0, window) { history.rows.insert(contentsOf: (0..<50).map { Row($0) }, at: 1) }
        #expect(most < 1, "it was drawn \(most) points away")
    }

    /// The answer being read comes back finished, under a new id and at another height.
    @Test(arguments: [2040, 2000, 1500] as [CGFloat], [0, 1, 2]) func anAnswerThatIsReplacedStays(height: CGFloat, more: Int) async throws {
        let history = History()
        history.rows.append(Row(1000, card: 2000, said: true))
        if more == 1 { history.rows.append(Row(160)) }
        let (window, scroll) = try await open(history, bar: 0, up: 1500)
        try await bring(1000, to: -100, history, scroll, window)
        let was = try #require(drawn(1000, history, 0, window))
        history.rows[60] = Row(1001, card: height, said: true)
        if more == 2 { history.rows = (0..<100).map { Row($0) } + history.rows + [Row(161)] }
        try await settle(window, 0.6)
        let now = try #require(drawn(1001, history, 0, window))
        #expect(abs(now - was) < 1, "it is \(now - was) points away")
    }

    /// A message just over the message box is in view too.
    @Test func aMessageLowInTheViewStaysAsTheTallOneOverItGoes() async throws {
        let history = History()
        history.rows.insert(Row(1000, card: 2000, said: true), at: 40)
        let (window, scroll) = try await open(history, bar: 50, composer: 130, up: 1500)
        let next = history.rows[41].id
        try await bring(next, to: 290, history, bar: 50, scroll, window)
        let most = try await strays(next, history, 50, window) { history.rows.remove(at: 40) }
        #expect(most < 1, "row \(next) was drawn \(most) points away")
    }

    /// A tall card in the app's container goes, which the list sees only as a gap that closes.
    @Test(arguments: [100, 1800] as [CGFloat], [false, true]) func aCardThatGoesFromTheAppsContainerLeavesTheNextInView(into: CGFloat, older: Bool) async throws {
        let history = History()
        history.group = 10_000
        history.rows.insert(Row(1000, card: 2000), at: 30)
        let (window, scroll) = try await open(history, bar: 0, up: 1500)
        try await bring(1000, to: -into, history, scroll, window)
        let next = history.rows[31].id, was = try #require(drawn(next, history, 0, window))
        history.rows.remove(at: 30)
        if older { history.rows = (0..<100).map { Row($0) } + history.rows }
        try await settle(window, 0.6)
        let now = try #require(drawn(next, history, 0, window))
        #expect(abs(now - (into == 100 ? 0 : was)) < 1, "row \(next) went from \(was) to \(now)")
    }

    /// A tall row that fills the view goes, and what came after it takes its place.
    @Test(arguments: [100, 900] as [CGFloat], [false, true]) func aTallRowThatGoesLeavesTheNextInView(into: CGFloat, older: Bool) async throws {
        let history = History()
        history.rows.insert(Row(1000, card: 2000), at: 40)
        let (window, scroll) = try await open(history, bar: 0, up: 1500)
        try await bring(1000, to: -into, history, scroll, window)
        let next = history.rows[41].id
        history.rows.remove(at: 40)
        if older { history.rows = (0..<100).map { Row($0) } + history.rows }
        try await settle(window, 0.6)
        let top = try #require(drawn(next, history, 0, window))
        #expect(abs(top) < 1, "row \(next) is \(top) points from the top")
    }

    /// The list can't see a card in the app's own container, but what someone reads in it stays where it is.
    @Test func aCardInTheAppsContainerStaysAsItGrows() async throws {
        let history = History()
        history.group = 10_000
        history.rows.insert(Row(1000, card: 100), at: 30)
        let (window, scroll) = try await open(history, bar: 0, up: 1500)
        try await bring(1000, to: -40, history, scroll, window)
        let changes: [(String, () -> Void)] = [
            ("it grows", { history.rows[30].card = 300 }),
            ("it shrinks", { history.rows[30].card = 60 }),
            ("older messages load", { history.rows = (0..<100).map { Row($0) } + history.rows }),
        ]
        for (what, change) in changes {
            let most = try await strays(1000, history, 0, window, as: change)
            #expect(most < 1, "\(what): it was drawn \(most) points away")
        }
    }

    @Test func whichRowTheListFollows() {
        func rows(_ rows: (String, CGFloat)...) -> [OuroReadersPlace.Row] { rows.map { .init(id: $0.0, top: $0.1, bottom: $0.1 + 100) } }
        let old = rows(("a", 0), ("b", 100), ("c", 200))
        func move(_ new: [OuroReadersPlace.Row], _ line: CGFloat = 150) -> CGFloat { OuroReadersPlace.move(from: old, to: new, line: line, room: 300, pixel: 0.5) }
        #expect(move(rows(("z", 0), ("a", 50), ("b", 150), ("c", 250))) == 50)
        #expect(move(rows(("a", 0), ("b", 100), ("c", 900))) == 0)
        #expect(move(rows(("a", 0), ("c", 100))) == -100)
        #expect(move(rows(("z", 0), ("a", 50), ("c", 150))) == -50)
        #expect(move(rows(("z", 0), ("a", 50), ("b", 150)), -30) == 50)
        #expect(move(rows(("z", 0), ("a", 50)), 250) == -250)
        #expect(move([]) == 0)
    }

    /// What isn't a message, and what the list can't see.
    @Test func whatTheListFollowsAroundOtherRows() {
        typealias Row = OuroReadersPlace.Row
        func move(_ old: [Row], _ new: [Row], _ line: CGFloat) -> CGFloat { OuroReadersPlace.move(from: old, to: new, line: line, room: 300, pixel: 0.5) }
        func row(_ id: String, _ top: CGFloat, _ bottom: CGFloat, _ kind: OuroReadersPlace.Kind = .message) -> Row { Row(kind: kind, id: id, top: top, bottom: bottom) }
        let loader = [row("load", 0, 40, .other), row("today", 40, 60, .other), row("m", 60, 160)]
        #expect(move(loader, [row("load", 0, 40, .other), row("older", 40, 540), row("today", 540, 560, .other), row("m", 560, 660)], 0) == 500)
        #expect(move(loader, [row("load", 0, 40, .other), row("today", 40, 60, .other), row("older", 60, 560), row("m", 560, 660)], -20) == 500)
        #expect(move(loader, [row("older", 0, 500), row("today", 500, 520, .other), row("m", 520, 620)], 0) == 460)
        // It grows as nothing loads: its top stays.
        #expect(move(loader, [row("load", 0, 90, .other), row("today", 90, 110, .other), row("m", 110, 210)], 0) == 0)

        // A card at 100 to 200, between two messages of a day.
        let day = [row("day", 0, 300, .group), row("a", 0, 100), row("c", 200, 300)]
        #expect(move(day, [row("day", 0, 500, .group), row("a", 0, 100), row("c", 400, 500)], 120) == 0)
        #expect(move(day, [row("day", 0, 800, .group), row("older", 0, 500), row("a", 500, 600), row("c", 700, 800)], 120) == 500)
        // A heading at 0 to 30, first in its day.
        let headed = [row("day", 0, 130, .group), row("m", 30, 130)]
        #expect(move(headed, [row("day", 0, 630, .group), row("older", 30, 530), row("m", 530, 630)], 0) == 500)
        #expect(move(headed, [row("before", 0, 400), row("day", 400, 530, .group), row("m", 430, 530)], 0) == 400)

        // A tall row fills the view and goes, or comes back under a new id.
        let tall = [row("a", 0, 100), row("tall", 100, 2100), row("n", 2100, 2200)]
        #expect(move(tall, [row("a", 0, 100), row("n", 100, 200), row("o", 200, 900)], 200) == -100)
        #expect(move(tall, [row("a", 0, 100), row("n", 100, 200)], 200) == -200)
        #expect(move(tall, [row("older", 0, 500), row("a", 500, 600), row("n", 600, 700)], 200) == 200)
        #expect(move(tall, [row("older", 0, 500), row("a", 500, 600), row("sent", 600, 2600), row("n", 2600, 2700)], 200) == 500)
        #expect(move(Array(tall.dropLast()), [row("a", 0, 100)], 200) == -200)
        // It comes back taller, with a new message; shorter, so that its end shows; and with older messages.
        #expect(move(Array(tall.dropLast()), [row("a", 0, 100), row("done", 100, 2140), row("new", 2140, 2200)], 200) == 0)
        #expect(move(tall, [row("a", 0, 100), row("done", 100, 450), row("n", 450, 550)], 1000) == -850)
        #expect(move(tall, [row("older", 0, 500), row("a", 500, 600), row("done", 600, 2640), row("n", 2640, 2740)], 200) == 500)
        // It comes back in parts, or shorter with a long message after it, or under a note.
        for parts in [[500, 600, 900], [300, 1200, 500], [700, 700, 600], [900, 1900]] as [[CGFloat]] {
            var top: CGFloat = 100
            let came = parts.enumerated().map { part in
                defer { top += part.element }
                return row("part \(part.offset)", top, top + part.element)
            }
            #expect(move(tall, [row("a", 0, 100)] + came + [row("n", top, top + 100)], 200) == 0)
            #expect(move(Array(tall.dropLast()), [row("a", 0, 100)] + came, 1500) == 0)
        }
        let searched = [row("note", 0, 100, .other), row("tall", 100, 2100), row("n", 2100, 2200)]
        #expect(move(searched, [row("note", 0, 100, .other), row("done", 100, 1000), row("n", 1000, 1100)], 200) == 0)
        #expect(move(searched, [row("note", 0, 100, .other), row("done", 100, 160), row("n", 160, 260)], 200) == -100)

        // Older messages load over a card, with no message in view.
        let card = [row("load", 0, 40, .other), row("card", 40, 2040, .other), row("m", 2040, 2140)]
        #expect(move(card, [row("load", 0, 40, .other), row("older", 40, 540), row("card", 540, 2540, .other), row("m", 2540, 2640)], 0) == 500)
        // A note further down is no place for older messages: it stays as one comes in under it.
        let note = [row("a", 0, 100), row("note", 100, 120, .other), row("b", 120, 220)]
        #expect(move(note, [row("a", 0, 100), row("note", 100, 120, .other), row("c", 120, 180), row("b", 180, 280)], 110) == 0)

        // A card at 100 to 2100 in a day goes, with the next message in view and without.
        let long = [row("day", 0, 3000, .group), row("a", 0, 100), row("c", 2100, 3000)]
        let short = [row("day", 0, 1000, .group), row("a", 0, 100), row("c", 100, 1000)]
        #expect(move(long, short, 1900) == -2000)
        #expect(move(long, short, 200) == -100)

        // The card becomes a message, and back, with a message after it and without.
        let said = [row("day", 0, 3040, .group), row("a", 0, 100), row("said", 100, 2140), row("c", 2140, 3040)]
        #expect(move(long, said, 200) == 0)
        #expect(move(said, long, 200) == 0)
        let ends = [row("day", 0, 2100, .group), row("a", 0, 100)]
        #expect(move(ends, [row("day", 0, 2140, .group), row("a", 0, 100), row("said", 100, 2140)], 200) == 0)
        #expect(move([row("day", 0, 2140, .group), row("a", 0, 100), row("said", 100, 2140)], ends, 200) == 0)

        // A message goes with an unseen card after it, in view and not.
        let carded = [row("day", 0, 4200, .group), row("a", 0, 100), row("tall", 100, 2100), row("c", 4100, 4200)]
        let left = [row("day", 0, 2200, .group), row("a", 0, 100), row("c", 2100, 2200)]
        #expect(move(carded, left, 2050) == -2000)
        #expect(move(carded, left, 200) == -100)

        // It goes with the question over it, which leaves the next message at the top and the card where it is.
        let asked = [row("a", 0, 100), row("question", 100, 300), row("answer", 300, 2300), row("n", 2300, 2400)]
        #expect(move(asked, [row("a", 0, 100), row("n", 100, 200), row("o", 200, 900)], 400) == -300)
        #expect(move(asked, [row("a", 0, 100), row("question 2", 100, 300), row("answer 2", 300, 2300), row("n", 2300, 2400)], 400) == 0)
        let both = [row("day", 0, 4400, .group), row("a", 0, 100), row("question", 100, 300), row("answer", 300, 2300), row("c", 4300, 4400)]
        #expect(move(both, left, 2250) == -2200)
        #expect(move(both, left, 400) == -300)

        // The message over an unseen card goes, or comes back taller, with a message after the card and without.
        for ends in [false, true] {
            func card(_ over: (String, CGFloat)?) -> [Row] {
                let top = 100 + (over?.1 ?? 0)
                return [row("day", 0, top + (ends ? 2000 : 2100), .group), row("z", 0, 100)] + (over.map { [row($0.0, 100, top)] } ?? []) + (ends ? [] : [row("n", top + 2000, top + 2100)])
            }
            for line in [1000, 2100] as [CGFloat] {
                #expect(move(card(("a", 200)), card(nil), line) == -200)
                #expect(move(card(("a", 200)), card(("b", 240)), line) == 40)
            }
        }

        // A long draft ends as a short message.
        let failed = [row("day", 0, 1060, .group), row("a", 0, 100), row("failed", 100, 160), row("c", 160, 1060)]
        #expect(move(long, failed, 1000) == -900)
        #expect(move(long, failed, 1900) == -1940)
        // A message comes in after a card that is still there.
        #expect(move(ends, [row("day", 0, 2160, .group), row("a", 0, 100), row("new", 2100, 2160)], 200) == 0)

        // The last older messages load as "Load earlier" goes: under a note, and over a day that opens with an unseen card.
        #expect(move([row("load", 0, 44, .other), row("today", 44, 64, .other), row("m", 64, 164)], [row("today", 0, 20, .other), row("older", 20, 5020), row("m", 5020, 5120)], 0) == 4956)
        #expect(move([row("load", 0, 44, .other), row("day", 44, 2144, .group), row("m", 2044, 2144)], [row("earlier", 0, 5000, .group), row("e", 20, 5000), row("day", 5000, 7100, .group), row("m", 7000, 7100)], 0) == 4956)
        // The first message of a new chat comes in under what introduces it.
        #expect(move([row("intro", 0, 600, .other), row("ideas", 600, 800, .other)], [row("intro", 0, 600, .other), row("hello", 600, 900), row("ideas", 900, 1100, .other)], 350) == 0)

        // An earlier day loads over one that opens with an unseen card.
        let opens = [row("load", 0, 40, .other), row("day", 40, 2140, .group), row("m", 2040, 2140)]
        #expect(move(opens, [row("load", 0, 40, .other), row("earlier", 40, 5040, .group), row("e", 60, 5040), row("day", 5040, 7140, .group), row("m", 7040, 7140)], 0) == 5000)
    }

    /// On a 3x screen heights are thirds of a point, and their sum can come out a hair past the pixel the list rests on.
    @Test func aRowAtTheTopIsTheOneFollowedAtThreeTimes() {
        var over = 0
        for count in 2...300 {
            var top: CGFloat = 0
            let old = (0..<count).map { id in
                defer { top += CGFloat(40 + id * 19 % 101) / 3 }
                return OuroReadersPlace.Row(id: id, top: top, bottom: top + CGFloat(40 + id * 19 % 101) / 3)
            }
            let line = (old[count - 1].top * 3).rounded() / 3
            if old[count - 1].top > line { over += 1 }
            var new = old
            new[count - 2].bottom += 200
            new[count - 1].top += 200
            #expect(OuroReadersPlace.move(from: old, to: new, line: line, room: 300, pixel: 1 / 3) == new[count - 1].top - old[count - 1].top)
        }
        #expect(over > 0, "no sum came out past its pixel, so this shows nothing")
    }
}
#endif
