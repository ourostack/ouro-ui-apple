#if os(macOS)
import AppKit
import Observation
import OuroA2UI
import OuroHX
import SwiftUI
import Testing

extension ReplayKitTests {
    @MainActor @Observable private final class ReactionApp {
        var pressed: [String] = []
        var behind = 0
        var tree: ComposedNode

        init(tree: ComposedNode) { self.tree = tree }
    }

    private struct ReactionScreen: View {
        let app: ReactionApp

        var body: some View {
            VStack(alignment: .leading) {
                OuroScreen(app.tree) { event in
                    if event.event == "press" { app.pressed.append(event.id) }
                    return app.tree
                } onProblems: { problems in
                    Issue.record("reaction screen: \(problems)")
                }
                Spacer()
                Button("Behind ring") { app.behind += 1 }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func reactionTree(open: Bool = false, disabled: Bool = false) -> ComposedNode {
        ComposedNode(id: "react", component: "Screen.ReactionRing", props: [
            "label": .string("React"), "open": .bool(open), "disabled": .bool(disabled),
        ], children: [
            ComposedNode(id: "hands", component: "Screen.Reaction", props: [
                "label": .string("Raised hands"), "emoji": .string("🙌"),
            ]),
        ])
    }

    private func reactionScreen() -> ComposedNode {
        ComposedNode(id: "screen", component: "Stack", props: [:], children: [reactionTree()])
    }

    private func showReactionScreen(_ tree: ComposedNode? = nil) async throws -> (ReactionApp, ReplayWindow) {
        try await ReplayWindow.runEvents()
        let app = ReactionApp(tree: tree ?? reactionScreen()), size = CGSize(width: 480, height: 360)
        let view = ReactionScreen(app: app)
        return (app, ReplayWindow(view.padding(20).frame(width: size.width, height: size.height).ouroTheme(.pearl), size: size))
    }

    private func button(_ name: String, in stage: ReplayWindow) async throws -> (NSWindow, ReplayWindow.Node) {
        for _ in 0..<160 {
            for window in NSApp.windows where window.isVisible {
                guard let content = window.contentView else { continue }
                if let node = ReplayWindow.Node(object: content).all().first(where: { $0.role == "AXButton" && $0.name == name }) {
                    return (window, node)
                }
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw ReplayError("no button \(name) in the accessibility tree")
    }

    private func click(_ name: String, in stage: ReplayWindow) async throws {
        let (window, node) = try await button(name, in: stage)
        stage.click(at: CGPoint(x: node.frame.midX, y: node.frame.midY), in: window)
    }

    private func untilPressed(_ app: ReactionApp, expected: [String] = ["hands"]) async throws {
        for _ in 0..<160 where app.pressed.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        try await Task.sleep(for: .milliseconds(400))
        #expect(app.pressed == expected)
    }

    private func focus(_ name: String, in stage: ReplayWindow) async throws {
        let (window, node) = try await button(name, in: stage)
        for _ in 0..<160 {
            if let view = window.firstResponder as? NSView, view !== window.contentView {
                let frame = window.convertToScreen(view.convert(view.bounds, to: nil))
                if frame.intersects(node.frame) { return }
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw ReplayError("keyboard focus did not reach \(name)")
    }

    @Test func aPointerPressOnAReactionTellsTheScreenOnce() async throws {
        let (app, stage) = try await showReactionScreen()
        try await click("React", in: stage)
        try await click("Raised hands", in: stage)
        try await untilPressed(app)
        await stage.close()
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func aKeyboardPressOnAReactionTellsTheScreenOnce() async throws {
        let (app, stage) = try await showReactionScreen()
        stage.window.makeFirstResponder(nil)
        try stage.key("Tab")
        try await Task.sleep(for: .milliseconds(250))
        try stage.key("Space")
        try await focus("Raised hands", in: stage)
        try stage.key("Space")
        try await untilPressed(app)
        await stage.close()
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func returnPressesAReactionOnce() async throws {
        let (app, stage) = try await showReactionScreen()
        try await click("React", in: stage)
        try await focus("Raised hands", in: stage)
        try stage.key("Enter")
        try await untilPressed(app)
        await stage.close()
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func tabAndShiftTabCycleThroughReactionsAndClose() async throws {
        let tree = reactionTree()
        let fire = ComposedNode(id: "fire", component: "Screen.Reaction", props: [
            "label": .string("Fire"), "emoji": .string("🔥"),
        ])
        let (app, stage) = try await showReactionScreen(
            ComposedNode(id: tree.id, component: tree.component, props: tree.props, children: tree.children + [fire])
        )
        try await click("React", in: stage)
        try await focus("Raised hands", in: stage)
        try stage.key("Tab")
        try await focus("Fire", in: stage)
        try stage.key("Tab")
        try await focus("Close", in: stage)
        try stage.key("Tab")
        try await focus("Raised hands", in: stage)
        try stage.key("Shift+Tab")
        try await focus("Close", in: stage)
        try stage.key("Shift+Tab")
        try await focus("Fire", in: stage)
        #expect(app.pressed.isEmpty)
        await stage.close()
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func escapeClosesWithoutAPressAndReturnsFocus() async throws {
        let (app, stage) = try await showReactionScreen()
        try await click("React", in: stage)
        try await focus("Raised hands", in: stage)
        try stage.key("Escape")
        try await focus("React", in: stage)
        #expect(app.pressed.isEmpty)
        await stage.close()
    }

    @Test func anAssistivePressOnAReactionTellsTheScreenOnce() async throws {
        let (app, stage) = try await showReactionScreen()
        let (_, opener) = try await button("React", in: stage)
        #expect(opener.perform("accessibilityPerformPress"))
        let (_, reaction) = try await button("Raised hands", in: stage)
        #expect(reaction.perform("accessibilityPerformPress"))
        _ = reaction.perform("accessibilityPerformPress")
        try await untilPressed(app)
        await stage.close()
    }

    @Test func anOutsidePressClosesWithoutPressingWhatIsBehind() async throws {
        let (app, stage) = try await showReactionScreen()
        let (window, behind) = try await button("Behind ring", in: stage)
        try await click("React", in: stage)
        _ = try await button("Raised hands", in: stage)
        stage.click(at: CGPoint(x: behind.frame.midX, y: behind.frame.midY), in: window)
        _ = try await button("React", in: stage)
        #expect(app.behind == 0)
        #expect(app.pressed.isEmpty)
        try await click("Behind ring", in: stage)
        for _ in 0..<160 where app.behind == 0 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(app.behind == 1)
        await stage.close()
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func aReactionIDNeverMeansTheCloseButton() async throws {
        let tree = ComposedNode(id: "react", component: "Screen.ReactionRing", props: ["label": .string("React")], children: [
            ComposedNode(id: "close", component: "Screen.Reaction", props: [
                "label": .string("Raised hands"), "emoji": .string("🙌"), "mine": .bool(true),
            ]),
        ])
        let (app, stage) = try await showReactionScreen(tree)
        try await click("React", in: stage)
        try await focus("Raised hands", in: stage)
        try stage.key("Space")
        try await untilPressed(app, expected: ["close"])
        await stage.close()
    }

    @Test func aNewTreesOpenPropDoesNotOpenTheRing() async throws {
        let (app, stage) = try await showReactionScreen()
        _ = try await button("React", in: stage)
        var props = reactionTree().props
        props["open"] = .bool(true)
        app.tree = ComposedNode(id: "screen", component: "Stack", props: [:], children: [
            ComposedNode(id: "react", component: "Screen.ReactionRing", props: props, children: reactionTree().children),
        ])
        try await Task.sleep(for: .milliseconds(400))
        #expect(stage.nodes.contains { $0.role == "AXButton" && $0.name == "React" })
        #expect(!stage.nodes.contains { $0.role == "AXButton" && $0.name == "Raised hands" })
        #expect(app.pressed.isEmpty)
        await stage.close()
    }

    @Test func anInitiallyDisabledRingStaysShutWhenEnabled() async throws {
        let (app, stage) = try await showReactionScreen(reactionTree(open: true, disabled: true))
        _ = try await button("React", in: stage)
        app.tree = reactionTree(open: true)
        try await Task.sleep(for: .milliseconds(400))
        #expect(!stage.nodes.contains { $0.role == "AXButton" && $0.name == "Raised hands" })
        try await click("React", in: stage)
        _ = try await button("Raised hands", in: stage)
        #expect(app.pressed.isEmpty)
        await stage.close()
    }

    @Test func anInitiallyOpenRingClosesWithoutTellingTheApp() async throws {
        let (app, stage) = try await showReactionScreen(reactionTree(open: true))
        _ = try await button("Raised hands", in: stage)
        #expect(app.pressed.isEmpty)
        try await click("Close", in: stage)
        _ = try await button("React", in: stage)
        #expect(app.pressed.isEmpty)
        await stage.close()
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func focusMovesFromAMissingMineToTheFirstReaction() async throws {
        let tree = reactionTree()
        let fire = ComposedNode(id: "fire", component: "Screen.Reaction", props: [
            "label": .string("Fire"), "emoji": .string("🔥"), "mine": .bool(true),
        ])
        let (app, stage) = try await showReactionScreen(
            ComposedNode(id: tree.id, component: tree.component, props: tree.props, children: tree.children + [fire])
        )
        try await click("React", in: stage)
        try await focus("Fire", in: stage)
        app.tree = tree
        try await focus("Raised hands", in: stage)
        #expect(app.pressed.isEmpty)
        await stage.close()
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func disablingAnOpenRingMovesFocusToTheNextControl() async throws {
        let (app, stage) = try await showReactionScreen(reactionTree())
        try await click("React", in: stage)
        try await focus("Raised hands", in: stage)
        app.tree = reactionTree(disabled: true)
        try await focus("Behind ring", in: stage)
        #expect(app.pressed.isEmpty)
        app.tree = reactionTree(open: true)
        try await Task.sleep(for: .milliseconds(400))
        #expect(!stage.nodes.contains { $0.role == "AXButton" && $0.name == "Raised hands" })
        await stage.close()
    }
}
#endif
