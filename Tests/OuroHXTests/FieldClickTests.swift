#if os(macOS)
import AppKit
import OuroHX
import SwiftUI
import Testing

/// A click anywhere on a field lands on the field, its exact middle included (#606). On macOS 15 and 26 the frame drawn over
/// the message box took a click at that middle, where a UI test clicks, so typing went nowhere. macOS 27 gives the field the
/// click either way, so this proves nothing there.
///
/// It asks AppKit where a click would land and sends none: a field follows the mouse in a loop of its own, and the end of that
/// loop also ends the test runner's, which quits as if every test had passed. `JumpFocusTests` clicks and types for real.
@Suite(.serialized) @MainActor struct FieldClickTests {
    enum Field: CaseIterable { case composer, textField }

    @Test(arguments: Field.allCases)
    func aClickLandsOnTheField(_ field: Field) async throws {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 390, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Page(field: field).ouroTheme(.pearl))
        window.alphaValue = 0 // nobody needs to see it
        window.orderBack(nil)
        defer { window.close() }

        // The page lays out over a few turns, and the answer needs the field at rest: in one place for half a second.
        var found: NSTextField?, frame = NSRect.zero, still = 0
        for _ in 0..<200 where still < 10 {
            try await Task.sleep(for: .milliseconds(50))
            guard let input = window.contentView.flatMap(Self.input) else { continue }
            found = input
            let now = input.convert(input.bounds, to: nil)
            still = now == frame ? still + 1 : 0
            frame = now
        }
        try #require(still == 10, "the field never came to rest")
        let target = try #require(found), whole = try #require(window.contentView?.superview)
        // Every quarter point down the middle, so the half-way line itself is one of them.
        let missed = stride(from: 0.5, through: frame.height - 0.5, by: 0.25).compactMap { up -> String? in
            let hit = whole.hitTest(NSPoint(x: frame.midX, y: frame.minY + up))
            return hit?.isDescendant(of: target) == true ? nil : "\(up) up lands on \(hit.map { "\(type(of: $0))" } ?? "nothing")"
        }
        #expect(missed.isEmpty, "of a field \(frame.height) high: \(missed)")
    }

    private struct Page: View {
        let field: Field
        @State private var text = ""
        var body: some View {
            Group {
                switch field {
                case .composer: OuroComposer("Message Ouro", text: $text) { _ in }
                case .textField: OuroTextField("Name", text: $text)
                }
            }
            .padding(20)
        }
    }

    private static func input(in view: NSView) -> NSTextField? {
        (view as? NSTextField) ?? view.subviews.lazy.compactMap { input(in: $0) }.first
    }
}
#endif
