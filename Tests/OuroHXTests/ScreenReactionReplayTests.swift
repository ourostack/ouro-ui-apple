#if os(macOS)
import AppKit
import Observation
import OuroA2UI
import OuroHX
import SwiftUI
import Testing

extension ReplayKitTests {
    @MainActor @Observable final class ReactionApp {
        var pressed: [String] = []
        var origins: [A2UIPressOrigin?] = []
        var behind = 0
        var typed = ""
        var dialog = false
        var pressOpensDialog = false
        var asksForField = false
        var focus: OuroScreenFocus?
        var tree: ComposedNode

        init(tree: ComposedNode) { self.tree = tree }
    }

    private struct ReactionScreen: View {
        @Bindable var app: ReactionApp
        let direction: LayoutDirection
        @FocusState private var field: Bool

        var body: some View {
            VStack(alignment: .leading) {
                OuroScreen(app.tree) { event in
                    if event.event == "press" { app.pressed.append(event.id); app.origins.append(event.origin); app.dialog = app.pressOpensDialog }
                    return app.tree
                } onProblems: { problems in
                    Issue.record("reaction screen: \(problems)")
                }
                Spacer()
                Button("Behind ring") { app.behind += 1 }
                TextField("Note", text: $app.typed)
                    .focused($field)
                    .onChange(of: app.asksForField) { field = true }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .environment(\.layoutDirection, direction)
            .ouroDialog("Note", isPresented: $app.dialog) { Text("A dialog") } actions: { Button("Done") { app.dialog = false } }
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

    private func showReactionScreen(_ tree: ComposedNode? = nil, direction: LayoutDirection = .leftToRight) async throws -> (ReactionApp, ReplayWindow) {
        try await ReplayWindow.runEvents()
        let app = ReactionApp(tree: tree ?? reactionScreen()), size = CGSize(width: 480, height: 360)
        let view = ReactionScreen(app: app, direction: direction)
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

    private func clickButton(_ name: String, in stage: ReplayWindow) async throws {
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
                // The view that has the keyboard is the control's own, never one around it.
                if node.frame.insetBy(dx: -4, dy: -4).contains(frame) { return }
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw ReplayError("keyboard focus did not reach \(name)")
    }

    @Test func aPointerPressOnAReactionTellsTheScreenOnce() async throws {
        let (app, stage) = try await showReactionScreen()
        try await clickButton("React", in: stage)
        try await clickButton("Raised hands", in: stage)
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
        try await clickButton("React", in: stage)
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
        try await clickButton("React", in: stage)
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

    private func ring(of names: [String], mine: String? = nil) -> ComposedNode {
        ComposedNode(id: "react", component: "Screen.ReactionRing", props: ["label": .string("React")], children: names.map {
            ComposedNode(id: $0, component: "Screen.Reaction", props: ["label": .string($0), "emoji": .string("🙌"), "mine": .bool($0 == mine)])
        })
    }

    @Test func reactionsRunClockwiseInARightToLeftLanguage() async throws {
        let (app, stage) = try await showReactionScreen(ring(of: ["Top", "Right", "Bottom", "Left"]), direction: .rightToLeft)
        let (_, opener) = try await button("React", in: stage)
        try await clickButton("React", in: stage)
        let top = try await button("Top", in: stage).1.frame, right = try await button("Right", in: stage).1.frame
        let bottom = try await button("Bottom", in: stage).1.frame, left = try await button("Left", in: stage).1.frame
        #expect(left.midX < top.midX && top.midX < right.midX)
        #expect(bottom.midY < left.midY && left.midY < top.midY, "a Mac's screen counts up from the bottom")
        #expect(right.maxX < opener.frame.minX, "the disc is beside the button, on the side with room")
        let close = try await button("Close", in: stage).1.frame
        #expect(abs(close.midX - opener.frame.midX) < 1 && abs(close.midY - opener.frame.midY) < 1)
        #expect(app.pressed.isEmpty)
        await stage.close()
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func theirOwnReactionFarDownThePanelHasFocusAndIsInView() async throws {
        let names = (1...90).map { "Reaction \($0)" }
        let (app, stage) = try await showReactionScreen(ring(of: names, mine: "Reaction 88"))
        try await clickButton("React", in: stage)
        try await focus("Reaction 88", in: stage)
        try await Task.sleep(for: .milliseconds(400))
        let (window, mine) = try await button("Reaction 88", in: stage)
        #expect(window.frame.contains(mine.frame))
        try stage.key("Space")
        try await untilPressed(app, expected: ["Reaction 88"])
        await stage.close()
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func escapeClosesWithoutAPressAndReturnsFocus() async throws {
        let (app, stage) = try await showReactionScreen()
        try await clickButton("React", in: stage)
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
        #expect(app.origins == [.assistiveTechnology])
        await stage.close()
    }

    @Test func anOutsidePressClosesWithoutPressingWhatIsBehind() async throws {
        let (app, stage) = try await showReactionScreen()
        let (window, behind) = try await button("Behind ring", in: stage)
        try await clickButton("React", in: stage)
        _ = try await button("Raised hands", in: stage)
        stage.click(at: CGPoint(x: behind.frame.midX, y: behind.frame.midY), in: window)
        _ = try await button("React", in: stage)
        #expect(app.behind == 0)
        #expect(app.pressed.isEmpty)
        try await clickButton("Behind ring", in: stage)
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
        try await clickButton("React", in: stage)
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
        try await clickButton("React", in: stage)
        _ = try await button("Raised hands", in: stage)
        #expect(app.pressed.isEmpty)
        await stage.close()
    }

    @Test func anInitiallyOpenRingClosesWithoutTellingTheApp() async throws {
        let (app, stage) = try await showReactionScreen(reactionTree(open: true))
        _ = try await button("Raised hands", in: stage)
        #expect(app.pressed.isEmpty)
        try await clickButton("Close", in: stage)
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
        try await clickButton("React", in: stage)
        try await focus("Fire", in: stage)
        app.tree = tree
        try await focus("Raised hands", in: stage)
        #expect(app.pressed.isEmpty)
        await stage.close()
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func disablingAnOpenRingMovesFocusToTheNextControl() async throws {
        let (app, stage) = try await showReactionScreen(reactionTree())
        try await clickButton("React", in: stage)
        try await focus("Raised hands", in: stage)
        app.tree = reactionTree(disabled: true)
        try await focus("Behind ring", in: stage)
        #expect(app.pressed.isEmpty)
        app.tree = reactionTree(open: true)
        try await Task.sleep(for: .milliseconds(400))
        #expect(!stage.nodes.contains { $0.role == "AXButton" && $0.name == "Raised hands" })
        await stage.close()
    }

    @Test func aRingMovedToAnotherParentStaysAsThePersonLeftIt() async throws {
        let ring = reactionTree(open: true)
        let (app, stage) = try await showReactionScreen(ring)
        try await clickButton("Close", in: stage)
        _ = try await button("React", in: stage)
        app.tree = ComposedNode(id: "screen", component: "Stack", props: [:], children: [ring])
        try await Task.sleep(for: .milliseconds(400))
        #expect(stage.nodes.contains { $0.role == "AXButton" && $0.name == "React" })
        #expect(!stage.nodes.contains { $0.role == "AXButton" && $0.name == "Raised hands" })
        await stage.close()
    }

    @Test func aSpokenNameReplacesTheLabel() async throws {
        var ring = reactionTree().props, hands = reactionTree().children[0].props
        ring["@label"] = .string("React to Ari's photo")
        hands["@label"] = .string("Raised hands, two people")
        let (app, stage) = try await showReactionScreen(ComposedNode(id: "react", component: "Screen.ReactionRing", props: ring, children: [
            ComposedNode(id: "hands", component: "Screen.Reaction", props: hands),
        ]))
        try await clickButton("React to Ari's photo", in: stage)
        try await clickButton("Raised hands, two people", in: stage)
        try await untilPressed(app)
        await stage.close()
    }

    @Test func noKeyReachesAFieldBehindAnOpenRing() async throws {
        let (app, stage) = try await showReactionScreen()
        let (window, opener) = try await button("React", in: stage)
        let field = try #require(stage.nodes.first { $0.role == "AXTextField" })
        stage.click(at: CGPoint(x: field.frame.midX, y: field.frame.midY), in: window)
        for _ in 0..<160 where !(window.firstResponder is NSTextView) { try await Task.sleep(for: .milliseconds(50)) }
        try stage.key("a")
        for _ in 0..<160 where app.typed.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        try #require(app.typed == "a")
        #expect(opener.perform("accessibilityPerformPress"))
        _ = try await button("Raised hands", in: stage)
        try await Task.sleep(for: .milliseconds(300))
        try stage.key("a")
        app.asksForField = true
        try await Task.sleep(for: .milliseconds(200))
        for key in ["a", "Tab", "a"] { try stage.key(key) }
        try await Task.sleep(for: .milliseconds(300))
        #expect(app.typed == "a")
        try stage.key("Escape")
        _ = try await button("React", in: stage)
        #expect(app.pressed.isEmpty)
        await stage.close()
    }

    private func isThere(_ name: String, in stage: ReplayWindow) -> Bool {
        NSApp.windows.contains { window in
            guard window.isVisible, let content = window.contentView else { return false }
            return ReplayWindow.Node(object: content).all().contains { $0.role == "AXButton" && $0.name == name }
        }
    }

    @Test func aPressInTheTopRingLeavesTheOneBelowOpen() async throws {
        func ring(_ name: String) -> ComposedNode {
            ComposedNode(id: name, component: "Screen.ReactionRing", props: ["label": .string(name), "closeLabel": .string("Close \(name)")], children: [
                ComposedNode(id: "\(name)-hands", component: "Screen.Reaction", props: ["label": .string("Hands for \(name)"), "emoji": .string("🙌")]),
            ])
        }
        let (app, stage) = try await showReactionScreen(ComposedNode(id: "screen", component: "Stack", props: [:], children: [ring("One"), ring("Two")]))
        let one = try await button("One", in: stage).1, two = try await button("Two", in: stage).1
        #expect(one.perform("accessibilityPerformPress"))
        _ = try await button("Hands for One", in: stage)
        #expect(two.perform("accessibilityPerformPress"))
        try await clickButton("Hands for Two", in: stage)
        try await untilPressed(app, expected: ["Two-hands"])
        #expect(isThere("Hands for One", in: stage))
        await stage.close()
    }

    @Test func aRingAndADialogBehindItShutFrontToBack() async throws {
        let (app, stage) = try await showReactionScreen()
        try await clickButton("React", in: stage)
        _ = try await button("Raised hands", in: stage)
        app.dialog = true
        _ = try await button("Done", in: stage)
        try await Task.sleep(for: .milliseconds(400))
        try stage.key("Escape")
        for _ in 0..<60 where isThere("Raised hands", in: stage) { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!isThere("Raised hands", in: stage))
        #expect(app.dialog)
        try await Task.sleep(for: .milliseconds(400))
        if ReplayWindow.keyboardNavigation { try await focus("Done", in: stage) }
        #expect(app.dialog)
        try stage.key("Escape")
        for _ in 0..<60 where app.dialog { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!app.dialog)
        if ReplayWindow.keyboardNavigation { try await reactOpensWithSpace(in: stage) }
        await stage.close()
    }

    /// The keyboard is on the ring's button, and a press there opens the ring.
    private func reactOpensWithSpace(in stage: ReplayWindow) async throws {
        try await focus("React", in: stage)
        try stage.key("Space")
        try await focus("Raised hands", in: stage)
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation), arguments: ["still there", "disabled", "moved", "removed"])
    func aDialogAReactionOpensGivesTheKeyboardBackToTheRing(meanwhile: String) async throws {
        let (app, stage) = try await showReactionScreen(reactionTree())
        app.pressOpensDialog = true
        try await clickButton("React", in: stage)
        try await focus("Raised hands", in: stage)
        try stage.key("Space")
        try await focus("Done", in: stage)
        switch meanwhile {
        case "disabled": app.tree = reactionTree(disabled: true)
        case "moved": app.tree = reactionScreen()
        case "removed": app.tree = ComposedNode(id: "screen", component: "Stack", props: [:], children: [])
        default: break
        }
        try await Task.sleep(for: .milliseconds(400))
        try stage.key("Escape")
        for _ in 0..<60 where app.dialog { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!app.dialog)
        if ["disabled", "removed"].contains(meanwhile) { try await focus("Behind ring", in: stage) } else { try await reactOpensWithSpace(in: stage) }
        #expect(app.pressed == ["hands"])
        await stage.close()
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func aFieldBehindThatAsksForFocusGivesItBackToTheReaction() async throws {
        let (app, stage) = try await showReactionScreen(ring(of: ["One", "Two", "Three"]))
        try await clickButton("React", in: stage)
        try await focus("One", in: stage)
        try stage.key("Tab")
        try await focus("Two", in: stage)
        app.asksForField = true
        try await Task.sleep(for: .milliseconds(400))
        try await focus("Two", in: stage)
        try stage.key("Space")
        try await untilPressed(app, expected: ["Two"])
        await stage.close()
    }

    @Test func aNewRingAtTheRootFollowsItsOwnOpen() async throws {
        let (app, stage) = try await showReactionScreen(reactionTree(open: true))
        _ = try await button("Raised hands", in: stage)
        app.tree = ComposedNode(id: "another", component: "Screen.ReactionRing", props: reactionTree().props, children: reactionTree().children)
        for _ in 0..<60 where isThere("Raised hands", in: stage) { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!isThere("Raised hands", in: stage))
        await stage.close()
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func anOpenRingMovedToAnotherParentKeepsFocus() async throws {
        let ring = self.ring(of: ["One", "Two", "Three"])
        let (app, stage) = try await showReactionScreen(ring)
        try await clickButton("React", in: stage)
        try await focus("One", in: stage)
        try stage.key("Tab")
        try await focus("Two", in: stage)
        app.tree = ComposedNode(id: "screen", component: "Stack", props: [:], children: [ring])
        try await Task.sleep(for: .milliseconds(400))
        try await focus("Two", in: stage)
        // Eleven no longer fit a disc.
        app.tree = ComposedNode(id: "screen", component: "Stack", props: [:], children: [self.ring(of: ["One", "Two"] + (3...11).map { "Reaction \($0)" })])
        try await Task.sleep(for: .milliseconds(400))
        try await focus("Two", in: stage)
        await stage.close()
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func anAppsRequestForFocusGoesToTheButtonOrIntoTheOpenRing() async throws {
        try await ReplayWindow.runEvents()
        let app = ReactionApp(tree: reactionScreen()), size = CGSize(width: 480, height: 360)
        let stage = ReplayWindow(AskedScreen(app: app).padding(20).frame(width: size.width, height: size.height, alignment: .topLeading).ouroTheme(.pearl), size: size)
        _ = try await button("React", in: stage)
        app.focus = OuroScreenFocus(id: "react", turn: 1)
        try await focus("React", in: stage)
        try stage.key("Space")
        try await focus("Raised hands", in: stage)
        app.focus = OuroScreenFocus(id: "react", turn: 2)
        try await Task.sleep(for: .milliseconds(400))
        try await focus("Raised hands", in: stage)
        await stage.close()
    }

    private struct AskedScreen: View {
        let app: ReactionApp

        var body: some View { OuroScreenDrawing(tree: app.tree, components: [:], focus: app.focus) { _ in } }
    }
}
#endif
