#if os(macOS)
import AppKit
import OuroA2UI
@testable import OuroHX
import SwiftUI
import Testing

/// `Screen.ConfirmDialog` on a real window, answered as a person answers it.
extension ReplayKitTests {
    /// An app that shows whatever tree it was last given, and keeps showing it whatever it hears unless `next` says otherwise.
    @MainActor @Observable final class Asking {
        var tree: ComposedNode
        var heard: [String] = []
        @ObservationIgnored var problems: [ComposedTreeProblem] = []
        @ObservationIgnored var next: (OuroScreenEvent) -> ComposedNode?

        init(_ tree: ComposedNode, next: @escaping (OuroScreenEvent) -> ComposedNode? = { _ in nil }) { (self.tree, self.next) = (tree, next) }
    }

    private struct AskingView: View {
        let app: Asking
        var margin: CGFloat = 20
        var body: some View {
            OuroScreen(app.tree) { event in
                app.heard.append("\(event.event) \(event.id) \(event.origin?.rawValue ?? "?")")
                if let next = app.next(event) { app.tree = next }
                return app.tree
            } onProblems: { app.problems += $0 }
                .padding(margin)
        }
    }

    private static let size = CGSize(width: 480, height: 420)

    private func ask(_ app: Asking, margin: CGFloat = 20) async throws -> ReplayWindow {
        try await ReplayWindow.runEvents()
        return ReplayWindow(AskingView(app: app, margin: margin).frame(width: Self.size.width, height: Self.size.height).ouroTheme(.pearl), size: Self.size)
    }

    private static func question(_ id: String = "sure", _ more: A2UIObject = [:]) -> ComposedNode {
        var props: A2UIObject = ["title": .string("Delete recipe?"), "confirmLabel": .string("Delete"), "tone": .string("destructive")]
        for (name, value) in more.pairs { props[name] = value }
        return ComposedNode(id: id, component: "Screen.ConfirmDialog", props: props)
    }

    private static func press(_ id: String, _ label: String) -> ComposedNode {
        ComposedNode(id: id, component: "Screen.Button", props: ["label": .string(label)])
    }

    private static func list(_ children: ComposedNode...) -> ComposedNode { ComposedNode(id: "list", component: "Stack", props: [:], children: children) }

    /// SwiftUI can miss a key straight after code moved focus, so it is pressed again until the app hears it.
    private func escape(in window: ReplayWindow, until done: () -> Bool) async throws {
        for _ in 0..<5 where !done() {
            try window.key("Escape")
            for _ in 0..<12 where !done() { try await Task.sleep(for: .milliseconds(50)) }
        }
        guard done() else { throw ReplayError("Escape did nothing") }
    }

    private func focused(_ name: String, in window: ReplayWindow) async throws {
        var at: CGRect?, button: CGRect?
        for _ in 0..<80 {
            (at, button) = (window.focused, window.nodes.last { $0.role == "AXButton" && $0.name == name }?.frame)
            if let at, let button, button.insetBy(dx: -4, dy: -4).contains(CGPoint(x: at.midX, y: at.midY)) { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw ReplayError("focus is at \(at.map { "\($0)" } ?? "nothing"), and \(name) at \(button.map { "\($0)" } ?? "nowhere")")
    }

    private func gone(_ words: String, in window: ReplayWindow) async throws {
        try await until("\(words) never went") { !window.nodes.contains { $0.name == words } }
    }

    /// The cases of `confirm-dialog.spec.json`: what is read, and where Tab goes.
    @Test func aQuestionDoesWhatItsSpecSays() async throws {
        let cases = try #require(A2UIJSON.parse(Data(contentsOf: ComponentSpecTests.root.appending(path: "confirm-dialog.spec.json")))["cases"]?.array)
        #expect(cases.count == 3)
        for one in cases {
            let id = one["id"]?.string ?? "?", told = one["agent"]?["children"]?.array ?? []
            var props = one["props"]?.object ?? [:]
            // A screen's question carries the action's words, and never the action.
            if props["action"] != nil {
                var words = A2UIObject()
                for (name, value) in props.pairs where name != "action" { words[name] = value }
                words["description"] = told.first { $0["role"]?.string == "text" }?["name"]
                props = words
            }
            let app = Asking(Self.list(Self.press("behind", "Behind"), ComposedNode(id: "sure", component: "Screen.ConfirmDialog", props: props)))
            let window = try await ask(app)
            let order = (one["focusOrder"]?.array ?? []).compactMap { $0["name"]?.string }
            _ = try await atRest(order[0], in: window)
            let read = window.nodes.map { "\($0.role) \($0.name) \($0.value ?? "")" }
            #expect(!window.nodes.contains { $0.name == "Behind" }, "\(id): what is behind is read: \(read)")
            for part in told {
                let role = ["heading": "AXHeading", "button": "AXButton", "text": "AXStaticText"][part["role"]?.string ?? ""], name = part["name"]?.string
                #expect(window.nodes.contains { $0.role == role && ($0.name == name || $0.value as? String == name) }, "\(id): no \(role ?? "?") \(name ?? "?"): \(read)")
            }
            if props["busy"] == .bool(true) {
                #expect(window.nodes.contains { $0.name == "Delete" && $0.value as? String == "Delete, in progress" }, "\(id): \(read)")
            }
            if ReplayWindow.keyboardNavigation {
                try await focused(order[0], in: window)
                try window.key("Tab")
                try await focused(order[1], in: window)
                // And it stays inside.
                try window.key("Tab")
                try await focused(order[0], in: window)
            }
            #expect(app.problems.isEmpty, "\(id): \(app.problems)")
            await window.close()
        }
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func aQuestionTellsTheAppEachAnswerAndHowItArrivedAndStays() async throws {
        let app = Asking(Self.list(Self.question())), window = try await ask(app)
        var ways: [(String, () async throws -> Void)] = []
        for (name, event) in [("Delete", "confirm"), ("Cancel", "close")] {
            ways.append(("\(event) sure pointer", { try await self.click(name, in: window) }))
            ways.append(("\(event) sure assistive-technology", { let did = try await self.atRest(name, in: window).perform("accessibilityPerformPress"); #expect(did) }))
        }
        for (want, answer) in ways {
            app.heard = []
            try await answer()
            try await until("the app never heard \(want)") { !app.heard.isEmpty }
            try await Task.sleep(for: .milliseconds(300))
            #expect(app.heard == [want])
        }
        app.heard = []
        try await escape(in: window) { !app.heard.isEmpty }
        #expect(app.heard.first == "close sure keyboard")
        // A click outside it is no answer.
        app.heard = []
        let frame = window.window.frame
        window.click(at: CGPoint(x: frame.minX + 6, y: frame.minY + 6))
        try await Task.sleep(for: .milliseconds(400))
        #expect(app.heard.isEmpty)
        _ = try await atRest("Cancel", in: window)
        await window.close()

        let keys = Asking(Self.list(Self.question())), again = try await ask(keys)
        try await focused("Cancel", in: again)
        try again.key("Space")
        try await until("the app never heard Space on Cancel") { keys.heard == ["close sure keyboard"] }
        try again.key("Tab")
        try await focused("Delete", in: again)
        try again.key("Enter")
        try await until("the app never heard Return on Delete") { keys.heard.last == "confirm sure keyboard" }
        try await Task.sleep(for: .milliseconds(300))
        #expect(keys.heard == ["close sure keyboard", "confirm sure keyboard"])
        #expect(keys.problems.isEmpty)
        await again.close()
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func aSecondYesDoesNothingWhileItIsBusyAndNoStillWorks() async throws {
        let app = Asking(Self.list(Self.question())) { $0.event == "confirm" ? Self.list(Self.question("sure", ["busy": .bool(true)])) : nil }
        let window = try await ask(app)
        try await focused("Cancel", in: window)
        try window.key("Tab")
        try await focused("Delete", in: window)
        let width = try await atRest("Delete", in: window).frame.width
        try window.key("Space")
        try await until("the app never heard yes") { app.heard.count == 1 }
        try await until("it never got busy") { window.nodes.contains { $0.name == "Delete" && $0.value as? String == "Delete, in progress" } }
        #expect(try await atRest("Delete", in: window).frame.width == width)
        try await focused("Delete", in: window)
        try window.key("Space")
        try window.key("Enter")
        try await click("Delete", in: window)
        _ = try await atRest("Delete", in: window).perform("accessibilityPerformPress")
        try await Task.sleep(for: .milliseconds(500))
        #expect(app.heard == ["confirm sure keyboard"])
        try await focused("Delete", in: window)
        try await click("Cancel", in: window)
        try await until("the app never heard no") { app.heard.last == "close sure pointer" }
        let before = app.heard.count
        try await escape(in: window) { app.heard.count > before }
        #expect(app.heard.last == "close sure keyboard")
        await window.close()
    }

    @Test func theLastQuestionInTheTreeIsOnTopWhicheverCameFirst() async throws {
        let leave = Self.question("leave", ["title": .string("Leave?"), "confirmLabel": .string("Leave")])
        let app = Asking(Self.list(leave)), window = try await ask(app)
        _ = try await atRest("Leave", in: window)
        // One that opens later, and comes earlier in the tree, opens under it.
        app.tree = Self.list(Self.question(), leave)
        try await Task.sleep(for: .milliseconds(600))
        #expect(!window.nodes.contains { $0.name == "Delete" })
        try await escape(in: window) { !app.heard.isEmpty }
        #expect(app.heard.first == "close leave keyboard")
        app.heard = []
        app.tree = Self.list(Self.question())
        _ = try await atRest("Delete", in: window)
        try await escape(in: window) { !app.heard.isEmpty }
        #expect(app.heard.first == "close sure keyboard")
        await window.close()
    }

    @Test func aDescriptionIsSaidWhenItOpensAndWhenItChanges() async throws {
        var said: [String] = []
        OuroAnnounce.heard = { said.append($0) }
        defer { OuroAnnounce.heard = nil }
        let app = Asking(Self.list(Self.press("one", "One"))), window = try await ask(app)
        _ = try await atRest("One", in: window)
        app.tree = Self.list(Self.press("one", "One"), Self.question("sure", ["description": .string("This can't be undone.")]))
        _ = try await atRest("Delete", in: window)
        #expect(said == ["Delete recipe?", "This can't be undone."])
        said = []
        app.tree = Self.list(Self.press("one", "One"), Self.question("sure", ["description": .string("It didn't delete. Try again.")]))
        try await until("the new description was never said") { !said.isEmpty }
        try await Task.sleep(for: .milliseconds(300))
        #expect(said == ["It didn't delete. Try again."])
        await window.close()
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func focusGoesBackToWhatOpenedItOrWhatTookItsPlace() async throws {
        let one = Self.press("one", "One"), two = Self.press("two", "Two"), three = Self.press("three", "Three")
        let app = Asking(Self.list(one, two, three)), window = try await ask(app)
        _ = try await atRest("Two", in: window)
        window.window.makeFirstResponder(nil)
        try window.key("Tab")
        try await focused("One", in: window)
        try window.key("Tab")
        try await focused("Two", in: window)
        app.tree = Self.list(one, two, three, Self.question())
        try await focused("Cancel", in: window)
        app.tree = Self.list(one, two, three)
        try await gone("Cancel", in: window)
        try await focused("Two", in: window)
        // The row it was opened from goes, and the next one moves up.
        app.tree = Self.list(one, two, three, Self.question())
        try await focused("Cancel", in: window)
        app.tree = Self.list(one, three, Self.question("sure", ["busy": .bool(true)]))
        try await Task.sleep(for: .milliseconds(300))
        app.tree = Self.list(one, three)
        try await gone("Cancel", in: window)
        try await focused("Three", in: window)
        await window.close()
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func oneThatOpensAsAnotherGoesGivesFocusBackToTheSamePlace() async throws {
        let one = Self.press("one", "One"), two = Self.press("two", "Two"), three = Self.press("three", "Three")
        let failed = Self.question("failed", ["title": .string("It didn't delete"), "confirmLabel": .string("Try again"), "cancelLabel": .string("Leave it")])
        let app = Asking(Self.list(one, two, three)), window = try await ask(app)
        _ = try await atRest("Two", in: window)
        window.window.makeFirstResponder(nil)
        try window.key("Tab")
        try await focused("One", in: window)
        try window.key("Tab")
        try await focused("Two", in: window)
        app.tree = Self.list(one, two, three, Self.question())
        try await focused("Cancel", in: window)
        app.tree = Self.list(one, two, three)
        try await Task.sleep(for: .milliseconds(60))
        app.tree = Self.list(one, two, three, failed)
        try await focused("Leave it", in: window)
        app.tree = Self.list(one, two, three)
        try await gone("Leave it", in: window)
        try await focused("Two", in: window)
        // Two that open together, and go together.
        app.tree = Self.list(one, two, three, Self.question(), failed)
        try await focused("Leave it", in: window)
        app.tree = Self.list(one, two, three)
        try await gone("Leave it", in: window)
        try await focused("Two", in: window)
        await window.close()
    }

    @Test func oneThatWasUnderAnotherIsSaidOnceItIsOnTop() async throws {
        var said: [String] = []
        OuroAnnounce.heard = { said.append($0) }
        defer { OuroAnnounce.heard = nil }
        let under = Self.question("sure", ["description": .string("This can't be undone.")])
        let app = Asking(Self.list(under, Self.question("leave", ["title": .string("Leave?"), "confirmLabel": .string("Leave")]))), window = try await ask(app)
        _ = try await atRest("Leave", in: window)
        #expect(said == ["Leave?"])
        said = []
        app.tree = Self.list(under)
        _ = try await atRest("Delete", in: window)
        #expect(said == ["Delete recipe?", "This can't be undone."])
        await window.close()
    }

    /// Nothing pressed in it would count while the app's own part covers the screen.
    @Test func aQuestionWaitsForThePartThatCoversIt() async throws {
        let parts = try A2UIJSON.parse(Data(#"{"App.Note":{"description":"A note over the screen.","props":{"title":{"description":"What it says.","type":{"kind":"string"},"required":true}},"namedBy":"title","covers":true,"events":{"close":{"description":"It was closed."}}}}"#.utf8))
        let note = ComposedNode(id: "note", component: "App.Note", props: ["title": .string("Saved for later")])
        let app = Asking(Self.list(Self.question(), note)) { $0.id == "note" ? Self.list(Self.question()) : nil }
        let catalog = try OuroScreenCatalog(parts: parts)
        let drawn = ["App.Note": OuroScreenComponent { part in Button("Close the note") { part.emit("close") } }]
        try await ReplayWindow.runEvents()
        let window = ReplayWindow(CoveredView(app: app, catalog: catalog, components: drawn).frame(width: Self.size.width, height: Self.size.height).ouroTheme(.pearl), size: Self.size)
        _ = try await atRest("Close the note", in: window)
        #expect(!window.nodes.contains { $0.name == "Delete" })
        try await click("Close the note", in: window)
        try await click("Delete", in: window)
        try await until("the app never heard yes: \(app.problems)") { app.heard == ["close note", "confirm sure"] }
        await window.close()
    }

    private struct CoveredView: View {
        let app: Asking
        let catalog: OuroScreenCatalog
        let components: [String: OuroScreenComponent]
        var body: some View {
            OuroScreen(app.tree, catalog: catalog, components: components) { event in
                app.heard.append("\(event.event) \(event.id)")
                if let next = app.next(event) { app.tree = next }
                return app.tree
            } onProblems: { app.problems += $0 }
        }
    }

    /// However small the app draws the screen, the question covers the window and both its buttons can be pressed.
    @Test func aQuestionOverASmallScreenCoversTheWindow() async throws {
        let app = Asking(Self.list(Self.press("one", "One"), Self.question("sure", ["description": .string("This can't be undone.")]))), window = try await ask(app, margin: 180)
        let cancel = try await atRest("Cancel", in: window).frame
        #expect(window.window.frame.contains(cancel), "Cancel is at \(cancel), in a window at \(window.window.frame)")
        try await click("Delete", in: window)
        try await until("the app never heard yes") { app.heard == ["confirm sure pointer"] }
        await window.close()
    }
}
#endif
