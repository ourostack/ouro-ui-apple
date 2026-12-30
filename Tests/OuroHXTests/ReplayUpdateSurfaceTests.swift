#if os(macOS)
import AppKit
@testable import OuroHX
import SwiftUI
import Testing

/// ``OuroUpdateSurface`` in the replay's window: core's cases read from the drawn view, and where focus goes when the
/// state changes under it. They print no behaviour line, because core's spec for it has none.
extension ReplayKitTests {
    struct UpdateCase: Decodable, CustomTestStringConvertible, Sendable {
        struct Node: Decodable, Equatable, CustomStringConvertible, Sendable {
            var role: String
            var name: String
            var description: String { "\(role) \(name)" }
        }
        struct Agent: Decodable, Sendable { var name: String; var children: [Node] }
        struct Props: Decodable, Sendable {
            var state, appName: String
            var before, presentation, current, version, channel, message, checkedAt, whatsNew, whatsNewVersion, backVersion: String?
            var progress: Double?
            var onCheck, onDownload, onRelaunch, onGoBack, onOpenRelease: String?
        }
        var id: String
        var props: Props
        var agent: Agent
        var focusOrder: [Node]
        var testDescription: String { id }
    }

    nonisolated static let updateCases: [UpdateCase] = {
        struct Spec: Decodable { var cases: [UpdateCase] }
        return try! JSONDecoder().decode(Spec.self, from: Data(contentsOf: ComponentSpecTests.root.appending(path: "update-surface.spec.json"))).cases
    }()

    @Test(arguments: ReplayKitTests.updateCases) func updateSurfaceReadsAsTheSpecSays(_ one: UpdateCase) async throws {
        let p = one.props
        let app = UpdateApp(try #require(OuroUpdateState(rawValue: p.before ?? p.state)))
        let stage = try await UpdateStage(app) { app in
            OuroUpdateSurface(
                app.state, appName: p.appName, current: p.current, version: p.version, channel: p.channel, progress: p.progress,
                message: p.message, checkedAt: p.checkedAt, whatsNew: p.whatsNew.map { .init(version: p.whatsNewVersion, text: $0) },
                back: p.backVersion, presentation: p.presentation == "prominent" ? .prominent : .inline,
                onCheck: p.onCheck.map { _ in {} }, onDownload: p.onDownload.map { _ in {} }, onRelaunch: p.onRelaunch.map { _ in {} },
                onGoBack: p.onGoBack.map { _ in {} }, onOpenRelease: p.onOpenRelease.map { _ in {} })
        }
        if p.before != nil { app.state = try #require(OuroUpdateState(rawValue: p.state)) }
        await stage.settles { stage.reading == one.agent.children }
        #expect(stage.group?.name == one.agent.name)
        #expect(stage.reading == one.agent.children)
        #expect(stage.reading.filter { $0.role == "button" } == one.focusOrder)
        await stage.close()
    }

    /// An installed notice is drawn inline, and says no news of its own.
    @Test func updateSurfaceDrawsAnInstalledNoticeInline() async throws {
        let app = UpdateApp(.readyToRelaunch)
        app.presentation = .prominent
        let stage = try await UpdateStage(app) { app in
            OuroUpdateSurface(app.state, appName: "Cookbook", current: "1.4", presentation: app.presentation, onCheck: {}, onRelaunch: {})
        }
        #expect(stage.reading.map(\.description) == ["text The update is downloaded and ready to install.", "button Relaunch to update"])
        app.state = .installed
        await stage.settles { stage.reading.count == 4 }
        #expect(stage.reading.map(\.description) == ["text Installed", "text Updated on this launch.", "text Current, 1.4", "button Check for updates"])
        #expect(stage.heard == [])
        await stage.close()
    }

    @Test func updateSurfaceButtonsEachDoTheirOwn() async throws {
        let app = UpdateApp(.current)
        let stage = try await UpdateStage(app) { app in
            OuroUpdateSurface(
                app.state, appName: "Cookbook", back: "1.2", onCheck: { app.pressed.append("check") }, onDownload: { app.pressed.append("download") },
                onRelaunch: { app.pressed.append("relaunch") }, onGoBack: { app.pressed.append("back") }, onOpenRelease: { app.pressed.append("release") })
        }
        for (state, title, action) in [
            (OuroUpdateState.current, "Check for updates", "check"), (.updateAvailable, "Download update", "download"),
            (.readyToRelaunch, "Relaunch to update", "relaunch"), (.failed, "Try again", "check"),
            (.failed, "Go back to 1.2", "back"), (.failed, "View release notes", "release"),
        ] {
            app.state = state
            app.pressed = []
            await stage.settles { stage.button(title) != nil }
            let button = try #require(stage.button(title))
            ReplayWindow.act { _ = button.perform("accessibilityPerformPress") }
            await stage.settles { !app.pressed.isEmpty }
            #expect(app.pressed == [action], "\(state) \(title)")
        }
        await stage.close()
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func updateSurfaceKeepsFocusWhileChecking() async throws {
        let app = UpdateApp(.notChecked)
        let stage = try await UpdateStage(app) { app in
            OuroUpdateSurface(app.state, appName: "Cookbook", onCheck: { app.pressed.append("check") })
        }
        try await stage.tab(to: "Check for updates")
        try stage.window.key("Space")
        await stage.settles { app.pressed == ["check"] }
        #expect(app.pressed == ["check"])

        app.state = .checking
        await stage.settles { stage.heard == ["Checking for updates…"] }
        #expect(stage.button("Check for updates")?.value as? String == "Unavailable")
        try stage.window.key("Space")
        try await Task.sleep(for: .milliseconds(600))
        #expect(app.pressed == ["check"], "a press while checking does nothing")

        app.state = .failed
        await stage.settles { stage.focus == "Try again" }
        #expect(stage.focus == "Try again", "it never left the button")
        try stage.window.key("Space")
        await stage.settles { app.pressed.count == 2 }
        #expect(app.pressed == ["check", "check"])
        #expect(stage.heard == ["Checking for updates…", "Couldn't check for updates."])
        await stage.close()
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func updateSurfaceMovesFocusWhenItsButtonGoes() async throws {
        let app = UpdateApp(.current)
        app.back = "1.2"
        let stage = try await UpdateStage(app) { app in
            VStack(alignment: .leading) {
                OuroButton("Before") { app.pressed.append("before") }
                OuroUpdateSurface(app.state, appName: "Cookbook", back: app.back, onCheck: { app.pressed.append("check") }, onDownload: {}, onGoBack: {})
                OuroButton("After") { app.pressed.append("after") }
            }
        }
        try await stage.tab(to: "Go back to 1.2")
        app.back = nil
        await stage.settles { stage.focus == "Check for updates" }
        #expect(stage.focus == "Check for updates", "to the first button left")

        app.state = .updateAvailable
        await stage.settles { stage.focus == "Download update" }
        app.state = .installing
        await stage.settles { stage.button("Download update") == nil }

        // Tab goes on from the line. Space says where it is, because `stage.focus` can't see the line's focus or where it goes.
        app.state = .failed
        await stage.settles { stage.button("Try again") != nil }
        app.pressed = []
        try stage.window.key("Tab")
        try await Task.sleep(for: .milliseconds(500))
        try stage.window.key("Space")
        await stage.settles { !app.pressed.isEmpty }
        #expect(app.pressed == ["check"], "one Tab from the line is its first button")

        // The line is no stop of its own once focus has left it.
        for next in ["after", "before", "check"] {
            app.pressed = []
            try stage.window.key("Tab")
            try await Task.sleep(for: .milliseconds(500))
            try stage.window.key("Space")
            await stage.settles { !app.pressed.isEmpty }
            #expect(app.pressed == [next])
        }
        await stage.close()
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func updateSurfaceNeverTakesFocus() async throws {
        let app = UpdateApp(.updateAvailable)
        let stage = try await UpdateStage(app) { app in
            VStack {
                OuroUpdateSurface(app.state, appName: "Cookbook", onCheck: {}, onDownload: {})
                OuroButton("Save") { app.pressed.append("save") }
            }
        }
        try await stage.tab(to: "Save")
        for state in [OuroUpdateState.installing, .failed, .checking, .current] {
            app.state = state
            app.pressed = []
            try await Task.sleep(for: .milliseconds(500))
            try stage.window.key("Space")
            await stage.settles { !app.pressed.isEmpty }
            #expect(app.pressed == ["save"], "\(state)")
        }
        await stage.close()
    }

    /// A notice narrowed until its button goes under the words, read at an accessibility size, then drawn inline.
    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func updateSurfaceKeepsFocusInANewShape() async throws {
        let app = UpdateApp(.updateAvailable)
        app.presentation = .prominent
        let stage = try await UpdateStage(app) { app in
            OuroUpdateSurface(app.state, appName: "Cookbook", version: "1.4", detail: "About 40 MB.", presentation: app.presentation, onDownload: { app.pressed.append("download") })
                .frame(width: app.width)
                .dynamicTypeSize(app.typeSize)
        }
        try await stage.tab(to: "Download update")
        for (shape, change) in [
            ("narrowed", { app.width = 240 }), ("at an accessibility size", { app.typeSize = .accessibility3 }), ("inline", { app.presentation = .inline }),
        ] as [(String, () -> Void)] {
            change()
            app.pressed = []
            try await Task.sleep(for: .milliseconds(500))
            try stage.window.key("Space")
            await stage.settles { !app.pressed.isEmpty }
            #expect(app.pressed == ["download"], "\(shape)")
        }
        await stage.close()
    }
}

@MainActor @Observable private final class UpdateApp {
    var state: OuroUpdateState
    var back: String?
    var presentation = OuroUpdatePresentation.inline
    var width: CGFloat = 560
    var typeSize = DynamicTypeSize.large
    @ObservationIgnored var pressed: [String] = []

    init(_ state: OuroUpdateState) { self.state = state }
}

@MainActor private final class UpdateStage {
    private struct Page<Content: View>: View {
        let app: UpdateApp
        @ViewBuilder let content: (UpdateApp) -> Content
        var body: some View { content(app).padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) }
    }

    let window: ReplayWindow
    private(set) var heard: [String] = []

    init(_ app: UpdateApp, @ViewBuilder content: @escaping (UpdateApp) -> some View) async throws {
        try await ReplayWindow.runEvents()
        window = ReplayWindow(Page(app: app, content: content), size: CGSize(width: 640, height: 520))
        OuroAnnounce.heard = { [weak self] in self?.heard.append($0) }
        await settles { self.group != nil }
    }

    func close() async {
        OuroAnnounce.heard = nil
        await window.close()
    }

    var group: ReplayWindow.Node? { window.nodes.first { $0.role == "AXGroup" && $0.name == "Update status" } }

    func button(_ name: String) -> ReplayWindow.Node? { group?.all().first { $0.role == "AXButton" && $0.name == name } }

    /// The surface's words, bars and buttons in the order they are read, by core's names for their roles.
    var reading: [ReplayKitTests.UpdateCase.Node] {
        (group?.all().dropFirst() ?? []).compactMap { node in
            let words = node.name.isEmpty ? node.value as? String ?? "" : node.name
            switch node.role {
            case "AXStaticText": return .init(role: "text", name: words)
            case "AXButton": return .init(role: "button", name: words)
            case "AXProgressIndicator", "AXBusyIndicator": return .init(role: "progressbar", name: words)
            // OuroProgress has a name and a value here, and no role of its own.
            default: return !words.isEmpty && node.children.isEmpty ? .init(role: "progressbar", name: words) : nil
            }
        }
    }

    /// The button with the keyboard's focus. After a change that moves the button this can be nil until focus moves, because AppKit's
    /// view for it stays where it was; press Space to see where focus is then.
    var focus: String? {
        guard let focused = window.focused else { return nil }
        let centre = CGPoint(x: focused.midX, y: focused.midY)
        return window.nodes.first { $0.role == "AXButton" && $0.frame.contains(centre) }?.name
    }

    /// Up to eight seconds, then a moment more for anything that shouldn't follow.
    func settles(_ done: () -> Bool) async {
        for _ in 0..<160 where !done() { try? await Task.sleep(for: .milliseconds(50)) }
        try? await Task.sleep(for: .milliseconds(300))
    }

    /// By a real Tab, always at least one: SwiftUI drops the first key after focus that code alone moved.
    func tab(to name: String) async throws {
        window.window.makeFirstResponder(nil)
        for tab in 0..<12 where tab == 0 || focus != name {
            if window.window.firstResponder === window.window.contentView { window.window.makeFirstResponder(nil) }
            let before = window.window.firstResponder
            try window.key("Tab")
            for _ in 0..<60 where window.window.firstResponder === before { try await Task.sleep(for: .milliseconds(50)) }
            try await Task.sleep(for: .milliseconds(200))
        }
        guard focus == name else { throw ReplayError("Tab never reached \(name); focus is on \(focus ?? "nothing")") }
    }
}
#endif
