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

    private func settle(_ window: NSWindow, _ seconds: Double) async throws {
        for _ in 0..<Int(seconds * 50) { window.contentView?.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(20)) }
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
        #expect(left(scroll) < 40, "\(left(scroll)) points short")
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

    /// An answer that lands while the list still moves to your message is reached too: it stopped 176 points short (2026-12-25).
    @Test(arguments: [400, 18, 13, 4] as [CGFloat])
    func anAnswerWhileTheListMovesIsReached(near: CGFloat) async throws {
        let chat = Chat()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 390, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Page(chat: chat).ouroTheme(.pearl))
        try await settle(window, 0.5)
        let scroll = try #require(scroller(window.contentView!))
        for _ in 0..<20 {
            let turn = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 75, wheel2: 0, wheel3: 0))
            scroll.scrollWheel(with: try #require(NSEvent(cgEvent: turn)))
            try await settle(window, 0.02)
        }
        try await settle(window, 0.3)
        chat.words.append("Will I lose my work if you restart it?")
        chat.sent = chat.words.count
        for _ in 0..<200 where left(scroll) > near { try await settle(window, 0.02) }
        chat.words.append(String(repeating: "It still has power. ", count: 40))
        try await settle(window, 2)
        #expect(left(scroll) < 40, "answered \(near) points before the end, \(left(scroll)) short")
    }

    @Test(arguments: zip([DynamicTypeSize.large, .accessibility5], [false, true]))
    func sendingShowsYourMessageWhereverYouWere(size: DynamicTypeSize, answeredMidway: Bool) async throws {
        let chat = Chat()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 390, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Page(chat: chat).ouroTheme(.pearl).environment(\.dynamicTypeSize, size))
        try await settle(window, 0.5)
        let scroll = try #require(scroller(window.contentView!))
        #expect(left(scroll) < 40, "it opens at the newest message")
        for up in [1500] as [Int32] {
            // A wheel, as a person scrolls: a list may take back what is only set.
            for _ in 0..<20 {
                let turn = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: up / 20, wheel2: 0, wheel3: 0))
                scroll.scrollWheel(with: try #require(NSEvent(cgEvent: turn)))
                try await settle(window, 0.02)
            }
            try await settle(window, 0.3)
            #expect(left(scroll) > 200, "scrolled up by \(up), \(left(scroll)) to go")
            chat.words.append("Will I lose my work if you restart it?")
            chat.sent = chat.words.count
            if answeredMidway { try await settle(window, 0.1); chat.words.append(String(repeating: "It still has power. ", count: 20)) }
            try await settle(window, 1.5)
            #expect(left(scroll) < 40, "\(size) from \(up): \(left(scroll)) points short, at \(scroll.contentView.bounds.minY)")
        }
    }
}
#endif
