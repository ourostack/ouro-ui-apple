#if os(macOS)
import AppKit
@testable import OuroA2UI
import SwiftUI
import Testing

/// A view that reads the image loader as the surface's images do stays as it is when something else around it changes (#598).
@MainActor @Suite struct ImageLoaderTests {
    @Observable final class Around { var word = 0 }
    final class Seen { var builds = 0; var loads = 0 }

    struct Reader: View {
        let seen: Seen
        @Environment(\.a2uiStoredImageLoader) private var loader
        var body: some View {
            let _ = seen.builds += 1
            let _ = loader?.load(URL(filePath: "/"))
            Text("Reads the loader")
        }
    }

    struct Changing: View {
        let around: Around
        let seen: Seen
        var body: some View { Reader(seen: seen).environment(\.imageLoaderTestWord, around.word) }
    }

    @Test func aReaderIsNotBuiltAgainWhenSomethingElseChanges() async throws {
        let around = Around(), seen = Seen()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 200), styleMask: [], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Changing(around: around, seen: seen).environment(\.a2uiImageLoader) { _ in seen.loads += 1; return nil })
        func change() async throws {
            around.word += 1
            for _ in 0..<5 { window.contentView?.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(20)) }
        }
        for _ in 0..<5 { window.contentView?.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(20)) }
        let before = seen.builds
        for _ in 0..<5 { try await change() }
        #expect(before > 0 && seen.builds == before)
        #expect(seen.loads == seen.builds, "the loader still reaches the reader")
    }
}

extension EnvironmentValues { @Entry fileprivate var imageLoaderTestWord = 0 }
#endif
