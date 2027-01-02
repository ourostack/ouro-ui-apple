@testable import OuroA2UI
import Testing

/// Which events reach the app, and which trees reach the screen, whatever order they come in.
@Suite @MainActor struct ScreenRunTests {
    /// An app that answers when the test says so.
    @MainActor private final class App {
        let run = OuroScreenRun()
        var heard: [String] = []
        var problems: [[ComposedTreeProblem]] = []
        var errors = 0
        private var waiting: [CheckedContinuation<ComposedNode, any Error>] = []

        init(_ tree: ComposedNode) {
            run.listen(onEvent: { event in
                self.heard.append(event.id)
                return try await withCheckedThrowingContinuation { self.waiting.append($0) }
            }, onProblems: { self.problems.append($0) }, onError: { _ in self.errors += 1 })
            publish(tree)
        }

        func publish(_ tree: ComposedNode) { run.publish(OuroScreenInput(tree: tree, catalog: OuroScreenCatalog(), parts: [])) }
        /// A press on what is on the screen now.
        func press(_ id: String) { run.send(OuroScreenEvent(id: id, event: "press"), drawn: run.shown!.tree) }
        func hears(_ ids: [String]) async throws {
            for _ in 0..<200 where heard.count < ids.count || waiting.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
            #expect(heard == ids)
        }
        func answer(_ result: Result<ComposedNode, any Error>) async throws {
            try #require(waiting.first != nil)
            waiting.removeFirst().resume(with: result)
            // Long enough for the next event to be handed over, or refused.
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    private struct Broken: Error {}

    private func button(_ id: String, _ label: String, _ more: A2UIObject = [:]) -> ComposedNode {
        var props = more
        props["label"] = .string(label)
        return ComposedNode(id: id, component: "Screen.Button", props: props)
    }
    private func screen(_ parts: ComposedNode...) -> ComposedNode { ComposedNode(id: "screen", component: "Stack", props: [:], children: parts) }

    @Test func eachEventIsCheckedAgainstTheAnswerToTheOneBefore() async throws {
        let off = screen(button("a", "A", ["disabled": .bool(true)]), button("b", "B"))
        let app = App(screen(button("a", "A"), button("b", "B")))
        app.press("a")
        app.press("a")
        app.press("b")
        try await app.hears(["a"])
        try await app.answer(.success(off))
        try await app.hears(["a", "b"])
        #expect(app.run.shown?.tree == off)
        try await app.answer(.success(off))
    }

    @Test func anExactPressIsRefusedEvenIfTheButtonIsPutBack() async throws {
        let exact: A2UIObject = ["exact": .bool(true)]
        let three = screen(button("go", "Go"), button("delete", "Delete 3 photos", exact)), five = screen(button("go", "Go"), button("delete", "Delete 5 photos", exact))
        let app = App(three)
        app.press("go")
        app.press("delete")
        try await app.hears(["go"])
        app.publish(five)
        app.publish(three)
        try await app.answer(.success(three))
        #expect(app.heard == ["go"])
    }

    @Test func anAnswerThatChangesNothingLeavesWhatTheAppPublishedMeanwhile() async throws {
        let before = screen(button("a", "A")), after = screen(button("a", "A"), button("b", "B"))
        let app = App(before)
        app.press("a")
        try await app.hears(["a"])
        app.publish(after)
        try await app.answer(.success(before))
        #expect(app.run.shown?.tree == after)
    }

    @Test func aTreeWithAProblemNeverReplacesAGoodOne() async throws {
        let good = screen(button("a", "A")), bad = screen(button("a", ""))
        let app = App(good)
        app.publish(bad)
        app.publish(bad)
        #expect(app.run.shown?.tree == good)
        #expect(app.problems.count == 1)
        app.press("a")
        try await app.hears(["a"])
        try await app.answer(.success(screen(ComposedNode(id: "wheel", component: "App.Wheel", props: [:]))))
        #expect(app.run.shown?.tree == good)
        #expect(app.problems.count == 2)
    }

    private func field(_ text: String, _ edit: Int) -> ComposedNode {
        ComposedNode(id: "name", component: "Screen.TextField", props: ["label": .string("Name"), "text": .string(text), "edit": .string(String(edit))])
    }
    private func change(_ text: String, _ edit: Int) -> OuroScreenEvent {
        OuroScreenEvent(id: "name", event: "change", value: ["text": .string(text), "edit": .number(Double(edit))])
    }

    /// The field tells the same edit again before a press while the app is still busy with it.
    @Test func wordsTheAppHasAnsweredDontGoTwice() async throws {
        let before = screen(field("", 0), button("a", "A"))
        let app = App(before)
        for event in [change("Ada", 1), change("Ada", 1), OuroScreenEvent(id: "a", event: "press")] { app.run.send(event, drawn: before) }
        try await app.hears(["name"])
        try await app.answer(.success(screen(field("Ada", 1), button("a", "A"))))
        try await app.hears(["name", "a"])
        try await app.answer(.success(screen(field("Ada", 1), button("a", "A"))))
    }

    @Test func wordsTheAppLostGoAgain() async throws {
        let before = screen(field("", 0), button("a", "A"))
        let app = App(before)
        for event in [change("Ada", 1), change("Ada", 1)] { app.run.send(event, drawn: before) }
        try await app.hears(["name"])
        try await app.answer(.success(before))
        try await app.hears(["name", "name"])
        try await app.answer(.success(before))
    }

    @Test func theLastWordsOfAFieldThatHasGoneStillCountButAPressThereDoesnt() async throws {
        let before = screen(field("", 0), button("gone", "Gone"), button("a", "A"))
        let app = App(before)
        app.press("a")
        try await app.hears(["a"])
        app.press("gone")
        app.run.send(change("Ada", 1), drawn: before)
        // The id is now another kind of part.
        let after = screen(button("name", "Name"), button("a", "A"))
        try await app.answer(.success(after))
        try await app.hears(["a", "name"])
        try await app.answer(.success(after))
    }

    /// A page's spinner waits for this, so an event that is dropped or fails has to end it too.
    @Test func whoeverSentAnEventHearsWhenItIsDealtWith() async throws {
        let page = ComposedNode(id: "page", component: "Screen.Page", props: ["title": .string("Visits"), "refreshable": .bool(true)], children: [button("a", "A")])
        let busy = ComposedNode(id: "page", component: "Screen.Page", props: ["title": .string("Visits"), "refreshable": .bool(true), "refreshing": .bool(true)])
        let app = App(page)
        var ended: [String] = []
        func refresh(_ name: String) {
            Task {
                await app.run.answers.answer(to: "page") { app.run.send(OuroScreenEvent(id: "page", event: "refresh"), drawn: page) }
                ended.append(name)
            }
        }
        // A busy Mac can take far longer than the app's answer did.
        func ends(_ names: [String]) async throws {
            for _ in 0..<1000 where ended.count < names.count { try await Task.sleep(for: .milliseconds(5)) }
            #expect(ended == names)
        }
        refresh("failed")
        try await app.hears(["page"])
        #expect(ended == [])
        try await app.answer(.failure(Broken()))
        try await ends(["failed"])

        refresh("answered")
        try await app.hears(["page", "page"])
        #expect(ended == ["failed"])
        try await app.answer(.success(busy))
        try await ends(["failed", "answered"])

        refresh("refused")
        try await ends(["failed", "answered", "refused"])
        #expect(app.heard == ["page", "page"])
    }

    @Test func whatTheAppThrowsStopsNothing() async throws {
        let tree = screen(button("a", "A"), button("b", "B"))
        let app = App(tree)
        app.press("a")
        app.press("b")
        try await app.hears(["a"])
        try await app.answer(.failure(Broken()))
        try await app.hears(["a", "b"])
        #expect(app.errors == 1)
        #expect(app.run.shown?.tree == tree)
        try await app.answer(.success(tree))
    }
}
