#if os(macOS)
import AppKit
@testable import OuroHX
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
        /// The far-down select's options, those it closes, whether it is off, and whether the page still has it.
        var courses = ["Soup", "Salad", "Fish", "Pasta", "Pie", "Cake", "Fruit", "Cheese"]
        var closed: Set = ["Salad", "Option 20"]
        var off = false
        var gone = false
        /// The presses and repeats the select left to the page around it.
        var passedOn = 0
    }

    private let app: App
    private let stage: ReplayWindow
    /// The dialog's name while it is open.
    private let dialog: String?

    private init(spec: String, start: String) throws {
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
        case ("select", "far-down"), ("select", "none-chosen"), ("select", "long"):
            if start == "long" { app.courses = (1...400).map { "Option \($0)" } }
            app.value = ["far-down": "Cheese", "long": "Option 350"][start]
            page = Bound(app: app) { app in
                if !app.gone {
                    OuroSelect("Course", selection: Binding(get: { app.value }, set: { app.value = $0; app.fires.append(.init(event: "change", value: $0.map { .words($0) })) }),
                               options: app.courses.map { OuroSelectOption($0, value: $0, disabled: app.closed.contains($0)) }).disabled(app.off)
                        .onKeyPress(keys: [.return, .space, .downArrow, .upArrow], phases: [.down, .repeat]) { _ in app.passedOn += 1; return .ignored }
                }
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
        default: throw ReplayError("no page for \(spec)'s case \(start)")
        }
        self.app = app
        self.dialog = dialog
        let size = CGSize(width: 640, height: 560)
        stage = ReplayWindow(AnyView(page).padding(20).frame(width: size.width, height: size.height).ouroTheme(.pearl), size: size)
        OuroAnnounce.heard = { app.announced.append($0) }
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
            let stage = try ReplayStage(spec: spec, start: replayed.start.case)
            let result: Result<[String], any Error>
            do { result = .success(try await stage.replay(replayed)) } catch { result = .failure(error) }
            OuroAnnounce.heard = nil
            await stage.stage.close()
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
        let isSelect = observed.contains { $0.state["expanded"] != nil }
        return problems.isEmpty || !isSelect ? problems : problems + [stage.menuStory]
    }

    /// Opens a select with a key and presses Enter this long after, or in the same go for zero, as a quick typist does. The menu
    /// must open once, close for good and choose the option it opened on: Cheese when it is chosen, or the first with none chosen.
    static func choosesAtOnce(opening key: String, chosen: Bool = true, closing: String = "Enter", after wait: Duration) async -> [String] {
        await onSelect(chosen ? "far-down" : "none-chosen") { stage in
            try stage.stage.key(key)
            if wait > .zero { try await Task.sleep(for: wait) }
            try stage.stage.key(closing)
            // A menu that opens again does it within a second of closing.
            try await Task.sleep(for: .seconds(2))
            var problems = stage.menuProblems(opened: 1)
            let value = stage.app.value ?? "nothing", changes = stage.app.fires.count, opensOn = chosen ? "Cheese" : "Soup"
            if value != opensOn || changes != (chosen ? 0 : 1) { problems.append("\(closing) chose \(value) with \(changes) changes, not the option the menu opens on.") }
            // With Cheese chosen already, a menu that lost its highlight would leave the same value.
            if !stage.stage.menuStory.contains("chose \(opensOn)") { problems.append("\(closing) didn't choose \(opensOn) in the menu.") }
            return problems
        }
    }

    /// What the app does to a select while a key it opened from is held.
    enum Meanwhile: CaseIterable, Sendable { case nothing, everyOptionCloses, shiftGoesDown }

    /// Holds a key that opened a select until after Escape closes its menu: the menu opens once, and again on a fresh press.
    static func opensOncePerPress(_ key: String, _ meanwhile: Meanwhile) async -> [String] {
        await onSelect("far-down") { stage in
            let closed = stage.app.closed
            try stage.stage.send(key, .keyDown)
            try await stage.until("the key opened no menu") { stage.stage.menu != nil }
            if meanwhile == .everyOptionCloses { stage.app.closed = Set(stage.app.courses) }
            try await Task.sleep(for: .milliseconds(300))
            try stage.stage.key("Escape")
            let held = meanwhile == .shiftGoesDown ? "Shift+\(key)" : key
            for _ in 0..<20 {
                try stage.stage.send(held, .keyDown, isARepeat: true)
                try await Task.sleep(for: .milliseconds(50))
            }
            try stage.stage.send(key, .keyUp)
            stage.app.closed = closed
            try await Task.sleep(for: .seconds(1))
            let problems = stage.menuProblems(opened: 1) + (stage.app.passedOn == 0 ? [] : ["\(stage.app.passedOn) repeats got past the select."])
            guard problems.isEmpty else { return problems }
            try stage.stage.key(key)
            try await stage.until("a fresh press opened no menu") { stage.stage.menu != nil }
            try stage.stage.key("Escape")
            try await Task.sleep(for: .seconds(1))
            return stage.menuProblems(opened: 2)
        }
    }

    /// Opens a select, moves to Fruit and holds Space to choose it, with Shift going down before Space is let go: the menu stays
    /// closed until a fresh press. A nil `key` opens it with the pointer.
    static func aHeldChoiceIsMadeOnce(opening key: String?) async -> [String] {
        await onSelect("far-down") { stage in
            if let key { try stage.stage.key(key) } else {
                let box = try await stage.atRest(.node("button", "Course")).frame
                stage.stage.click(at: CGPoint(x: box.midX, y: box.midY))
            }
            try await stage.until("no menu opened") { stage.stage.menu != nil }
            for _ in 0..<10 where stage.stage.menu?.highlightedItem?.title != "Fruit" {
                try stage.stage.key("ArrowUp")
                try await Task.sleep(for: .milliseconds(200))
            }
            try stage.stage.send("Space", .keyDown)
            try await stage.until("Space closed no menu") { stage.stage.menu == nil }
            for _ in 0..<20 {
                try stage.stage.send("Shift+Space", .keyDown, isARepeat: true)
                try await Task.sleep(for: .milliseconds(50))
            }
            try stage.stage.send("Space", .keyUp)
            try await Task.sleep(for: .seconds(1))
            let once = stage.menuProblems(opened: 1) + (stage.app.fires == [.init(event: "change", value: .words("Fruit"))] ? [] : ["The app heard \(stage.app.fires.count) changes, to \(stage.app.value ?? "nothing")."])
            guard once.isEmpty else { return once }
            try stage.stage.key("Space")
            try await stage.until("a fresh press opened no menu") { stage.stage.menu != nil }
            try stage.stage.key("Escape")
            try await Task.sleep(for: .seconds(1))
            return stage.menuProblems(opened: 2)
        }
    }

    /// The page around a select gets each repeat of a combination held since before the select had focus, and, with nothing to
    /// choose, a held arrow's press and repeats, even as another arrow is let go.
    static func passesOnAHeldArrow(_ key: String, noOptions: Bool) async -> [String] {
        await onSelect("far-down") { stage in
            for _ in 0..<3 { try stage.stage.send("Shift+\(key)", .keyDown, isARepeat: true) }
            try stage.stage.send(key, .keyUp)
            try await Task.sleep(for: .milliseconds(300))
            guard stage.app.passedOn == 3 else { return ["The page got \(stage.app.passedOn) of 3 repeats of a combination."] }
            if noOptions { stage.app.courses = [] } else { stage.app.closed = Set(stage.app.courses) }
            try await Task.sleep(for: .milliseconds(300))
            let other = key == "ArrowUp" ? "ArrowDown" : "ArrowUp"
            try stage.stage.send(other, .keyDown)
            try stage.stage.send(key, .keyDown)
            try stage.stage.send(other, .keyUp)
            for _ in 0..<5 { try stage.stage.send(key, .keyDown, isARepeat: true) }
            try stage.stage.send(key, .keyUp)
            try await Task.sleep(for: .seconds(1))
            return stage.menuProblems(opened: 0) + (stage.app.passedOn == 10 ? [] : ["The page got \(stage.app.passedOn - 3) of 7."])
        }
    }

    /// What the app does to a select while its menu is open with Fruit highlighted, and whether Fruit can still be chosen then.
    enum Change: CaseIterable, Sendable {
        case fruitGoes, fruitCloses, everyOptionGoes, selectCloses, selectGoes
        case fishGoes, optionsReverse, soupIsChosen
        var leavesFruit: Bool { [.fishGoes, .optionsReverse, .soupIsChosen].contains(self) }
    }

    /// Changes a select while its menu is open, then presses Enter in the same go or a moment later. The app hears Fruit once when
    /// it can still be chosen, and nothing when it can't.
    static func choosesWhatIsStillThere(_ change: Change, pause: Bool) async -> [String] {
        await onSelect("far-down") { stage in
            let app = stage.app
            try stage.stage.key("Space")
            try await stage.until("Space opened no menu on Cheese") { stage.stage.menu?.highlightedItem?.title == "Cheese" }
            try stage.stage.key("ArrowUp")
            try await stage.until("Up never reached Fruit") { stage.stage.menu?.highlightedItem?.title == "Fruit" }
            switch change {
            case .fruitGoes: app.courses.removeAll { $0 == "Fruit" }
            case .fruitCloses: app.closed.insert("Fruit")
            case .everyOptionGoes: app.courses = []
            case .selectCloses: app.off = true
            case .selectGoes: app.gone = true
            case .fishGoes: app.courses.removeAll { $0 == "Fish" }
            case .optionsReverse: app.courses.reverse()
            case .soupIsChosen: app.value = "Soup"
            }
            if pause { try await Task.sleep(for: .milliseconds(400)) }
            try stage.stage.key("Enter")
            try await Task.sleep(for: .seconds(1))
            let heard = app.fires.map { "\($0.value?.said ?? "nothing")" }, wanted = change.leavesFruit ? [BehaviourReplay.Fired(event: "change", value: .words("Fruit"))] : []
            return stage.menuProblems(opened: 1) + (app.fires == wanted ? [] : ["The app heard \(heard)."])
        }
    }

    /// What is wrong with how often the menu opened, and nothing if it opened this often and is closed.
    private func menuProblems(opened wanted: Int) -> [String] {
        let story = stage.menuStory
        let (opened, closed) = (story.components(separatedBy: " opened").count - 1, story.components(separatedBy: " closed").count - 1)
        return (stage.menu == nil ? [] : ["The menu is still open."])
            + (opened == wanted && closed == wanted ? [] : ["The menu opened \(opened) times and closed \(closed), not \(wanted)."])
    }

    /// Runs `use` with a select's page showing and the keyboard on the select. A problem comes with what its menu did.
    private static func onSelect(_ start: String, _ use: (ReplayStage) async throws -> [String]) async -> [String] {
        do {
            try await ReplayWindow.runEvents()
            let stage = try ReplayStage(spec: "select", start: start)
            var problems: [String]
            do {
                try await stage.start(.init(case: start, focus: .node("button", "Course")))
                problems = try await use(stage)
            } catch { problems = ["\(error)"] }
            if !problems.isEmpty { problems.append(stage.stage.menuStory) }
            OuroAnnounce.heard = nil
            await stage.stage.close()
            return problems
        } catch {
            return ["it couldn't be replayed: \(error)"]
        }
    }

    private func start(_ start: BehaviourReplay.Case.Start) async throws {
        try await until("the page never showed a control") { !controls.isEmpty }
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
            guard let panel = stage.nodes.first(where: { $0.role == "AXGroup" && $0.name == dialog }) else { throw ReplayError("no dialog to dismiss") }
            guard panel.all().contains(where: { $0.perform("accessibilityPerformCancel") }) else { throw ReplayError("nothing in the dialog takes the dismiss") }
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
        guard !(stage.window.firstResponder is OuroFocusEdges.Edge), let frame = stage.focused else { return nil }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        // A text field's focus is inside its box, so the control is the smallest one around it.
        guard let on = controls.filter({ $0.node.frame.contains(center) && $0.node.frame.insetBy(dx: -4, dy: -4).contains(frame) })
            .min(by: { $0.node.frame.width * $0.node.frame.height < $1.node.frame.width * $1.node.frame.height }) else { return nil }
        guard app.open, dialog == "Edit recipe" else { return on.target }
        if on.target == .node("textbox", "Name") { return .slot("content") }
        if on.target == .node("button", "Save") { return .slot("footer") }
        return on.target
    }
}
#endif
