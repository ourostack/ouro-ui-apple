#if os(macOS)
import AppKit
@testable import OuroA2UI
import SwiftUI
import Testing

/// An image doesn't ask its loader again when something else changes below where the loader is set (#598).
@MainActor @Suite struct ImageLoaderTests {
    @Observable final class Around { var above = 0; var below = 0 }
    final class Seen { var loads = 0 }

    struct Below: View {
        let around: Around
        var body: some View { A2UIImageView(url: "https://example.com/a.png", description: "A", aspect: "1:1").environment(\.imageLoaderTestBelow, around.below) }
    }

    /// The view under it, and the loader it sets, are built once: only what is around them changes.
    struct Above<Content: View>: View {
        let around: Around
        let content: Content
        var body: some View { content.environment(\.imageLoaderTestAbove, around.above) }
    }

    @Test func anImageIsNotLoadedAgainWhenSomethingElseChanges() async throws {
        let around = Around(), seen = Seen()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 200), styleMask: [], backing: .buffered, defer: false)
        let content = Below(around: around).environment(\.a2uiImageLoader) { _ in seen.loads += 1; return nil }
        window.contentView = NSHostingView(rootView: Above(around: around, content: content))
        func change(_ path: ReferenceWritableKeyPath<Around, Int>) async throws {
            around[keyPath: path] += 1
            for _ in 0..<5 { window.contentView?.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(10)) }
        }
        // While SwiftUI works out how to compare its values, it may build the image again.
        for _ in 0..<5 { try await change(\.below); try await change(\.above) }
        #expect(seen.loads > 0)
        var before = seen.loads
        for _ in 0..<10 { try await change(\.below) }
        #expect(seen.loads == before)
        // SwiftUI sets the loader again when something above changes. On macOS 27.3 it is the same closure; on macOS 26 it
        // is wrapped anew, and the image asks once more. Never more than that.
        before = seen.loads
        for _ in 0..<10 { try await change(\.above) }
        if #available(macOS 27.3, *) { #expect(seen.loads == before) } else { #expect(seen.loads <= before + 10) }
    }
}

extension EnvironmentValues {
    @Entry fileprivate var imageLoaderTestAbove = 0
    @Entry fileprivate var imageLoaderTestBelow = 0
}
#endif
