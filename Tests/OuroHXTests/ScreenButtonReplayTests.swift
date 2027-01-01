#if os(macOS)
import OuroA2UI
import OuroHX
import SwiftUI
import Testing

/// `Screen.Button` on a real screen, pressed as a person presses it.
extension ReplayKitTests {
    @MainActor private final class App {
        var heard: [String] = []
        var problems: [ComposedTreeProblem] = []
        /// The app is busy answering until this is true.
        var answers = true
    }

    private static func button(_ id: String, _ label: String, _ more: A2UIObject = [:]) -> ComposedNode {
        var props = more
        props["label"] = .string(label)
        return ComposedNode(id: id, component: "Screen.Button", props: props)
    }

    private static func screen(_ buttons: ComposedNode...) -> ComposedNode {
        ComposedNode(id: "screen", component: "Stack", props: [:], children: buttons)
    }

    /// Shows a screen whose app answers every event with `next`.
    private func show(_ first: ComposedNode, then next: ComposedNode) async throws -> (App, ReplayWindow) {
        try await ReplayWindow.runEvents()
        let app = App(), size = CGSize(width: 480, height: 360)
        let view = OuroScreen(first) { event in
            app.heard.append("\(event.event) \(event.id) \(event.origin?.rawValue ?? "?")")
            while !app.answers { try await Task.sleep(for: .milliseconds(20)) }
            return next
        } onProblems: { app.problems += $0 }
        return (app, ReplayWindow(view.padding(20).frame(width: size.width, height: size.height).ouroTheme(.pearl), size: size))
    }

    /// The button once it has been in one place for a quarter of a second.
    private func atRest(_ name: String, in window: ReplayWindow) async throws -> ReplayWindow.Node {
        var last = CGRect.null, still = 0
        for _ in 0..<160 {
            let node = window.nodes.first { $0.role == "AXButton" && $0.name == name }
            still = node != nil && node?.frame == last ? still + 1 : 0
            last = node?.frame ?? .null
            if let node, still >= 5 { return node }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw ReplayError("no button \(name) in the accessibility tree")
    }

    private func click(_ name: String, in window: ReplayWindow) async throws {
        let frame = try await atRest(name, in: window).frame
        window.click(at: CGPoint(x: frame.midX, y: frame.midY))
    }

    private func until(_ words: String, _ done: () -> Bool) async throws {
        for _ in 0..<160 where !done() { try await Task.sleep(for: .milliseconds(50)) }
        guard done() else { throw ReplayError(words) }
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func aScreensButtonTellsTheAppEachPressAndHowItArrived() async throws {
        let tree = Self.screen(Self.button("add", "Add to list"))
        let (app, window) = try await show(tree, then: tree)
        try await click("Add to list", in: window)
        try await until("the app never heard the click") { app.heard.count == 1 }
        #expect(try await atRest("Add to list", in: window).perform("accessibilityPerformPress"))
        try await until("the app never heard the assistive press") { app.heard.count == 2 }
        window.window.makeFirstResponder(nil)
        try window.key("Tab")
        try await until("Tab never reached the button") { window.focused != nil }
        try await Task.sleep(for: .milliseconds(200))
        try window.key("Space")
        try await until("the app never heard Space") { app.heard.count == 3 }
        try await Task.sleep(for: .milliseconds(400))
        #expect(app.heard == ["press add pointer", "press add assistive-technology", "press add keyboard"])
        #expect(app.problems.isEmpty)
        await window.close()
    }

    @Test func aSecondTapOnAButtonTheFirstTurnedOffIsRefused() async throws {
        let (app, window) = try await show(Self.screen(Self.button("send", "Send")), then: Self.screen(Self.button("send", "Send", ["disabled": .bool(true)])))
        app.answers = false
        try await click("Send", in: window)
        try await until("the app never heard the first tap") { app.heard.count == 1 }
        try await click("Send", in: window)
        try await Task.sleep(for: .milliseconds(400))
        app.answers = true
        try await Task.sleep(for: .milliseconds(600))
        #expect(app.heard == ["press send pointer"])
        // And once it is drawn as off, a click does nothing.
        try await click("Send", in: window)
        try await Task.sleep(for: .milliseconds(400))
        #expect(app.heard == ["press send pointer"])
        await window.close()
    }

    @Test func aTapOnDeleteThreePhotosNeverDeletesFive() async throws {
        func photos(_ count: Int) -> ComposedNode {
            Self.screen(Self.button("refresh", "Refresh"), Self.button("delete", "Delete \(count) photos", ["tone": .string("destructive"), "exact": .bool(true)]))
        }
        let (app, window) = try await show(photos(3), then: photos(5))
        app.answers = false
        try await click("Refresh", in: window)
        try await until("the app never heard Refresh") { app.heard.count == 1 }
        try await click("Delete 3 photos", in: window)
        try await Task.sleep(for: .milliseconds(400))
        app.answers = true
        _ = try await atRest("Delete 5 photos", in: window)
        try await Task.sleep(for: .milliseconds(400))
        #expect(app.heard == ["press refresh pointer"])
        try await click("Delete 5 photos", in: window)
        try await until("the app never heard the tap on five") { app.heard.count == 2 }
        #expect(app.heard.last == "press delete pointer")
        await window.close()
    }
}
#endif
