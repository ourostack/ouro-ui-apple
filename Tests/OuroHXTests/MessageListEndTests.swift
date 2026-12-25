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
        #expect(left(scroll) < 40, "it opens at the newest message")
        return (window, scroll)
    }

    private func send(_ chat: Chat) {
        chat.words.append("Will I lose my work if you restart it?")
        chat.sent = chat.words.count
    }

    private let reply = String(repeating: "It still has power. ", count: 20)

    /// When the reply comes, as points the scroll still has to go: on the way, or once it looks done but its spring
    /// hasn't stopped (#456).
    @Test(arguments: [DynamicTypeSize.large, .accessibility5], [nil, 800, 1] as [CGFloat?])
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
        #expect(left(scroll) < 40, "\(size), answered within \(answeredWithin ?? -1): \(left(scroll)) points short")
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
