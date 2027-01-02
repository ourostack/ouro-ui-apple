#if os(macOS)
import AppKit
@testable import OuroA2UI
@testable import OuroHX
import SwiftUI
import Testing

/// A page's footer on a real window: where it is, what scrolls clear of it, and that nothing in it is made anew.
@Suite(.serialized) @MainActor struct PageFooterTests {
    @MainActor @Observable final class Model {
        var content: CGFloat = 300
        /// The footer with its margins.
        var footer: CGFloat = 94
        var top: CGFloat = 0
        /// The home bar.
        var below: CGFloat = 0
        var focus: String?
        @ObservationIgnored var frames: [String: CGRect] = [:]
        @ObservationIgnored var made = 0
        /// What has the focus, as the page sees it.
        @ObservationIgnored var focused: String?
    }

    private struct Parts: View {
        let model: Model
        @FocusState.Binding var focus: String?
        var body: some View {
            TextField("Code", text: .constant("")).focused($focus, equals: "footer")
                .frame(maxHeight: .infinity)
                .frame(height: model.footer - 2 * OuroPageMetrics.footerGap)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.frames["footer"] = $0 }
                .onAppear { model.made += 1 }
        }
    }

    private struct Page: View {
        let model: Model
        @FocusState private var focus: String?
        var body: some View {
            OuroPage("Reminders", hideTitle: true, layout: .edge) {
                VStack(spacing: 0) {
                    Color.blue.frame(height: model.content - 30)
                    TextField("Name", text: .constant("")).focused($focus, equals: "last").frame(height: 30)
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.frames["content"] = $0 }
            } footer: { Parts(model: model, focus: $focus) }
                .safeAreaPadding(.top, model.top)
                .safeAreaPadding(.bottom, model.below)
                .onChange(of: model.focus) { focus = model.focus }
                .onChange(of: focus) { model.focused = focus }
        }
    }

    @MainActor private struct Screen {
        let model: Model
        let window: NSWindow
        let scroll: NSScrollView

        init(height: CGFloat, _ model: Model) async throws {
            self.model = model
            window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 700, height: height), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: Page(model: model).ouroTheme(.pearl))
            window.alphaValue = 0
            window.orderBack(nil)
            try await Task.sleep(for: .milliseconds(400))
            func find(_ view: NSView) -> NSScrollView? { (view as? NSScrollView) ?? view.subviews.lazy.compactMap { find($0) }.first }
            scroll = try #require(window.contentView.flatMap(find))
        }

        var height: CGFloat { window.contentView!.bounds.height }
        /// The footer's top with its margin, from the window's top.
        var footer: CGFloat { model.frames["footer"]!.minY - OuroPageMetrics.footerGap }
        var content: CGRect { model.frames["content"]! }
        /// How far the page is scrolled, and how far it can be.
        var offset: CGFloat { scroll.contentView.bounds.minY + scroll.contentInsets.top }
        var end: CGFloat { max(0, scroll.documentView!.frame.height + scroll.contentInsets.bottom - scroll.contentView.bounds.height + scroll.contentInsets.top) }

        func go(to y: CGFloat) async throws {
            scroll.contentView.scroll(to: CGPoint(x: 0, y: y - scroll.contentInsets.top))
            scroll.reflectScrolledClipView(scroll.contentView)
            try await settle()
        }

        func settle() async throws { try await Task.sleep(for: .milliseconds(400)) }
    }

    /// Core's `footers`, each on a window as tall as what its keyboard leaves.
    @Test func aFooterIsWhereCoreSaysItIs() async throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "OuroA2UITests/Screen/screens.cases.json")
        let cases = try #require(A2UIJSON.parse(Data(contentsOf: file), maxDepth: 1024)["footers"]?.array)
        #expect(cases.count >= 16)
        for one in cases {
            let why = one["why"]?.string ?? "?"
            func number(_ group: String, _ name: String) throws -> CGFloat { CGFloat(try #require(one[group]?[name]?.number)) }
            let height = try number("room", "height") - number("room", "keyboard")
            // A window can't be nothing tall.
            guard height > 0 else { continue }
            let model = Model()
            (model.top, model.content, model.footer) = try (number("room", "top"), number("room", "content"), number("room", "footer"))
            let screen = try await Screen(height: height, model)
            #expect(try abs(screen.footer - number("place", "from")) < 0.6, "\(why): the footer is at \(screen.footer)")
            #expect(try abs(screen.end - number("place", "scrolls")) < 0.6, "\(why): it scrolls \(screen.end)")
            try await screen.go(to: screen.end)
            if one["place"]?["stays"] == .bool(true) {
                #expect(try abs(screen.footer - number("place", "from")) < 0.6, "\(why): scrolled to its end, the footer is at \(screen.footer)")
                #expect(screen.content.maxY < screen.footer + 0.6, "\(why): the last thing stays behind the footer")
            } else {
                #expect(abs(screen.footer + model.footer - height) < 0.6, "\(why): scrolled to its end, the footer ends at \(screen.footer + model.footer)")
            }
            screen.window.close()
        }
    }

    @Test func aFooterIsClearOfTheHomeBarAndNeverMovesWithThePage() async throws {
        let model = Model()
        model.below = 34
        let screen = try await Screen(height: 800, model)
        defer { screen.window.close() }
        for content: CGFloat in [300, 2000, 100] {
            model.content = content
            try await screen.settle()
            #expect(abs(screen.footer - (800 - 34 - 94)) < 0.6, "\(content) points above it: it is at \(screen.footer)")
        }
    }

    /// As when text grows, or a window gets shorter: the reader's place, the footer's parts and the focus stay.
    @Test func goingFromStayingToScrollingKeepsThePlaceAndTheParts() async throws {
        let model = Model()
        model.content = 1000
        let screen = try await Screen(height: 500, model)
        defer { screen.window.close() }
        for offset in [200, screen.end] {
            try await screen.go(to: offset)
            for footer: CGFloat in [270, 94] {
                model.footer = footer
                try await screen.settle()
                #expect(abs(screen.offset - offset) < 0.6, "a footer of \(footer): \(offset) became \(screen.offset)")
            }
        }
        try await screen.go(to: 0)
        model.focus = "footer"
        try await screen.settle()
        #expect(screen.offset == 0, "a footer that stays is in view already")
        model.footer = 270
        try await screen.settle()
        #expect(screen.footer + 270 / 2 < 500, "what has the focus went out of view with the footer, to \(screen.footer)")
        try await screen.go(to: 0)
        model.footer = 94
        try await screen.settle()
        #expect(screen.offset == 0, "a footer that came back is in view, and the page moved to \(screen.offset)")
        #expect(model.focused == "footer")
        #expect(model.made == 1, "its parts were made again")
    }

    @Test func aFooterThatComesBackDoesNotCoverTheFocus() async throws {
        let model = Model()
        (model.content, model.footer) = (1000, 270)
        let screen = try await Screen(height: 500, model)
        defer { screen.window.close() }
        try await screen.go(to: 560)
        model.focus = "last"
        model.footer = 200
        try await screen.settle()
        #expect(model.focused == "last")
        #expect(screen.content.maxY < screen.footer + 5, "the field ends at \(screen.content.maxY), behind the footer at \(screen.footer)")
    }
}
#endif
