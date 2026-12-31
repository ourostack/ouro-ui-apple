#if os(macOS)
import AppKit
import OuroA2UI
import OuroHX
import SwiftUI
import Testing

extension ReplayKitTests {
    @MainActor private final class ReactionApp {
        var pressed: [String] = []
    }

    private func reactionTree() -> ComposedNode {
        ComposedNode(id: "react", component: "Screen.ReactionRing", props: ["label": .string("React")], children: [
            ComposedNode(id: "hands", component: "Screen.Reaction", props: [
                "label": .string("Raised hands"), "emoji": .string("🙌"),
            ]),
        ])
    }

    private func reactionScreen() -> ComposedNode {
        ComposedNode(id: "screen", component: "Stack", props: [:], children: [reactionTree()])
    }

    private func showReactionScreen() async throws -> (ReactionApp, ReplayWindow) {
        try await ReplayWindow.runEvents()
        let app = ReactionApp(), tree = reactionScreen(), size = CGSize(width: 480, height: 360)
        let view = OuroScreen(tree) { event in
            if event.event == "press" { app.pressed.append(event.id) }
            return tree
        } onProblems: { _ in }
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

    private func untilPressed(_ app: ReactionApp) async throws {
        for _ in 0..<160 where app.pressed.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        try await Task.sleep(for: .milliseconds(400))
        #expect(app.pressed == ["hands"])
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
        _ = try await button("Raised hands", in: stage)
        try stage.key("Space")
        try await untilPressed(app)
        await stage.close()
    }

    @Test func anAssistivePressOnAReactionTellsTheScreenOnce() async throws {
        let (app, stage) = try await showReactionScreen()
        let (_, opener) = try await button("React", in: stage)
        #expect(opener.perform("accessibilityPerformPress"))
        let (_, reaction) = try await button("Raised hands", in: stage)
        #expect(reaction.perform("accessibilityPerformPress"))
        try await untilPressed(app)
        await stage.close()
    }
}
#endif
