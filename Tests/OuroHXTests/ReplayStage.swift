#if os(macOS)
import AppKit
@_spi(OuroReplay) @testable import OuroHX
import SwiftUI

/// Runs core's `behaviour` cases on this kit's own components in a ``ReplayWindow``: sends each step's real input, then reads
/// what an agent reads, what the app heard, where focus is and what was announced.
@MainActor final class ReplayStage {
    /// What the app holds, and what it heard since the last step.
    @Observable final class App {
        var checked = false
        var value: String?
        var open = false
        var name = "Lemon orzo"
        var fires: [BehaviourReplay.Fired] = []
        var announced: [String] = []
    }

    private let app: App
    private let stage: ReplayWindow
    /// The dialog's or the sheet's name while it is open.
    private let dialog: String?

    private init(spec: String, start: String, open: Bool) throws {
        let app = App()
        let page: any View
        var dialog: String?
        switch (spec, start) {
        case ("button", "action-write"):
            // As core's generated action button records a press.
            page = OuroButton("Add to list") {
                app.fires.append(.init(event: "press", origin: NSApp.currentEvent?.type == .keyDown ? "keyboard" : "pointer"))
            }
            .accessibilityAction { app.fires.append(.init(event: "press", origin: "assistive-technology")) }
        case ("button", "plain"):
            page = OuroButton("Save") { app.fires.append(.init(event: "press")) }
        case ("checkbox", "milk"):
            page = Bound(app: app) { app in
                OuroCheckbox("Milk", isOn: Binding(get: { app.checked }, set: { app.checked = $0; app.fires.append(.init(event: "change", value: .bool($0))) }))
            }
        case ("switch", "backups"), ("switch", "wifi"):
            app.checked = start == "wifi"
            page = Bound(app: app) { app in
                let on = Binding(get: { app.checked }, set: { app.checked = $0; app.fires.append(.init(event: "change", value: .bool($0))) })
                if start == "wifi" { OuroSwitch("Wi-Fi", isOn: on) } else { OuroSwitch("Nightly backups", isOn: on, description: "At 2 a.m.", required: true) }
            }
        case ("select", "course"), ("select", "chosen-with-error"):
            let options = [OuroSelectOption("Starter", value: "starter"), OuroSelectOption("Main", value: "main")]
            app.value = start == "course" ? nil : "main"
            page = Bound(app: app) { app in
                let value = Binding(get: { app.value }, set: { app.value = $0; app.fires.append(.init(event: "change", value: $0.map { .words($0) })) })
                if start == "course" {
                    OuroSelect("Course", selection: value, placeholder: "Choose a course", required: true, options: options)
                } else {
                    OuroSelect("Course", selection: value, error: "Main is full.", options: options)
                }
            }
        case ("select", "first-closed"):
            app.value = "dessert"
            page = Bound(app: app) { app in
                OuroSelect("Course", selection: Binding(get: { app.value }, set: { app.value = $0; app.fires.append(.init(event: "change", value: $0.map { .words($0) })) }), options: [
                    OuroSelectOption("Starter", value: "starter", disabled: true), OuroSelectOption("Main", value: "main"), OuroSelectOption("Dessert", value: "dessert"),
                ])
            }
        case ("select", "scrolled-away"):
            page = ScrollView {
                Color.clear.frame(height: 1500)
                OuroSelect("Course", selection: .constant("main"), options: [OuroSelectOption("Main", value: "main")])
                Color.clear.frame(height: 200)
            }
        case ("select", "covered"):
            page = OuroSelect("Course", selection: .constant("main"), hideLabel: true, options: [OuroSelectOption("Main", value: "main")])
                .overlay { Button { app.fires.append(.init(event: "press")) } label: { Color.gray.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("On top") }
        case ("select", "under-a-bar"):
            page = ScrollView {
                OuroSelect("Course", selection: .constant("main"), hideLabel: true, options: [OuroSelectOption("Main", value: "main")])
            }
            .overlay(alignment: .top) { Button { app.fires.append(.init(event: "press")) } label: { Color.gray.frame(height: 60).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Bar") }
        case ("dialog", "fields-behind"):
            dialog = "Edit recipe"
            page = Bound(app: app) { app in
                @Bindable var app = app
                VStack(spacing: 12) {
                    ForEach(1..<4) { OuroTextField("Above \($0)", text: .constant("")) }
                    OuroButton("Edit") { app.open = true }
                    ForEach(1..<4) { OuroTextField("Below \($0)", text: .constant("")) }
                }
                .ouroDialog("Edit recipe", isPresented: $app.open, onClose: { app.fires.append(.init(event: "close", reason: $0.rawValue)) }) {
                    OuroTextField("Name", text: $app.name)
                } actions: {
                    OuroButton("Save") { app.open = false }
                }
            }
        case ("dialog", "edit-recipe"):
            dialog = "Edit recipe"
            page = Bound(app: app) { app in
                @Bindable var app = app
                Page { OuroButton("Edit") { app.open = true } }
                    .ouroDialog("Edit recipe", isPresented: $app.open, description: "Change the name or steps.", onClose: { app.fires.append(.init(event: "close", reason: $0.rawValue)) }) {
                        OuroTextField("Name", text: $app.name)
                    } actions: {
                        OuroButton("Save") { app.open = false }
                    }
            }
        case ("dialog", "hidden-title"):
            dialog = "Filters"
            page = Bound(app: app) { app in
                @Bindable var app = app
                Page { OuroButton("Show filters") { app.open = true } }
                    .ouroDialog("Filters", isPresented: $app.open, hideTitle: true, onClose: { app.fires.append(.init(event: "close", reason: $0.rawValue)) }) {
                        EmptyView()
                    } actions: {
                        EmptyView()
                    }
            }
        case ("sheet", "scrolling-cookbooks"):
            dialog = "Choose a cookbook"
            app.open = open
            page = Bound(app: app) { app in
                @Bindable var app = app
                Page { OuroButton("Open cookbook") { app.open = true } }
                    .ouroSheet(isPresented: $app.open, title: "Choose a cookbook", onClose: { app.fires.append(.init(event: "close", reason: $0.rawValue)) }) {
                        VStack(spacing: 0) {
                            ForEach(Self.cookbooks, id: \.self) { name in
                                Button { app.open = false } label: { Text(name).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle()) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
            }
        default: throw ReplayError("no page for \(spec)'s case \(start)")
        }
        self.app = app
        self.dialog = dialog
        let size = CGSize(width: 640, height: 560)
        stage = ReplayWindow(AnyView(page).padding(20).frame(width: size.width, height: size.height).ouroTheme(.pearl), size: size)
        OuroAnnounce.heard = { app.announced.append($0) }
    }

    private static let cookbooks = ["Apple", "Apricot", "Berry", "Bread", "Cake", "Citrus", "Dinner", "Lunch", "Pasta", "Salad", "Soup", "Supper"]

    /// Closes what is open first: a sheet is a window of its own, which would outlive the page.
    private func close() async {
        app.open = false
        for _ in 0..<60 where stage.window.attachedSheet != nil { try? await Task.sleep(for: .milliseconds(50)) }
        await stage.close()
    }

    /// Reads the app's state where the page is drawn, so the page follows it.
    private struct Bound<Content: View>: View {
        let app: App
        @ViewBuilder let content: (App) -> Content
        var body: some View { content(app) }
    }

    /// The opener among other controls, some of them behind the dialog, for Tab to stray to.
    private struct Page<Opener: View>: View {
        @ViewBuilder let opener: Opener
        var body: some View {
            VStack(spacing: 24) {
                OuroButton("Before") {}
                opener
                OuroSwitch("After", isOn: .constant(false))
                OuroButton("Last") {}
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// What a case found: nothing when the component does all of it. A step whose input can't be sent is a problem too.
    static func problems(spec: String, _ replayed: BehaviourReplay.Case) async -> [String] {
        do {
            try await ReplayWindow.runEvents()
            let stage = try ReplayStage(spec: spec, start: replayed.start.case, open: replayed.start.state?["open"] != .bool(false))
            let result: Result<[String], any Error>
            do { result = .success(try await stage.replay(replayed)) } catch { result = .failure(error) }
            OuroAnnounce.heard = nil
            await stage.close()
            return try result.get()
        } catch {
            return ["it couldn't be replayed: \(error)"]
        }
    }

    private func replay(_ replayed: BehaviourReplay.Case) async throws -> [String] {
        try await start(replayed.start)
        var observed: [BehaviourReplay.Observation] = []
        for (index, step) in replayed.steps.enumerated() {
            app.fires = []
            app.announced = []
            do { try await send(step.input) } catch { throw ReplayError("step \(index + 1) (\(step.input.words)): \(error)") }
            var now = observe()
            // Up to eight seconds for what the step should do, then a moment more for anything it shouldn't.
            for _ in 0..<160 where !BehaviourReplay.differences([step], [now]).isEmpty {
                try await Task.sleep(for: .milliseconds(50))
                now = observe()
            }
            // A select looks for half a second for its box before it gives an assistive press up.
            try await Task.sleep(for: .milliseconds(step.input.origin == .assistiveTechnology ? 800 : 400))
            observed.append(observe())
        }
        let problems = BehaviourReplay.problems(replayed.steps, observed)
        let menuDiffers = BehaviourReplay.differences(replayed.steps, observed).contains { $0.key == "expanded" }
        return menuDiffers ? problems + [stage.menuStory] : problems
    }

    /// Opens a select with Space and chooses with Enter this long after its menu shows a highlighted option, as a quick typist
    /// does. The menu must stay closed.
    static func choosesAtOnce(after wait: Duration) async -> [String] {
        do {
            try await ReplayWindow.runEvents()
            let stage = try ReplayStage(spec: "select", start: "first-closed", open: false)
            var problems: [String] = []
            do {
                try await stage.start(.init(case: "first-closed", focus: .node("button", "Course")))
                try stage.stage.key("Space")
                try await stage.until("the menu never opened on an option") { stage.stage.menu?.highlightedItem != nil }
                try await Task.sleep(for: wait)
                try stage.stage.key("Enter")
                // A menu that opens again does it within a second of closing.
                try await Task.sleep(for: .seconds(2))
                if stage.stage.menu != nil { problems = ["Enter chose and the menu is open. \(stage.stage.menuStory)"] }
            } catch { problems = ["\(error). \(stage.stage.menuStory)"] }
            OuroAnnounce.heard = nil
            await stage.stage.close()
            return problems
        } catch {
            return ["it couldn't be replayed: \(error)"]
        }
    }

    private func start(_ start: BehaviourReplay.Case.Start) async throws {
        try await until("the page never showed a control") { !controls.isEmpty }
        if app.open { try await until("\(dialog ?? "it") never opened") { observe().state["open"] == .bool(true) } }
        if let focus = start.focus {
            guard ReplayWindow.keyboardNavigation else { throw ReplayError("keyboard navigation is off, so no button takes focus") }
            // By a real Tab, always at least one: SwiftUI drops the first key after focus that code alone moved.
            stage.window.makeFirstResponder(nil)
            for tab in 0..<12 where tab == 0 || observe().focus != focus {
                // macOS 26 can leave focus on the page itself, where Tab goes nowhere.
                if stage.window.firstResponder === stage.window.contentView { stage.window.makeFirstResponder(nil) }
                let before = stage.window.firstResponder
                try stage.key("Tab")
                // Each lands before the next is sent, or a slow one would carry focus past the control.
                for _ in 0..<60 where stage.window.firstResponder === before { try await Task.sleep(for: .milliseconds(50)) }
                try await Task.sleep(for: .milliseconds(200))
            }
            guard observe().focus == focus else { throw ReplayError("Tab never reached \(focus.words); focus is on \(observe().focus?.words ?? "nothing")") }
        }
        let now = observe().state
        for (key, value) in start.state ?? [:] where now[key] != value {
            throw ReplayError("it starts with \(key) \(now[key]?.said ?? "missing"), not \(value.said)")
        }
    }

    // MARK: Input

    private func send(_ input: BehaviourReplay.Input) async throws {
        if let key = input.key { return try stage.key(key) }
        if input.dismiss == true {
            guard let panel = stage.nodes.first(where: { $0.role == "AXGroup" && $0.name == dialog }) else { throw ReplayError("nothing open to dismiss") }
            guard panel.all().contains(where: { $0.perform("accessibilityPerformCancel") }) else { throw ReplayError("nothing in it takes the dismiss") }
            return
        }
        switch input.press {
        case .outside:
            // On the scrim, near its corner.
            guard let content = stage.window.contentView else { return }
            stage.click(at: stage.window.convertPoint(toScreen: CGPoint(x: content.bounds.maxX - 40, y: 40)))
        case .target(let target) where target.slot == "options":
            guard let menu = stage.menu, let index = menu.items.firstIndex(where: { $0.title == target.name }) else { throw ReplayError("the menu shows no \(target.words)") }
            let item = ReplayWindow.Node(object: menu.items[index])
            if input.origin == .assistiveTechnology {
                ReplayWindow.act { _ = item.perform("accessibilityPerformPress") }
            } else {
                let at = CGPoint(x: item.frame.midX, y: item.frame.midY)
                guard let window = NSApp.windows.first(where: { $0 !== stage.window && $0.isVisible && $0.frame.contains(at) }) else {
                    throw ReplayError("the menu isn't on screen: \(item.frame), \(NSApp.windows.map { "\(type(of: $0)) \($0.frame)" })")
                }
                try await stage.clickMenu(at: at, in: window)
            }
        case .target(let target):
            // A click needs its control at rest.
            let node = try await atRest(target)
            if input.origin == .assistiveTechnology {
                var taken: Bool?
                ReplayWindow.act { taken = node.perform("accessibilityPerformPress") }
                // A press that opens a menu answers only once the menu closes.
                for _ in 0..<10 where taken == nil { try await Task.sleep(for: .milliseconds(50)) }
                if taken == false { throw ReplayError("\(target.words) doesn't take an assistive press") }
            } else {
                stage.click(at: CGPoint(x: node.frame.midX, y: node.frame.midY))
            }
        case nil: throw ReplayError("an input this replay doesn't know")
        }
    }

    private func atRest(_ target: BehaviourReplay.Target) async throws -> ReplayWindow.Node {
        var last = CGRect.null, still = 0
        for _ in 0..<160 {
            let node = controls.first { $0.target == target }?.node
            still = node != nil && node?.frame == last ? still + 1 : 0
            last = node?.frame ?? .null
            if let node, still >= 5 { return node }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw ReplayError("no \(target.words) in the accessibility tree")
    }

    private func until(_ words: String, _ done: () -> Bool) async throws {
        for _ in 0..<200 {
            if done() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw ReplayError(words)
    }

    // MARK: Observation

    private static let roles = ["AXButton": "button", "AXMenuButton": "button", "AXPopUpButton": "button", "AXCheckBox": "checkbox", "AXTextField": "textbox"]

    /// What takes focus or a press, by core's roles.
    private var controls: [(node: ReplayWindow.Node, target: BehaviourReplay.Target)] {
        stage.nodes.compactMap { node in Self.roles[node.role].map { (node, .node($0, node.name)) } }
    }

    private func observe() -> BehaviourReplay.Observation {
        var state: BehaviourReplay.State = [:]
        let nodes = stage.nodes
        if let dialog { state["open"] = .bool(nodes.contains { $0.role == "AXGroup" && $0.name == dialog }) }
        if let box = nodes.first(where: { $0.role == "AXCheckBox" }) {
            state["checked"] = .bool((box.value as? NSNumber)?.boolValue ?? ["On", "Checked"].contains(box.value as? String))
        }
        if let select = nodes.first(where: { $0.role == "AXMenuButton" || $0.role == "AXPopUpButton" }) {
            state["expanded"] = .bool(stage.menu != nil)
            if let value = select.value as? String { state["value"] = .words(value) }
        }
        return .init(state: state, fires: app.fires, focus: focus(), announce: app.announced)
    }

    private func focus() -> BehaviourReplay.Target? {
        if let menu = stage.menu { return menu.highlightedItem.map { .slot("options", $0.title) } }
        guard !(stage.front.firstResponder is OuroFocusEdges.Edge), let frame = stage.focused else { return nil }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        // A text field's focus is inside its box, so the control is the smallest one around it.
        guard let on = controls.filter({ $0.node.frame.contains(center) && $0.node.frame.insetBy(dx: -4, dy: -4).contains(frame) })
            .min(by: { $0.node.frame.width * $0.node.frame.height < $1.node.frame.width * $1.node.frame.height }) else { return nil }
        if app.open, dialog == "Choose a cookbook", on.target == .node("button", "Apple") { return .slot("content") }
        guard app.open, dialog == "Edit recipe" else { return on.target }
        if on.target == .node("textbox", "Name") { return .slot("content") }
        if on.target == .node("button", "Save") { return .slot("footer") }
        return on.target
    }
}
#endif
