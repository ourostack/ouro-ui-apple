#if os(macOS)
import AppKit
@testable import OuroHX
import SwiftUI
import Testing

// In that suite, so that they take turns: SwiftUI's fields share one editor between all windows, so a field that takes
// focus here would take it from a field there.
extension KeptFieldTests {
    /// On a Mac, the field being typed in stays in sight in a sheet with more fields than fit, as toasts arrive (#881).
    @Suite(.serialized) @MainActor struct SheetToastFieldTests {
        @MainActor private final class Sender { var toast: OuroToaster? }

        private struct Form: View {
            let sender: Sender
            @Environment(\.ouroToast) private var toast
            @State private var words = Array(repeating: "", count: 14)
            var body: some View {
                OuroSheetBody(title: "Edit recipe", description: nil, hideTitle: false, detents: nil, closeLabel: "Close", close: {}) {
                    VStack(spacing: 12) { ForEach(words.indices, id: \.self) { OuroTextField("Step \($0 + 1)", text: $words[$0]) } }
                } footer: {
                    OuroButton("Save", fullWidth: true) {}
                }
                .onAppear { sender.toast = toast }
            }
        }

        @Test func toastsLeaveTheFieldBeingTypedInInSight() async throws {
            let sender = Sender()
            let window = opened(sender)
            defer { window.close() }

            let laidOut = try await until { fields(in: window).count == 14 && fields(in: window).contains { !whole($0) } }
            #expect(laidOut, "the form never laid out past the sheet")
            // The lowest whole field: any room taken above it pushes it past the edge.
            let field = try #require(fields(in: window).last { whole($0) })
            let toast = try #require(sender.toast)
            for count in 1...3 {
                // The sheet follows only a field being typed in, so a toast that came after the field lost focus says nothing.
                for _ in 0..<5 {
                    _ = try typing(in: field)
                    toast("Saved \(count)", duration: .untilDismissed)
                    try await Task.sleep(for: .seconds(1))
                    if focusedEditor(of: field) != nil { break }
                }
                let shows = try await until { whole(field) }
                #expect(shows, "with \(count) toasts the field shows only \(shown(field)) of \(field.bounds)")
            }
        }

        /// Someone who scrolled on to read the end stays there as toasts come and go, though the first field has the keyboard.
        @Test func toastsLeaveAScrolledFormWhereItIs() async throws {
            let sender = Sender()
            let window = opened(sender)
            defer { window.close() }

            let laidOut = try await until { fields(in: window).count == 14 && fields(in: window).contains { !whole($0) } }
            #expect(laidOut, "the form never laid out past the sheet")
            let first = try #require(fields(in: window).first), last = try #require(fields(in: window).last)
            try #require(window.makeFirstResponder(first))
            last.scrollToVisible(last.bounds)
            let scrolled = try await until { whole(last) && shown(first).isEmpty }
            #expect(scrolled, "the form never scrolled to its end")
            let toast = try #require(sender.toast)
            toast("Saved", duration: .untilDismissed)
            try await Task.sleep(for: .seconds(1))
            #expect(shown(first).isEmpty, "a toast pulled the form back to its first field")
            toast.dismiss()
            try await Task.sleep(for: .seconds(1))
            #expect(shown(first).isEmpty, "a toast leaving pulled the form back to its first field")
        }

        private struct Note: View {
            @State private var words = ""
            var body: some View {
                OuroSheetBody(title: "Add a note", description: nil, hideTitle: false, detents: nil, closeLabel: "Close", close: {}) {
                    TextField("Note", text: $words, axis: .vertical)
                } footer: {
                    OuroButton("Save", fullWidth: true) {}
                }
            }
        }

        /// The line being typed stays in sight once a note is taller than its sheet.
        @Test func aNoteTallerThanTheSheetFollowsTheLineBeingTyped() async throws {
            let window = opened(Note())
            defer { window.close() }

            #expect(try await until { fields(in: window).count == 1 }, "the note never appeared")
            let note = try #require(fields(in: window).first)
            // How many words that takes depends on the size the window gives the sheet.
            for _ in 0..<400 where whole(note) {
                try type("Simmer it slowly and stir it often. ", in: note)
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(try await until { !whole(note) && shown(note).height > 0 }, "the note never outgrew the sheet: it shows \(shown(note)) of \(note.bounds), typed \(note.stringValue.count) characters")
            let follows = try await until {
                if focusedEditor(of: note) == nil { try type("Stir. ", in: note) }
                return shown(note).maxY >= note.bounds.maxY - 1 && shown(note).height > 40
            }
            #expect(follows, "the note shows only \(shown(note)) of \(note.bounds)")
        }

        /// The editor of the field being typed in. A test outside this suite that takes focus takes the editor too.
        private func focusedEditor(of field: NSTextField) -> NSTextView? {
            guard let editor = field.currentEditor() as? NSTextView, field.window?.firstResponder === editor else { return nil }
            return editor
        }

        /// The field's editor, taken back and ready to go on at the end when another window had it.
        private func typing(in field: NSTextField) throws -> NSTextView {
            if let editor = focusedEditor(of: field) { return editor }
            try #require(field.window?.makeFirstResponder(field) == true)
            let editor = try #require(focusedEditor(of: field))
            editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
            return editor
        }

        private func type(_ words: String, in field: NSTextField) throws {
            let editor = try typing(in: field)
            editor.insertText(words, replacementRange: editor.selectedRange())
        }

        private func opened(_ sender: Sender) -> NSWindow { opened(Form(sender: sender).ouroToaster()) }

        private func opened(_ view: some View) -> NSWindow {
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 420, height: 640), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: view.ouroTheme(.pearl).frame(width: 420, height: 640))
            window.alphaValue = 0
            window.orderBack(nil)
            return window
        }

        /// The part of a field in sight. A view that doesn't clip has a `visibleRect` that reaches past its own edges, so
        /// a field scrolled away still has one.
        private func shown(_ field: NSTextField) -> CGRect { field.visibleRect.intersection(field.bounds) }
        private func whole(_ field: NSTextField) -> Bool { field.bounds.height > 0 && shown(field).height >= field.bounds.height - 0.5 }

        /// The form's fields, top first.
        private func fields(in window: NSWindow) -> [NSTextField] {
            func all(_ view: NSView) -> [NSTextField] { (view as? NSTextField).map { [$0] } ?? view.subviews.flatMap { all($0) } }
            return (window.contentView.map { all($0) } ?? []).sorted { $0.convert($0.bounds, to: nil).minY > $1.convert($1.bounds, to: nil).minY }
        }

        private func until(_ holds: () throws -> Bool) async throws -> Bool {
            for _ in 0..<100 {
                if try holds() { return true }
                try await Task.sleep(for: .milliseconds(50))
            }
            return try holds()
        }
    }
}
#endif
