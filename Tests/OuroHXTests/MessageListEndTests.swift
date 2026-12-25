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
