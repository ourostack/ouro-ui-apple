#if os(macOS)
import AppKit
@testable import OuroHX
import SwiftUI
import Testing

/// A sheet on a book's page is given what is around the view that opened it, as it is now.
@MainActor @Suite struct BookSheetEnvironmentTests {
    @Observable final class Around { var changed = false; var open = false }
    final class Seen { var last = "" }

    struct Reads: View {
        let seen: Seen
        @Environment(\.colorScheme) private var scheme
        @Environment(\.dynamicTypeSize) private var size
        @Environment(\.bookSheetTestWord) private var word
        var body: some View { let _ = seen.last = "\(scheme) \(size) \(word)"; Text(word) }
    }

    /// The view that opens the sheet, in a book, with the fold reader's part played by `host`.
    struct Root<Page: View>: View {
        let around: Around
        let host: OuroBookSheetHost
        let page: (Binding<Bool>) -> Page

        var body: some View {
            @Bindable var around = around
            ZStack {
                page($around.open)
                ForEach(host.items) { item in let _ = item.tick; item.make(669) }
            }
            .environment(\.ouroFoldPosture, .book(OuroFoldSplit(first: CGRect(x: 0, y: 0, width: 452, height: 669), fold: CGRect(x: 452, y: 0, width: 48, height: 669),
                                                              second: CGRect(x: 500, y: 0, width: 451, height: 669), source: .hardware)))
            .environment(\.ouroBookSheetHost, host)
            .environment(\.bookSheetTestWord, around.changed ? "new" : "old")
            .environment(\.colorScheme, around.changed ? .dark : .light)
            .dynamicTypeSize(around.changed ? .xxxLarge : .large)
        }
    }

    private func follows(_ page: @escaping (Binding<Bool>, Seen) -> some View) async throws {
        let (around, seen) = (Around(), Seen())
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 951, height: 669), styleMask: [], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Root(around: around, host: OuroBookSheetHost()) { page($0, seen) })
        func settle(until wanted: String?) async throws {
            for turn in 0..<100 where turn < 10 || (wanted != nil && seen.last != wanted) {
                window.contentView?.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(20))
            }
        }
        try await settle(until: nil)
        around.changed = true
        try await settle(until: nil)
        around.open = true
        try await settle(until: "dark xxxLarge new")
        #expect(seen.last == "dark xxxLarge new", "changed before the sheet first opened")
        around.changed = false
        try await settle(until: "light large old")
        #expect(seen.last == "light large old", "changed while the sheet was open")
    }

    @Test func aFoldSheetFollowsWhatIsAroundIt() async throws {
        try await follows { open, seen in Text("Page").ouroFoldSheet(isPresented: open) { Reads(seen: seen) } }
    }

    @Test func aSheetFollowsWhatIsAroundIt() async throws {
        try await follows { open, seen in Text("Page").ouroSheet(isPresented: open, title: "Sheet") { Reads(seen: seen) } }
    }
}

extension EnvironmentValues { @Entry fileprivate var bookSheetTestWord = "none" }
#endif
