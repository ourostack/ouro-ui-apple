#if os(macOS)
import AppKit
@testable import OuroHX
import SwiftUI
import Testing

/// A Mac sizes a sheet to its content's ideal size, and a list or a scroll view has next to none. Spoonjoy's list of
/// Reminders lists opened as a title and a Cancel button, with its "Create and use" button at no size at all.
@Suite(.serialized) @MainActor struct MacFoldSheetSizeTests {
    final class Seen { var action = CGRect.zero }

    struct Presenter<Sheet: View>: View {
        let sheet: () -> Sheet
        @State private var open = true
        var body: some View {
            Color.clear.frame(width: 900, height: 700).ouroFoldSheet(isPresented: $open, closeLabel: nil, content: sheet)
        }
    }

    struct TitledPresenter: View {
        @State private var open = true
        var body: some View {
            Color.clear.frame(width: 900, height: 700).ouroSheet(isPresented: $open, title: "Delete this recipe?") { Text("It can't be undone.") }
        }
    }

    private func opened(_ sheet: @escaping () -> some View) async throws -> CGSize {
        try await opened(by: Presenter(sheet: sheet))
    }

    /// Opens the sheet in a real window, waits for it to come to rest and gives its size.
    private func opened(by presenter: some View) async throws -> CGSize {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: presenter)
        // A sheet opens only from a window on screen; nobody needs to see it.
        window.alphaValue = 0
        window.orderBack(nil)
        defer {
            if let sheet = window.attachedSheet { window.endSheet(sheet) }
            window.close()
        }
        var attached: NSWindow?
        for _ in 0..<200 where attached == nil { try await Task.sleep(for: .milliseconds(50)); attached = window.attachedSheet }
        let open = try #require(attached, "the sheet did not open")
        open.alphaValue = 0
        var size = open.frame.size, still = 0
        for _ in 0..<200 where still < 10 {
            try await Task.sleep(for: .milliseconds(50))
            let now = open.frame.size
            still = now == size ? still + 1 : 0
            size = now
        }
        return size
    }

    @Test func aListOpensWithRoomForItsRows() async throws {
        let seen = Seen()
        let size = try await opened {
            NavigationStack {
                List {
                    Text("Where should your shopping go?")
                    Button("Create and use") {}
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { seen.action = $0 }
                }
                .navigationTitle("Reminders List")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") {} } }
            }
        }
        #expect(size.width >= 460 && size.height >= 520, "the sheet opened at \(size)")
        #expect(seen.action.height > 10 && seen.action.width > 10, "the button's frame is \(seen.action)")
    }

    @Test func aScrollViewOpensWithRoomToRead() async throws {
        let size = try await opened { ScrollView { ForEach(0..<40, id: \.self) { Text("Line \($0)") } } }
        #expect(size.width >= 460 && size.height >= 520, "the sheet opened at \(size)")
    }

    @Test func contentOfItsOwnSizeKeepsIt() async throws {
        let size = try await opened { Text("Share this recipe?").frame(width: 300, height: 180) }
        #expect(abs(size.width - 300) < 1 && abs(size.height - 180) < 1, "the sheet opened at \(size)")
    }

    @Test func aListOfItsOwnWidthKeepsIt() async throws {
        let size = try await opened { List { Text("Narrow") }.frame(width: 300) }
        #expect(abs(size.width - 300) < 1 && size.height >= 520, "the sheet opened at \(size)")
    }

    @Test func aListOfItsOwnLargestSizeStopsThere() async throws {
        let size = try await opened { List { Text("Small") }.frame(maxWidth: 400, maxHeight: 300) }
        #expect(abs(size.width - 400) < 1 && abs(size.height - 300) < 1, "the sheet opened at \(size)")
    }

    @Test func aShortTitledSheetStillFitsItsContent() async throws {
        let size = try await opened(by: TitledPresenter())
        #expect(size.height > 60 && size.height < 400, "the sheet opened at \(size)")
    }

    @Test func contentThatAsksForMoreGetsIt() async throws {
        let size = try await opened { List { Text("Wide") }.frame(minWidth: 620, minHeight: 600) }
        #expect(size.width >= 620 && size.height >= 600, "the sheet opened at \(size)")
    }
}
#endif
