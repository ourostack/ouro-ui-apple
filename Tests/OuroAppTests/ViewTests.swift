@testable import OuroA2UI
import SwiftUI
import Synchronization
import Testing
@testable import OuroApp

/// The real view in a real window, drawing what a real host gives it.
@Suite(.serialized) @MainActor struct ViewTests {
    @Test func nothingStaysAfterTwoHundredScreens() async throws {
        let place = try TestPlace()
        let alive = Alive()
        var host: OuroAppHost? = OuroAppHost(store: place.store, rules: AnyScreen()) { message in
            switch message.content {
            case .start: OuroAppReply(tree: Self.screen(0))
            case .event(let event): OuroAppReply(tree: Self.screen(event.value?["next"]?.integer ?? 0))
            default: OuroAppReply()
            }
        }
        let kept = WeakHost(host: host)
        var window: TestWindow? = TestWindow(OuroApp(try #require(host)) { TestScreen(screen: $0, alive: alive) } fallback: { _ in EmptyView() })

        for next in 1...200 {
            let host = try #require(host)
            try await until("a screen before \(next)") { host.tree?.id == "screen-\(next - 1)" }
            try await until("screen \(next - 1), drawn") { alive.drawn.withLock { $0 } == next }
            host.send(OuroAppEvent(id: "screen-\(next - 1)", "press", value: ["next": .integer(Int64(next))]), drawn: try #require(host.tree))
        }
        try await until("the last screen, drawn") { alive.drawn.withLock { $0 } == 201 }
        // SwiftUI may still hold the screen before this one.
        try await until("the old screens to go") { alive.now.withLock { $0 } <= 2 }

        await host?.close()
        window?.close()
        window = nil
        host = nil
        try await until("the last screen to go") { alive.now.withLock { $0 } == 0 }
        try await until("the host to go") { kept.host == nil }
    }

    @Test func whatWasTypedReachesTheSharedCodeBeforeALink() async throws {
        let place = try TestPlace(), heard = Heard()
        let field = ComposedNode(id: "name", component: "Screen.TextField", props: ["label": .string("Name")])
        let host = OuroAppHost(store: place.store, rules: OuroScreenCatalog()) { message in
            switch message.content {
            case .start: return OuroAppReply(tree: field)
            case .event(let event): heard.add("\(event.name) \(event.value?["text"]?.string ?? "")")
            case .errand(let id, let value):
                heard.add("link \(value["link"]?.string ?? "")")
                var reply = OuroAppReply()
                reply.errandsDone = [id]
                return reply
            case .device(.link(let link)): heard.add("link \(link)")
            default: break
            }
            return OuroAppReply()
        }
        host.open()
        try await until("the field") { host.tree != nil }
        let typing = OuroScreenTyping()
        typing.redrawn(field) { host.send(OuroAppEvent($0), drawn: field) }
        host.words.add(typing)
        typing.field(field).typed("Ada")
        host.open(URL(string: "app://note")!)
        try await until("both") { heard.all.count == 2 }
        #expect(heard.all == ["change Ada", "link app://note"])
        await host.close()
    }

    /// Each has another id, so SwiftUI makes a new view for it.
    nonisolated private static func screen(_ number: Int64) -> ComposedNode {
        ComposedNode(id: "screen-\(number)", component: "Text", props: [:])
    }
}

private final class Heard: Sendable {
    private let words = Mutex<[String]>([])
    func add(_ one: String) { words.withLock { $0.append(one) } }
    var all: [String] { words.withLock { $0 } }
}

private struct WeakHost { weak var host: OuroAppHost? }

/// Counts the screens in memory, and how many were ever drawn.
private final class Alive: Sendable {
    let now = Mutex(0)
    let drawn = Mutex(0)
}

/// Lives as long as its screen's state, and holds what that screen could send with, as a part's own closures do.
@MainActor private final class Kept {
    private let alive: Alive
    var screen: OuroAppScreen?

    init(_ alive: Alive) {
        self.alive = alive
        alive.now.withLock { $0 += 1 }
    }

    deinit { alive.now.withLock { $0 -= 1 } }
}

private struct TestScreen: View {
    let screen: OuroAppScreen
    let alive: Alive

    var body: some View { Page(screen: screen, alive: alive).id(screen.tree.id) }

    private struct Page: View {
        let screen: OuroAppScreen
        let alive: Alive
        @State private var kept: Kept?

        var body: some View {
            Text(screen.tree.id).onAppear {
                let mine = Kept(alive)
                mine.screen = screen
                kept = mine
                alive.drawn.withLock { $0 += 1 }
            }
        }
    }
}

#if canImport(UIKit)
import UIKit

@MainActor private final class TestWindow {
    private var window: UIWindow?

    init(_ view: some View) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        window = scene.map(UIWindow.init(windowScene:)) ?? UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        window?.rootViewController = UIHostingController(rootView: view)
        window?.isHidden = false
    }

    func close() {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }
}
#else
import AppKit

@MainActor private final class TestWindow {
    private var window: NSWindow?

    init(_ view: some View) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 480), styleMask: [.borderless], backing: .buffered, defer: false)
        window?.isReleasedWhenClosed = false
        window?.contentView = NSHostingView(rootView: view)
        window?.orderBack(nil)
    }

    func close() {
        window?.contentView = nil
        window?.close()
        window = nil
    }
}
#endif
