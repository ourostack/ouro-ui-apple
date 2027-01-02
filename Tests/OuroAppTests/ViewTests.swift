import OuroA2UI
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

    #if os(macOS)
    /// A picture the app saves after it drew the screen takes the emoji's place, and nothing moves. It stays when another is saved
    /// there, and goes when its file is deleted.
    @Test func aScreensPictureComesFromTheAppsFiles() async throws {
        let place = try TestPlace()
        let tree = ComposedNode(id: "page", component: "Stack", props: ["direction": .string("horizontal")], children: [
            ComposedNode(id: "picture", component: "Screen.Picture", props: ["label": .string("A drawing from Sam"), "file": .string("pictures/a.png"), "emoji": .string("⚫️")]),
            ComposedNode(id: "word", component: "Badge", props: ["text": .string("Sam")]),
        ])
        let answers = Mutex(0)
        let host = OuroAppHost(store: place.store, rules: AnyScreen()) { message in
            switch message.content {
            case .start: return OuroAppReply(tree: tree)
            case .event(let event):
                // A slash at the start names the same file.
                let work: OuroAppJob.Work = if let data = event.value?["data"]?.string.flatMap({ Data(base64Encoded: $0) }) { .fileWrite(path: "/pictures/a.png", data) } else { .fileDelete(path: "pictures/a.png") }
                return OuroAppReply(jobs: [OuroAppJob(id: UUID().uuidString, work)])
            case .answer:
                answers.withLock { $0 += 1 }
                return OuroAppReply()
            default: return OuroAppReply()
            }
        }
        let window = TestWindow(OuroApp(host) { OuroAppParts($0) } fallback: { _ in EmptyView() }.frame(width: 320, height: 480, alignment: .leading))
        var jobs = 0
        func save(_ data: Data?) async throws {
            jobs += 1
            host.send(OuroAppEvent(id: "picture", "save", value: data.map { ["data": .string($0.base64EncodedString())] }), drawn: tree)
            try await until("job \(jobs)") { answers.withLock { $0 } == jobs }
        }
        /// The colours with more than 100 pixels, and where the word is.
        func look() throws -> (reds: Int, blues: Int, word: [Int]) {
            let (red, blue, rest) = try window.pixels()
            return (red, blue, rest)
        }
        try await until("the emoji") { try host.tree != nil && !look().word.isEmpty }
        let waiting = try look()
        #expect(waiting.reds == 0 && waiting.blues == 0)

        try await save(Data("not a picture".utf8))
        try await Task.sleep(for: .milliseconds(300))
        #expect(try look() == waiting)

        try await save(Self.picture(red: 1, blue: 0))
        try await until("the picture") { try look().reds > 400 }
        let shown = try look()
        #expect(shown.word == waiting.word, "the word beside it moved")

        try await save(Self.picture(red: 0, blue: 1))
        try await Task.sleep(for: .milliseconds(500))
        #expect(try look() == shown, "another picture at the same path took its place")

        try await save(nil)
        try await until("the emoji again") { try look().reds == 0 }
        #expect(try look() == waiting)

        try await save(Self.picture(red: 0, blue: 1))
        try await until("the new picture") { try look().blues > 400 }

        await host.close()
        window.close()
    }

    /// A square PNG of one colour.
    private static func picture(red: Double, blue: Double) throws -> Data {
        let context = try #require(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: red, green: 0, blue: blue, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        let image = try #require(context.makeImage())
        return try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    }
    #endif

    /// Each has another id, so SwiftUI makes a new view for it.
    nonisolated private static func screen(_ number: Int64) -> ComposedNode {
        ComposedNode(id: "screen-\(number)", component: "Text", props: [:])
    }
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

    /// How many pixels are plain red and plain blue, and the word after the first 34 points: where each of its pixels is.
    func pixels() throws -> (red: Int, blue: Int, word: [Int]) {
        let view = try #require(window?.contentView)
        view.layoutSubtreeIfNeeded()
        let drawn = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: drawn)
        let scale = drawn.pixelsWide / Int(view.bounds.width)
        var red = 0, blue = 0, word: [Int] = []
        var pixel = [Int](repeating: 0, count: 5)
        let middle = drawn.pixelsHigh / 2
        for y in middle - 40 * scale..<middle + 40 * scale {
            for x in 0..<160 * scale {
                drawn.getPixel(&pixel, atX: x, y: y)
                let (r, g, b, a) = (pixel[0], pixel[1], pixel[2], pixel[3])
                if r > 200, g < 90, b < 90 { red += 1 } else if b > 200, r < 90, g < 90 { blue += 1 }
                if x > 34 * scale, a > 0 { word.append(y * drawn.pixelsWide + x) }
            }
        }
        return (red, blue, word)
    }

    func close() {
        window?.contentView = nil
        window?.close()
        window = nil
    }
}
#endif
