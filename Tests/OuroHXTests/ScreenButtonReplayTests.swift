#if os(macOS)
import Foundation
import OuroA2UI
import OuroHX
import SwiftUI
import Testing

/// `Screen.Button` and `Screen.Item` on a real screen, pressed as a person presses them.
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

    // MARK: Screen.Item

    /// A case of `item.spec.json` as a screen's row, with a button where the case tabs into a slot and a badge where it doesn't.
    private struct RowCase {
        let id: String, title: String, description: String
        let row: ComposedNode
        let isPressable: Bool
        /// What Tab reaches, in order: the row's id or its slot's.
        let focusOrder: [String]
        let badges: [String]
    }

    private static func rowCases() throws -> [RowCase] {
        let cases = try #require(A2UIJSON.parse(Data(contentsOf: ComponentSpecTests.root.appending(path: "item.spec.json")))["cases"]?.array)
        // A row's own colour is ourostack/ouro-ui-apple#913.
        return cases.filter { $0["props"]?["fill"] == nil }.map { one in
            let stops = (one["focusOrder"]?.array ?? []).map { $0["slot"]?.string ?? "row" }
            let slots = one["slots"]?.object?.pairs ?? [], isPressable = one["agent"]?["role"]?.string == "button"
            var props = one["props"]?.object ?? [:], children: [ComposedNode] = []
            props["pressable"] = .bool(isPressable)
            if props["mediaSize"]?.string == "icon" {
                props["media"] = .string("media")
                children.append(ComposedNode(id: "media", component: "Text", props: ["text": .string("🐸")]))
            }
            // The actions come first in the list, which says nothing about where they go.
            for (slot, words) in slots.sorted(by: { $0.0 < $1.0 }) {
                if slot == "actions" { props["actions"] = .array([.string("actions")]) }
                children.append(stops.contains(slot) ? button(slot, words.string ?? "") : ComposedNode(id: slot, component: "Badge", props: ["text": words]))
            }
            return RowCase(id: one["id"]?.string ?? "?", title: props["title"]?.string ?? "", description: props["description"]?.string ?? "",
                           row: ComposedNode(id: "row", component: "Screen.Item", props: props, children: children), isPressable: isPressable,
                           focusOrder: stops, badges: slots.filter { !stops.contains($0.0) }.compactMap(\.1.string))
        }
    }

    /// Something that says these words first, once it has been in one place for a quarter of a second. A row nobody presses
    /// says its description after its title.
    private func words(_ words: String, in window: ReplayWindow) async throws -> CGRect {
        var last = CGRect.null, still = 0
        for _ in 0..<160 {
            let frame = window.nodes.last { $0.name.hasPrefix(words) || ($0.value as? String)?.hasPrefix(words) == true }?.frame ?? .null
            still = !frame.isNull && frame == last ? still + 1 : 0
            last = frame
            if still >= 5 { return frame }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw ReplayError("nothing says \(words) in the accessibility tree: \(window.nodes.map { "\($0.role) \($0.name) \($0.value ?? "")" })")
    }

    /// Each of the spec's rows: what it is to assistive technology, what Tab reaches in what order, and that each control tells
    /// the app only of itself.
    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func aScreensRowDoesWhatItsSpecSays() async throws {
        let cases = try Self.rowCases()
        #expect(cases.count == 5)
        for one in cases {
            let tree = Self.screen(one.row)
            let (app, window) = try await show(tree, then: tree)
            _ = try await words(one.badges.first ?? one.title, in: window)
            try await Task.sleep(for: .milliseconds(200))
            let row = window.nodes.first { $0.role == "AXButton" && $0.name == one.title }
            #expect((row != nil) == one.isPressable, "\(one.id): a button is \(one.isPressable ? "missing" : "there")")
            if let row { #expect(row.value as? String == one.description, "\(one.id): \(String(describing: row.value))") } else {
                let said = window.nodes.map { "\($0.name) \($0.value ?? "")" }.filter { $0.contains(one.title) }
                #expect(said.contains { $0.contains(one.description) }, "\(one.id): one element says the title and its line: \(said)")
            }

            window.window.makeFirstResponder(nil)
            for (index, _) in one.focusOrder.enumerated() {
                try window.key("Tab")
                try await Task.sleep(for: .milliseconds(250))
                try window.key("Space")
                try await until("\(one.id): Space on stop \(index + 1) told the app nothing") { app.heard.count > index }
                try await Task.sleep(for: .milliseconds(250))
            }
            #expect(app.heard == one.focusOrder.map { "press \($0) keyboard" }, "\(one.id)")

            app.heard = []
            for badge in one.badges {
                let at = try await words(badge, in: window)
                window.click(at: CGPoint(x: at.midX, y: at.midY))
                try await Task.sleep(for: .milliseconds(400))
            }
            #expect(app.heard == (one.isPressable ? one.badges.map { _ in "press row pointer" } : []), "\(one.id): a tap on a badge")
            #expect(app.problems.isEmpty, "\(one.id): \(app.problems)")
            await window.close()
        }
    }

    /// A card, words and a space in a row's content open the row; a button in the same card doesn't.
    @Test func aTapOnWhatOnlyShowsOpensTheRow() async throws {
        let card = ComposedNode(id: "card", component: "Card", props: [:], children: [
            ComposedNode(id: "said", component: "Text", props: ["text": .string("A quiet one today.")]), Self.button("like", "Like"),
        ])
        let tree = Self.screen(ComposedNode(id: "row", component: "Screen.Item", props: [
            "title": .string("Maya"), "@label": .string("Maya, new"), "description": .string("6 minutes ago"), "pressable": .bool(true),
            "actions": .array([.string("react")]),
        ], children: [Self.button("react", "React"), card]))
        let (app, window) = try await show(tree, then: tree)
        // Its `@label` is what the row's button is called.
        try await click("Maya, new", in: window)
        try await until("the app never heard the row") { app.heard.count == 1 }
        let said = try await words("A quiet one today.", in: window)
        window.click(at: CGPoint(x: said.midX, y: said.midY))
        try await until("a tap on the card's words told the app nothing") { app.heard.count == 2 }
        // Beside the words, on the card's own fill.
        window.click(at: CGPoint(x: said.maxX + 40, y: said.midY))
        try await until("a tap on the card told the app nothing") { app.heard.count == 3 }
        try await click("Like", in: window)
        try await until("the app never heard Like") { app.heard.count == 4 }
        try await click("React", in: window)
        try await until("the app never heard React") { app.heard.count == 5 }
        #expect(try await atRest("Maya, new", in: window).perform("accessibilityPerformPress"))
        try await until("the app never heard the assistive press") { app.heard.count == 6 }
        try await Task.sleep(for: .milliseconds(400))
        #expect(app.heard == ["press row pointer", "press row pointer", "press row pointer", "press like pointer", "press react pointer", "press row assistive-technology"])
        await window.close()
    }

    /// The actions sit above the content on the screen, so going by height would read them first.
    @Test func aRowIsReadBeforeItsContentAndItsContentBeforeItsActions() async throws {
        let tree = Self.screen(ComposedNode(id: "row", component: "Screen.Item", props: [
            "title": .string("Maya"), "description": .string("6 minutes ago"), "pressable": .bool(true), "actions": .array([.string("react")]),
        ], children: [Self.button("react", "React"), ComposedNode(id: "said", component: "Text", props: ["text": .string("A quiet one today.")]), Self.button("like", "Like")]))
        let (_, window) = try await show(tree, then: tree)
        _ = try await atRest("React", in: window)
        let wanted = ["Maya", "A quiet one today.", "Like", "React"]
        var read: [String] = []
        for said in window.nodes.flatMap({ [$0.name, $0.value as? String ?? ""] }) where wanted.contains(said) && read.last != said { read.append(said) }
        #expect(read == wanted)
        await window.close()
    }

    /// An icon's tile is never spoken, and a picture with no words adds no element with nothing to say, at either of its places.
    @Test(arguments: [DynamicTypeSize.large, .accessibility1]) func aRowsMediaAddsNothingToRead(_ typeSize: DynamicTypeSize) async throws {
        try await ReplayWindow.runEvents()
        let size = CGSize(width: 480, height: 700)
        func nodes(_ row: some View) async throws -> [String] {
            let window = ReplayWindow(row.dynamicTypeSize(typeSize).padding(20).frame(width: size.width, height: size.height).ouroTheme(.pearl), size: size)
            _ = try await words("Lemon orzo", in: window)
            let found = window.nodes.map { "\($0.role) \($0.name) \($0.value ?? "")" }
            await window.close()
            return found
        }
        let bare = try await nodes(OuroItem("Lemon orzo", description: "25 minutes"))
        let icon = try await nodes(OuroItem("Lemon orzo", description: "25 minutes", mediaSize: .icon) { Text("🐸") } actions: { EmptyView() })
        let picture = try await nodes(OuroItem("Lemon orzo", description: "25 minutes", mediaSize: .md) { Color.orange } actions: { EmptyView() })
        #expect(icon == bare)
        #expect(picture == bare)
    }

    /// A row in a row's content that nobody presses gives its taps to the row around it, as words and badges do.
    @Test func aTapOnARowInARowOpensTheOneAroundIt() async throws {
        let inner = ComposedNode(id: "inner", component: "Screen.Item", props: ["title": .string("Lemon orzo")],
                                 children: [Self.button("like", "Like")])
        let tree = Self.screen(ComposedNode(id: "row", component: "Screen.Item", props: ["title": .string("Maya"), "pressable": .bool(true)], children: [inner]))
        let (app, window) = try await show(tree, then: tree)
        // On the title's letters: its words are as wide as the row, and the space beside them never took the tap.
        let at = try await words("Lemon orzo", in: window)
        window.click(at: CGPoint(x: at.minX + 8, y: at.midY))
        try await until("a tap on the row inside told the app nothing") { app.heard.count == 1 }
        try await click("Like", in: window)
        try await until("the app never heard Like") { app.heard.count == 2 }
        #expect(app.heard == ["press row pointer", "press like pointer"])
        await window.close()
    }

    // MARK: Screen.Centered

    /// Each of `centered.spec.json`'s cases: what is in the group is read from the top down with no element for the group, and
    /// Tab goes straight to what can be used.
    @Test func aCentredGroupIsReadAndTabbedThroughAsItsSpecSays() async throws {
        let cases = try #require(A2UIJSON.parse(Data(contentsOf: ComponentSpecTests.root.appending(path: "centered.spec.json")))["cases"]?.array)
        #expect(cases.count >= 5)
        let catalog = try OuroScreenCatalog(parts: .parse(Data(#"{"App.Hand":{"description":"A picture.","props":{}}}"#.utf8)))
        let roles = ["AXImage": "image", "AXHeading": "heading", "AXStaticText": "text", "AXButton": "button"]
        for one in cases {
            let id = one["id"]?.string ?? "?", wanted = (one["agent"]?["children"]?.array ?? []).map { ($0["role"]?.string ?? "", $0["name"]?.string ?? "") }
            let children = wanted.enumerated().map { index, said in
                switch said.0 {
                case "image": ComposedNode(id: "\(index)", component: "App.Hand", props: [:])
                case "button": Self.button("\(index)", said.1)
                default: ComposedNode(id: "\(index)", component: said.0 == "heading" ? "Heading" : "Text", props: ["text": .string(said.1)])
                }
            }
            let image = wanted.first { $0.0 == "image" }?.1 ?? ""
            let tree = ComposedNode(id: "intro", component: "Screen.Centered", props: one["props"]?.object ?? [:], children: children)
            try await ReplayWindow.runEvents()
            let app = App(), size = CGSize(width: 320, height: 480)
            let view = OuroScreen(tree, catalog: catalog, components: ["App.Hand": OuroScreenComponent { _ in
                Color.orange.frame(width: 80, height: 80).accessibilityElement().accessibilityLabel(image).accessibilityAddTraits(.isImage)
            }]) { event in
                app.heard.append("\(event.event) \(event.origin?.rawValue ?? "?")")
                return tree
            } onProblems: { app.problems += $0 }
            let window = ReplayWindow(view.frame(width: size.width, height: size.height).ouroTheme(.pearl), size: size)
            _ = try await words(wanted.last?.1 ?? "", in: window)

            // The window's own view comes first, and is no part of the page.
            let read = window.nodes.dropFirst().map { node in
                (roles[node.role] ?? node.role, node.name.isEmpty ? node.value as? String ?? "" : node.name)
            }
            #expect(read.map { "\($0.0) \($0.1)" } == wanted.map { "\($0.0) \($0.1)" }, "\(id)")
            #expect(app.problems.isEmpty, "\(id): \(app.problems)")
            let stops = one["focusOrder"]?.array ?? []
            if ReplayWindow.keyboardNavigation, !stops.isEmpty {
                window.window.makeFirstResponder(nil)
                try window.key("Tab")
                try await Task.sleep(for: .milliseconds(250))
                try window.key("Space")
                try await until("\(id): Space on the first stop told the app nothing") { !app.heard.isEmpty }
                #expect(app.heard == ["press keyboard"], "\(id)")
            }
            await window.close()
        }
    }

    /// A card's title presses the row it is in, unless the card has a press of its own. Then all of the card is the card's.
    @Test func aCardInARowKeepsOnlyThePressesItAskedFor() async throws {
        try await ReplayWindow.runEvents()
        let app = App(), size = CGSize(width: 480, height: 360)
        let window = ReplayWindow(OuroItem("Maya", onPress: { app.heard.append("row") }) { EmptyView() } content: {
            OuroCard("Shown") { EmptyView() }
            OuroCard("Opens", onPress: { app.heard.append("card") }) { EmptyView() }
        } actions: { EmptyView() }
            .padding(20).frame(width: size.width, height: size.height).ouroTheme(.pearl), size: size)
        let shown = try await words("Shown", in: window)
        window.click(at: CGPoint(x: shown.minX + 8, y: shown.midY))
        try await until("a tap on the card's title told the row nothing") { app.heard.count == 1 }
        let opens = try await atRest("Opens", in: window).frame
        // On its title, then on its padding.
        for x in [opens.minX + 32, opens.minX + 6] {
            let count = app.heard.count
            window.click(at: CGPoint(x: x, y: opens.midY))
            try await until("a tap on the pressable card at \(x) told nobody") { app.heard.count == count + 1 }
        }
        #expect(app.heard == ["row", "card", "card"])
        await window.close()
    }

    /// Only the app knows whether its own part is pressed, so a card that is a control's label in one keeps the tap.
    @Test func aCardInAnAppsOwnPartKeepsItsTapFromTheRow() async throws {
        let tree = Self.screen(ComposedNode(id: "row", component: "Screen.Item", props: ["title": .string("Maya"), "pressable": .bool(true)],
                                            children: [ComposedNode(id: "quote", component: "App.Quote", props: ["words": .string("A quiet one today.")])]))
        let parts = try A2UIJSON.parse(Data(#"{"App.Quote":{"description":"A quote.","props":{"words":{"description":"What it says.","type":{"kind":"string"},"required":true}},"namedBy":"words","events":{"open":{"description":"It was tapped."}}}}"#.utf8))
        let quote = OuroScreenComponent { part in
            Button { part.emit("open") } label: { OuroCard("A quiet one today.") { EmptyView() } }.buttonStyle(.plain)
        }
        try await ReplayWindow.runEvents()
        let app = App(), size = CGSize(width: 480, height: 360)
        let view = OuroScreen(tree, catalog: try OuroScreenCatalog(parts: parts), components: ["App.Quote": quote]) { event in
            app.heard.append("\(event.event) \(event.id)")
            return tree
        } onProblems: { app.problems += $0 }
        let window = ReplayWindow(view.padding(20).frame(width: size.width, height: size.height).ouroTheme(.pearl), size: size)
        let at = try await words("A quiet one today.", in: window)
        window.click(at: CGPoint(x: at.minX + 24, y: at.midY))
        try await until("a tap on the quote told the app nothing: \(app.problems)") { app.heard.count == 1 }
        #expect(app.heard == ["open quote"])
        await window.close()
    }
}
#endif
