#if os(macOS)
import AppKit
@testable import OuroHX
import SwiftUI
import Testing

/// A dialog that opens while someone is typing, and one that opens over another, in a Mac window with a real Escape.
extension ReplayKitTests {
    enum Field: CaseIterable, Sendable { case line, wrapping, password, notes }
    enum Caret: CaseIterable, Sendable { case end, middle, word }
    enum Over: CaseIterable, Sendable { case dialogInside, confirmInside, dialogBeside, confirmBeside }

    /// #821: AppKit selects all of a field's text as focus comes back to it, so the next key replaced everything typed.
    @Test(.enabled(if: ReplayWindow.keyboardNavigation), arguments: Field.allCases, Caret.allCases)
    func typingGoesOnWhereItWas(_ field: Field, _ caret: Caret) async throws {
        try await typing(in: field) { page in
            let (selected, expected) = switch caret {
            case .end: (NSRange(location: 10, length: 0), "Lemon orzoZ")
            case .middle: (NSRange(location: 5, length: 0), "LemonZ orzo")
            case .word: (NSRange(location: 6, length: 4), "Lemon Z")
            }
            try page.editor.setSelectedRange(selected)
            try await page.openThenEscape()
            #expect(try page.editor.selectedRange() == selected)
            try await page.type("Z")
            #expect(page.app.text == expected)
        }
    }

    /// The old place means nothing in other text, so typing goes on at its end.
    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func typingGoesOnAfterTextTheDialogChanged() async throws {
        try await typing(in: .line) { page in
            try page.editor.setSelectedRange(NSRange(location: 5, length: 0))
            try await page.openThenEscape { page.app.text = "Lemon orzo for two" }
            try await page.type("Z")
            #expect(page.app.text == "Lemon orzo for twoZ")
        }
    }

    /// #822: Escape closed the dialog underneath and left the one on top.
    @Test(.enabled(if: ReplayWindow.keyboardNavigation), arguments: Over.allCases)
    func escapeClosesOnlyTheDialogOnTop(_ over: Over) async throws {
        try await ReplayWindow.runEvents()
        let app = NestedPage.App()
        let stage = ReplayWindow(NestedPage(app: app, over: over), size: CGSize(width: 700, height: 600))
        do {
            try await settle()
            app.outer = true
            try await wait("focus in the outer dialog") { stage.window.firstResponder is NSTextView }
            try await settle()
            let before = stage.focused
            app.inner = true
            try await wait("focus in the inner dialog") { stage.focused != nil && stage.focused != before }
            try await settle()
            try await escape(stage) { !app.inner || !app.outer }
            #expect(!app.inner)
            #expect(app.outer)
            #expect(stage.focused == before)
            if app.outer, !app.inner {
                try await escape(stage) { !app.outer }
                #expect(!app.outer)
            }
        } catch {
            await stage.close()
            throw error
        }
        await stage.close()
    }

    /// #894: a dialog in a window shorter than it is scrolls, however short the window.
    @Test(arguments: [240, 100]) func aDialogInAShortWindowScrolls(height: CGFloat) async throws {
        try await ReplayWindow.runEvents()
        let page = Color.clear.ouroDialog("Edit note", isPresented: .constant(true)) {
            ForEach(1..<9) { Text("Step \($0): stir it slowly and taste it often.") }
        } actions: {
            OuroButton("Save") {}
        }
        let stage = ReplayWindow(page, size: CGSize(width: 500, height: height))
        do {
            try await wait("the dialog to scroll") {
                stage.window.contentView.map(scrolls) ?? false
            }
        } catch {
            await stage.close()
            throw error
        }
        await stage.close()
    }

    /// Content with no height of its own, such as a list, fills the room a dialog has, as it did before dialogs scrolled.
    @Test func contentWithNoHeightOfItsOwnFillsADialog() async throws {
        let all = try await height(ofFillerIn: { $0 }), some = try await height(ofFillerIn: { AnyView($0.frame(maxHeight: 200)) })
        #expect(all > 300)
        // Within half a point, for rounding.
        #expect(abs(some - 200) < 0.5, "\(some)")
    }

    @MainActor @Observable fileprivate final class Steps { var count = 5 }

    private struct GrowingPage: View {
        let steps: Steps
        var body: some View {
            Color.clear.ouroDialog("Edit recipe", isPresented: .constant(true)) {
                ForEach(0..<steps.count, id: \.self) { _ in Color.gray.frame(height: 20) }
            } actions: {
                OuroButton("Save") {}
            }
        }
    }

    /// A dialog with room to spare grows with its content, and nothing in it scrolls.
    @Test func anOpenDialogGrowsWithItsContent() async throws {
        try await ReplayWindow.runEvents()
        let steps = Steps()
        let stage = ReplayWindow(GrowingPage(steps: steps), size: CGSize(width: 500, height: 600))
        do {
            try await settle()
            steps.count = 10
            try await settle()
            #expect(stage.window.contentView.map(scrolls) == false)
        } catch {
            await stage.close()
            throw error
        }
        await stage.close()
    }

    /// Whether a scroll view in it has more than it shows.
    private func scrolls(_ view: NSView) -> Bool {
        if let scroll = view as? NSScrollView, let all = scroll.documentView?.frame.height, all > scroll.contentView.bounds.height + 1 { return true }
        return view.subviews.contains(where: scrolls)
    }

    private func height(ofFillerIn frame: @escaping (AnyView) -> AnyView) async throws -> CGFloat {
        try await ReplayWindow.runEvents()
        final class Seen { var height: CGFloat = 0 }
        let seen = Seen()
        let page = Color.clear.ouroDialog("Choose a cookbook", isPresented: .constant(true)) {
            frame(AnyView(Color.clear.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { seen.height = $0 }))
        } actions: {
            OuroButton("Save") {}
        }
        let stage = ReplayWindow(page, size: CGSize(width: 500, height: 600))
        do { try await settle() } catch {
            await stage.close()
            throw error
        }
        await stage.close()
        return seen.height
    }

    private func typing(in field: Field, _ body: (TypingStage) async throws -> Void) async throws {
        try await ReplayWindow.runEvents()
        let app = TypingPage.App()
        let stage = ReplayWindow(TypingPage(app: app, field: field), size: CGSize(width: 700, height: 600))
        do {
            try await settle()
            try await body(TypingStage(app: app, stage: stage, tests: self))
        } catch {
            await stage.close()
            throw error
        }
        await stage.close()
    }

    /// Long enough for a dialog to finish moving and for focus to land.
    fileprivate func settle() async throws { try await Task.sleep(for: .milliseconds(700)) }

    fileprivate func wait(_ what: String, _ done: () -> Bool) async throws {
        for _ in 0..<100 {
            if done() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw ReplayError("waited 5 seconds for \(what)")
    }

    /// Presses Escape, and once more if nothing closed: SwiftUI can miss the first key after code moved focus.
    fileprivate func escape(_ stage: ReplayWindow, closed: () -> Bool) async throws {
        for _ in 0..<2 where !closed() {
            try stage.key("Escape")
            try await settle()
        }
        guard closed() else { throw ReplayError("Escape closed nothing") }
        try await settle()
    }
}

@MainActor private struct TypingStage {
    let app: TypingPage.App
    let stage: ReplayWindow
    let tests: ReplayKitTests

    /// The page's own field, being edited.
    var editor: NSTextView {
        get throws {
            let field = try field
            if stage.window.firstResponder !== field, OuroFocusReturn.focused(in: stage.window) !== field { stage.window.makeFirstResponder(field) }
            guard let editor = stage.window.firstResponder as? NSTextView else { throw ReplayError("the field has no editor") }
            return editor
        }
    }

    private var field: NSView {
        get throws {
            func under(_ view: NSView) -> NSView? {
                if (view as? NSTextField)?.isEditable == true || (view as? NSTextView)?.isEditable == true { return view }
                return view.subviews.lazy.compactMap(under).first
            }
            guard let field = stage.window.contentView.flatMap(under) else { throw ReplayError("no field on the page") }
            return field
        }
    }

    func openThenEscape(meanwhile: () -> Void = {}) async throws {
        let field = try field
        app.open = true
        try await tests.wait("focus in the dialog") {
            let now = OuroFocusReturn.focused(in: stage.window)
            return now is NSTextField && now !== field
        }
        try await tests.settle()
        meanwhile()
        try await tests.settle()
        try await tests.escape(stage) { !app.open }
        // Focus has to be back by itself: `editor` would put it there.
        guard OuroFocusReturn.focused(in: stage.window) === field else { throw ReplayError("focus did not go back to the field") }
    }

    func type(_ words: String) async throws {
        let editor = try editor
        editor.insertText(words, replacementRange: NSRange(location: NSNotFound, length: 0))
        try await tests.settle()
    }
}

private struct TypingPage: View {
    @MainActor @Observable final class App {
        var text = "Lemon orzo"
        var open = false
        var name = ""
    }
    @Bindable var app: App
    let field: ReplayKitTests.Field

    var body: some View {
        Group {
            switch field {
            case .line: TextField("Title", text: $app.text)
            case .wrapping: TextField("Title", text: $app.text, axis: .vertical)
            case .password: SecureField("Password", text: $app.text)
            case .notes: TextEditor(text: $app.text)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ouroDialog("Session ended", isPresented: $app.open) { OuroTextField("Name", text: $app.name) } actions: { OuroButton("Sign in") { app.open = false } }
    }
}

private struct NestedPage: View {
    @MainActor @Observable final class App {
        var outer = false
        var inner = false
        var name = "Lemon orzo"
    }
    @Bindable var app: App
    let over: ReplayKitTests.Over

    var body: some View {
        Color.clear
            .ouroDialog("Edit recipe", isPresented: $app.outer) {
                VStack {
                    OuroTextField("Name", text: $app.name)
                    OuroButton("Delete") { app.inner = true }
                        .modifier(Inner(app: app, kind: over == .dialogInside ? .dialog : over == .confirmInside ? .confirm : nil))
                }
            } actions: {
                OuroButton("Save") { app.outer = false }
            }
            .modifier(Inner(app: app, kind: over == .dialogBeside ? .dialog : over == .confirmBeside ? .confirm : nil))
    }

    private struct Inner: ViewModifier {
        enum Kind { case dialog, confirm }
        @Bindable var app: App
        let kind: Kind?

        func body(content: Content) -> some View {
            switch kind {
            case .dialog: content.ouroDialog("Delete it?", isPresented: $app.inner) { Text("It can't come back.") } actions: { OuroButton("Keep") { app.inner = false } }
            case .confirm: content.ouroConfirmDialog("Delete it?", isPresented: $app.inner, confirmLabel: "Delete") {}
            case nil: content
            }
        }
    }
}
#endif
