#if os(macOS)
import AppKit
import OuroHX
import SwiftUI
import Testing

/// A click half-way across a field lands on the field at every height, its exact middle included, in every theme (#606). On
/// macOS 15 and 26 the outline of the message box was wrong about that middle, where a UI test clicks, so typing went nowhere.
/// Whether it fails turns on the box's height and the theme's corner. macOS 27 gives the field the click either way, so this
/// proves nothing there.
///
/// It asks AppKit where a click would land and sends none: a field follows the mouse in a loop of its own, and the end of that
/// loop also ends the test runner's, which quits as if every test had passed. `JumpFocusTests` clicks and types for real.
@Suite(.serialized) @MainActor struct FieldClickTests {
    private enum Field: CaseIterable { case composer, twoLines, textField }

    @Test func aClickLandsOnTheField() async throws {
        let shown = OuroThemeName.allCases.flatMap { theme in Field.allCases.map { (name: "\($0) in \(theme.rawValue)", window: window($0, theme)) } }
        defer { for one in shown { one.window.close() } }

        // The pages lay out over a few turns, and the answer needs the fields at rest: in one place for half a second.
        var places: [NSRect] = [], still = 0
        for _ in 0..<200 where still < 10 {
            try await Task.sleep(for: .milliseconds(50))
            let now = shown.compactMap { Self.input(in: $0.window).map { $0.convert($0.bounds, to: nil) } }
            still = now == places && now.count == shown.count ? still + 1 : 0
            places = now
        }
        try #require(still == 10, "\(places.count) of \(shown.count) fields came to rest")

        for (one, frame) in zip(shown, places) {
            let target = try #require(Self.input(in: one.window)), whole = try #require(one.window.contentView?.superview)
            // Up from the middle and down from it, a quarter point at a time, so the middle itself is always one of them.
            let reach = (frame.height / 2 - 0.5).rounded(.down)
            let missed = stride(from: -reach, through: reach, by: 0.25).filter { up in
                whole.hitTest(NSPoint(x: frame.midX, y: frame.midY + up))?.isDescendant(of: target) != true
            }
            #expect(missed.isEmpty, "\(one.name), \(frame.height) high: a click misses it this far from its middle: \(missed)")
        }
    }

    private func window(_ field: Field, _ theme: OuroThemeName) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 390, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Page(field: field, text: field == .twoLines ? "one\ntwo" : "").ouroTheme(theme))
        window.alphaValue = 0 // nobody needs to see it
        window.orderBack(nil)
        return window
    }

    private struct Page: View {
        let field: Field
        @State var text: String
        var body: some View {
            Group {
                switch field {
                case .composer, .twoLines: OuroComposer("Message Ouro", text: $text) { _ in }
                case .textField: OuroTextField("Name", text: $text)
                }
            }
            .padding(20)
        }
    }

    private static func input(in window: NSWindow) -> NSTextField? { window.contentView.flatMap(input) }
    private static func input(in view: NSView) -> NSTextField? {
        (view as? NSTextField) ?? view.subviews.lazy.compactMap { input(in: $0) }.first
    }
}
#endif
