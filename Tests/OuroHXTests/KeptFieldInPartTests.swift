#if os(macOS)
import AppKit
import SwiftUI
import Testing
@testable import OuroHX

// In that suite, so that they take turns: two windows can't both have the focus.
extension KeptFieldTests {
    /// A field that the page's own scrolling can't always bring into view.
    @MainActor @Suite(.serialized) struct InPart {
        enum Kind { case sections, inner, lazy }
        @Observable final class Form { var kind = Kind.sections; var a: CGFloat = 1000; var field: CGRect = .zero; var section: CGRect = .zero; var focused = false; var wants = false }
        struct Page: View {
            let form: Form
            @FocusState private var focused: Bool
            var field: some View {
                TextField("Search", text: .constant("basil")).focused($focused).frame(height: 40).ouroKeepsFocus($focused, "f")
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { form.field = $0 }
            }
            var body: some View {
                ScrollView {
                    if form.kind == .sections {
                        LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
                            Section { Color.clear.frame(height: form.a).ouroScrollMark("A")
                                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { form.section = $0 } } header: { field }
                            Section { Color.clear.frame(height: 1000).ouroScrollMark("B") } header: { Color.gray.frame(height: 40) }
                        }
                    } else if form.kind == .lazy {
                        LazyVStack(spacing: 0) {
                            VStack(spacing: 0) { Color.clear.frame(height: form.a); field; Color.clear.frame(height: 530) }.ouroScrollMark(0)
                            ForEach(1..<12) { Color.clear.frame(height: 400).ouroScrollMark($0) }
                        }
                    } else {
                        VStack(spacing: 0) {
                            Color.clear.frame(height: 300)
                            ScrollView { VStack(spacing: 0) { Color.clear.frame(height: form.a); field; Color.clear.frame(height: 900) } }.frame(height: 200)
                            Color.clear.frame(height: 1500)
                        }
                    }
                }
                .ouroKeepsScroll("page")
                .onChange(of: form.wants) { _, w in focused = w }
                .onChange(of: focused) { _, n in form.focused = n }
            }
        }
        final class KeyWindow: NSWindow { override var canBecomeKey: Bool { true } }
        func settle(_ w: NSWindow, _ s: Double) async throws { for _ in 0..<Int(s * 50) { w.contentView?.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(20)) } }
        func scrollers(_ v: NSView?) -> [NSScrollView] { guard let v else { return [] }; return (v as? NSScrollView).map { [$0] } ?? [] + v.subviews.flatMap { scrollers($0) } }
        func to(_ y: CGFloat, _ v: NSScrollView) { v.contentView.scroll(to: CGPoint(x: 0, y: y)); v.reflectScrolledClipView(v.contentView) }
        func open(_ kind: Kind, _ a: CGFloat, height: CGFloat = 500) async throws -> (Form, NSWindow, NSScrollView) {
            let form = Form(); form.kind = kind; form.a = a
            let w = KeyWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: height), styleMask: [], backing: .buffered, defer: false)
            w.contentView = NSHostingView(rootView: Page(form: form))
            try await settle(w, 1.2)
            form.wants = true; try await settle(w, 0.4); try #require(form.focused)
            return (form, w, try #require(scrollers(w.contentView).first))
        }
        /// At the wider width the next section's header pushes the pinned field partly off the top, and the page goes back up for it.
        @Test func aPinnedFieldPushedPartlyOffGivesThePlaceBack() async throws {
            let (form, window, page) = try await open(.sections, 1000)
            to(990, page)
            try await settle(window, 0.4)
            let place = form.section.minY
            window.setContentSize(CGSize(width: 600, height: 500)); form.a = 800
            try await settle(window, 0.4)
            #expect(abs(form.field.minY) < 2, "all of it shows, not from \(form.field.minY)")
            window.setContentSize(CGSize(width: 300, height: 500)); form.a = 1000
            try await settle(window, 2.5)
            // On screen: the page's own offset also counts what a lazy stack guesses for the parts it hasn't built.
            #expect(abs(form.section.minY - place) < 2, "the section is at \(form.section.minY), not at \(place)")
        }

        /// Going up the page would lose the place and still not show it, wherever its own scroll view is.
        @Test(arguments: [250.0, 350]) func aFieldThatItsOwnScrollViewHidesLeavesThePlaceAlone(place: Double) async throws {
            let (form, window, page) = try await open(.inner, 300, height: 700)
            // The field shows 10 points below the page's top, or 70.
            to(place == 350 ? 240 : 280, try #require(scrollers(page.documentView).first))
            to(place, page)
            try await settle(window, 0.4)
            window.setContentSize(CGSize(width: 600, height: 500)); form.a = 100
            try await settle(window, 2.5)
            #expect(abs(page.contentView.bounds.minY - place) < 2, "not at \(page.contentView.bounds.minY)")
        }

        /// Going up drops the next card, and with it the mark that the place is measured to.
        @Test func aLazyPageComesToRest() async throws {
            let (form, window, page) = try await open(.lazy, 300, height: 700)
            to(290, page)
            try await settle(window, 0.4)
            window.setContentSize(CGSize(width: 600, height: 500)); form.a = 50
            var seen: [CGFloat] = []
            for _ in 0..<100 {
                try await settle(window, 0.04)
                if seen.last != page.contentView.bounds.minY { seen.append(page.contentView.bounds.minY) }
            }
            #expect(seen.count < 6, "it went to \(seen)")
        }
    }
}
#endif
