#if os(macOS)
import AppKit
@testable import OuroA2UI
import SwiftUI
import Testing

// In that suite, so that they take turns: a window that takes the focus here makes its fields lose it.
extension KeptFieldTests {
    /// What a person types in a `Screen.TextField`, typed into the real field of a window nobody sees.
    @Suite(.serialized) @MainActor struct ScreenTypingTests {
        /// An app whose screen is a field and a part that presses. It answers as slowly as the test says.
        @MainActor @Observable final class App {
            var tree: ComposedNode
            var isShown = true
            @ObservationIgnored var heard: [String] = []
            @ObservationIgnored var delay: Duration = .zero
            @ObservationIgnored var answer: (OuroScreenEvent, ComposedNode) -> ComposedNode = { $1 }
            @ObservationIgnored var problems: [ComposedTreeProblem] = []
            @ObservationIgnored var press: () -> Void = {}
            /// Where an `App.Sheet` shows what's in it.
            @ObservationIgnored var sheet: NSWindow?

            @ObservationIgnored let catalog: OuroScreenCatalog

            init(_ tree: ComposedNode) throws {
                self.tree = tree
                let press: A2UIJSON = .object(["description": .string("It was pressed.")])
                catalog = try OuroScreenCatalog(parts: .object(["App.Press": .object(["description": .string("Presses."), "namedBy": .string("label"), "events": .object(["press": press]),
                    "props": .object(["label": .object(["description": .string("Its name."), "type": .object(["kind": .string("string")])])])]),
                    "App.Sheet": .object(["description": .string("Shows its children in a window of their own."), "props": .object(["children": .object(["description": .string("What is in it."), "type": .object(["kind": .string("children")])])])])]))
            }

            func take(_ event: OuroScreenEvent) async -> ComposedNode {
                heard.append(written(event))
                let now = tree
                if delay > .zero { try? await Task.sleep(for: delay) }
                tree = answer(event, now)
                return tree
            }

            private func written(_ event: OuroScreenEvent) -> String {
                let value = event.value.map { " \($0["text"]?.string ?? "") \(Int($0["edit"]?.number ?? -1))" } ?? ""
                return "\(event.id) \(event.event)\(value)"
            }
        }

        private struct Page: View {
            let app: App
            var body: some View {
                if app.isShown {
                    OuroScreen(app.tree, catalog: app.catalog,
                               components: ["App.Press": OuroScreenComponent { part in
                                   let _ = app.press = { part.emit("press") }
                                   Text("Press")
                               }, "App.Sheet": OuroScreenComponent { InSheet(window: app.sheet, children: $0.children) }]) { await app.take($0) } onProblems: { app.problems += $0 }
                        .frame(width: 320, height: 300)
                }
            }
        }

        /// As a Mac's sheet does, with a window nobody sees.
        private struct InSheet: NSViewRepresentable {
            let window: NSWindow?
            let children: OuroScreenChildren
            func makeNSView(context: Context) -> NSView {
                window?.contentView = NSHostingView(rootView: children)
                return NSView()
            }
            func updateNSView(_ view: NSView, context: Context) {}
        }

        /// SwiftUI gives focus only in a key window, and this one never takes the keyboard from the person at the Mac.
        private final class KeyWindow: NSWindow {
            override var isKeyWindow: Bool { true }
            override var canBecomeKey: Bool { true }
        }

        /// The window, and the field's own editor, which gets what a keyboard or an input method sends.
        @MainActor private final class Shown {
            let app: App
            let window = KeyWindow(contentRect: CGRect(x: 0, y: 0, width: 320, height: 300), styleMask: [.titled], backing: .buffered, defer: false)

            init(_ app: App) async throws {
                self.app = app
                window.isReleasedWhenClosed = false
                window.contentView = NSHostingView(rootView: Page(app: app))
                window.alphaValue = 0
                window.orderBack(nil)
                window.becomeKey()
                try await until("the field") { self.input != nil }
            }

            private var place: NSWindow { app.sheet ?? window }
            var input: NSTextField? { place.contentView.flatMap(Self.input) }
            private static func input(in view: NSView) -> NSTextField? {
                (view as? NSTextField) ?? view.subviews.lazy.compactMap { input(in: $0) }.first
            }

            func editor() throws -> NSTextView {
                if let now = input?.currentEditor() as? NSTextView { return now }
                place.makeFirstResponder(input)
                let editor = try #require(input?.currentEditor() as? NSTextView)
                editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
                return editor
            }

            func type(_ words: String) throws { try editor().insertText(words, replacementRange: NSRange(location: NSNotFound, length: 0)) }
            func compose(_ word: String) throws {
                try editor().setMarkedText(word, selectedRange: NSRange(location: word.utf16.count, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
            }
            var text: String? { (input?.currentEditor() as? NSTextView)?.string ?? input?.stringValue }

            func until(_ what: String, _ isSo: () -> Bool) async throws {
                for _ in 0..<400 where !isSo() { try await Task.sleep(for: .milliseconds(10)) }
                try #require(isSo(), "waited for \(what); text \(text ?? "none"), heard \(app.heard), problems \(app.problems)")
            }
            func close() { window.contentView = nil; window.close() }
        }

        private static func screen(_ text: String = "", edit: String? = nil, in box: String? = nil, a kind: String = "Stack", _ more: A2UIObject = [:], hasField: Bool = true, hasPress: Bool = true) -> ComposedNode {
            var props = more
            props["label"] = .string("Name")
            props["text"] = .string(text)
            if let edit { props["edit"] = .string(edit) }
            var field = ComposedNode(id: "name", component: "Screen.TextField", props: props)
            if let box { field = ComposedNode(id: box, component: kind, props: [:], children: [field]) }
            let press = ComposedNode(id: "go", component: "App.Press", props: ["label": .string("Go")])
            return ComposedNode(id: "screen", component: "Stack", props: [:], children: (hasField ? [field] : []) + (hasPress ? [press] : []))
        }

        /// Keeps each change and gives it back, as an app does.
        private static func keeps(_ event: OuroScreenEvent, _ now: ComposedNode) -> ComposedNode {
            guard event.event == "change", let value = event.value else { return now }
            return screen(value["text"]!.string!, edit: String(Int(value["edit"]!.number!)))
        }

        private static let pause = OuroTypedField.pause + .milliseconds(250)

        @Test func fastTypingLosesNothingWhileSlowTreesArrive() async throws {
            let app = try App(Self.screen())
            app.delay = .milliseconds(300)
            app.answer = Self.keeps
            let shown = try await Shown(app)
            defer { shown.close() }
            let words = "a field that is never behind"
            for (i, letter) in words.enumerated() {
                try shown.type(String(letter))
                if i % 9 == 8 { app.press() }
                try await Task.sleep(for: .milliseconds(30))
                #expect(shown.text == String(words.prefix(i + 1)))
            }
            try await shown.until("the last change") { app.heard.last == "name change \(words) \(words.count)" && app.tree == Self.screen(words, edit: "\(words.count)") }
            #expect(shown.text == words)
        }

        @Test func anOlderAnswerNeverUndoesNewerTypingButTheLatestOneCounts() async throws {
            let app = try App(Self.screen())
            let shown = try await Shown(app)
            defer { shown.close() }
            try shown.type("a")
            try shown.type("b")
            app.tree = Self.screen("OLD", edit: "1")
            try await Task.sleep(for: .milliseconds(100))
            #expect(shown.text == "ab")
            app.tree = Self.screen("AB", edit: "2")
            try await shown.until("the app's own spelling") { shown.text == "AB" }
        }

        @Test func aPressStraightAfterTypingComesAfterTheChange() async throws {
            let app = try App(Self.screen())
            app.answer = Self.keeps
            let shown = try await Shown(app)
            defer { shown.close() }
            try shown.type("Ada")
            app.press()
            try await shown.until("both") { app.heard.count == 2 }
            #expect(app.heard == ["name change Ada 1", "go press"])
            try await Task.sleep(for: Self.pause)
            #expect(app.heard.count == 2, "the pause has nothing new to tell")
        }

        @Test func aFieldCountsOnFromTheTreeAfterARestart() async throws {
            let app = try App(Self.screen("Ada", edit: "4"))
            let shown = try await Shown(app)
            defer { shown.close() }
            #expect(shown.text == "Ada")
            try shown.type("!")
            try await shown.until("the change") { !app.heard.isEmpty }
            #expect(app.heard == ["name change Ada! 5"])
        }

        @Test func aHalfComposedWordOutlivesATreeAndIsFinishedBeforeAPress() async throws {
            let app = try App(Self.screen())
            let shown = try await Shown(app)
            defer { shown.close() }
            try shown.compose("に")
            try shown.compose("にほ")
            try await Task.sleep(for: .milliseconds(50))
            // Its edit is the field's latest: macOS says nothing of a word until it is finished.
            app.tree = Self.screen("x", ["description": .string("As on your passport")])
            try await Task.sleep(for: Self.pause)
            #expect(try shown.editor().hasMarkedText())
            #expect(shown.text == "にほ")
            #expect(app.heard.isEmpty, "a half word isn't a pause in typing")

            try shown.type("日本")
            try await shown.until("the change") { !app.heard.isEmpty }
            #expect(app.heard == ["name change 日本 1"])
            #expect(shown.text == "日本")

            app.answer = Self.keeps
            try shown.compose("ご")
            app.press()
            try await shown.until("both") { app.heard.count == 3 }
            #expect(app.heard.dropFirst() == ["name change 日本ご 2", "go press"])
            #expect(try !shown.editor().hasMarkedText())
        }

        @Test func aHalfComposedWordGivenUpLetsTheNewestTreeIn() async throws {
            let app = try App(Self.screen("a"))
            let shown = try await Shown(app)
            defer { shown.close() }
            try shown.compose("に")
            try await Task.sleep(for: .milliseconds(50))
            app.tree = Self.screen("b")
            try await Task.sleep(for: .milliseconds(200))
            #expect(shown.text == "aに")
            try shown.compose("")
            try await shown.until("the newest tree's text") { shown.text == "b" }
            #expect(app.heard.isEmpty)
        }

        @Test func returnSubmitsAfterTheChange() async throws {
            let app = try App(Self.screen())
            app.answer = Self.keeps
            let shown = try await Shown(app)
            defer { shown.close() }
            try shown.type("Ada")
            try shown.editor().insertNewline(nil)
            try await shown.until("both") { app.heard.count == 2 }
            #expect(app.heard == ["name change Ada 1", "name submit"])
            // Moving on from the field isn't Return.
            shown.window.makeFirstResponder(nil)
            try await Task.sleep(for: .milliseconds(200))
            #expect(app.heard.count == 2)
        }

        @Test func movingAFieldKeepsWhatIsTypedInItAndThePersonsPlace() async throws {
            let app = try App(Self.screen())
            let shown = try await Shown(app)
            defer { shown.close() }
            try shown.type("Aa")
            try shown.editor().setSelectedRange(NSRange(location: 1, length: 0))
            try shown.compose("に")
            // SwiftUI hears of the focus a moment later.
            try await Task.sleep(for: .milliseconds(200))
            let before = shown.input
            app.tree = Self.screen(in: "box")
            // Nothing here gives the new field focus: the screen has to.
            try await shown.until("the moved field with focus") { shown.input !== before && shown.input?.currentEditor() != nil }
            try await Task.sleep(for: .milliseconds(100))
            #expect(shown.text == "Aにa")
            #expect(try shown.editor().selectedRange() == NSRange(location: 2, length: 0))
            try shown.type("d")
            try await shown.until("the change") { app.heard.last == "name change Aにda 3" }
        }

        @Test func anotherWindowsWordsAreNeverTakenForThisOnes() async throws {
            let app = try App(Self.screen())
            let shown = try await Shown(app)
            defer { shown.close() }
            app.tree = Self.screen("Ada", edit: "1")
            try await Task.sleep(for: .milliseconds(100))
            try shown.type("B")
            app.press()
            try await shown.until("both") { app.heard.count == 2 }
            #expect(app.heard == ["name change B 2", "go press"])
            #expect(shown.text == "B")

            // The other window typed since, and a press here doesn't undo it.
            app.tree = Self.screen("Ada L", edit: "3")
            try await Task.sleep(for: .milliseconds(100))
            app.press()
            try await shown.until("the press") { app.heard.count == 3 }
            #expect(app.heard.last == "go press")
        }

        @Test func aHalfComposedWordInAnotherWindowIsLeftAlone() async throws {
            let one = try await Shown(App(Self.screen())), two = try await Shown(App(Self.screen()))
            defer { one.close(); two.close() }
            // Both ways round, as one of the windows is always in front.
            for (here, there) in [(one, two), (two, one)] {
                try there.editor().unmarkText()
                let mine = (here.text ?? "") + "a"
                try here.type("a")
                try there.compose("に")
                here.app.press()
                try await here.until("the press") { here.app.heard.last == "go press" }
                here.app.heard = []
                #expect(here.text == mine)
                #expect(try there.editor().hasMarkedText())
            }
        }

        @Test func aHalfComposedWordInASheetIsFinishedBeforeAPress() async throws {
            let app = try App(Self.screen(in: "box", a: "App.Sheet"))
            let sheet = KeyWindow(contentRect: CGRect(x: 0, y: 0, width: 320, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
            sheet.isReleasedWhenClosed = false
            sheet.alphaValue = 0
            sheet.orderBack(nil)
            sheet.becomeKey()
            app.sheet = sheet
            let shown = try await Shown(app)
            defer {
                shown.close()
                sheet.contentView = nil
                sheet.close()
            }
            try shown.type("a")
            try shown.compose("に")
            app.press()
            try await shown.until("the press") { app.heard.last == "go press" }
            #expect(app.heard.first?.hasPrefix("name change aに ") == true)
            #expect(try !shown.editor().hasMarkedText())
        }

        @Test func aFieldThatLeavesTellsItsLastWordsOnce() async throws {
            let app = try App(Self.screen())
            let shown = try await Shown(app)
            defer { shown.close() }
            try shown.type("Ada")
            app.tree = Self.screen(hasField: false)
            try await shown.until("the change") { !app.heard.isEmpty }
            try await Task.sleep(for: Self.pause)
            #expect(app.heard == ["name change Ada 1"])

            // One that comes back is a new field.
            app.tree = Self.screen("B")
            try await shown.until("the field again") { shown.text == "B" }
            app.heard = []
            try shown.type("o")
            try await shown.until("the change") { !app.heard.isEmpty }
            #expect(app.heard == ["name change Bo 1"])
        }

        @Test func aScreenThatLeavesTellsItsLastWords() async throws {
            let app = try App(Self.screen())
            let shown = try await Shown(app)
            defer { shown.close() }
            try shown.type("Ada")
            app.isShown = false
            try await shown.until("the change") { !app.heard.isEmpty }
            try await Task.sleep(for: Self.pause)
            #expect(app.heard == ["name change Ada 1"])
        }

        /// An app that started again can have lost an edit it was told of.
        @Test func anEditTheTreeLacksGoesAgainBeforeAPress() async throws {
            let app = try App(Self.screen())
            let shown = try await Shown(app)
            defer { shown.close() }
            app.press()
            try await shown.until("the press") { app.heard.count == 1 }
            try shown.type("Ada")
            try await shown.until("the change") { app.heard.count == 2 }
            app.press()
            try await shown.until("both") { app.heard.count == 4 }
            #expect(app.heard == ["go press", "name change Ada 1", "name change Ada 1", "go press"])
        }
    }
}
#endif
