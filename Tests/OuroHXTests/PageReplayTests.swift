#if os(macOS)
import AppKit
import OuroA2UI
import OuroHX
import SwiftUI
import Testing

/// `Screen.Page` on a real window, refreshed and read as a person does.
extension ReplayKitTests {
    private static func page(_ props: A2UIObject, _ children: [ComposedNode]) -> ComposedNode {
        ComposedNode(id: "page", component: "Screen.Page", props: props, children: children)
    }

    private static func text(_ id: String, _ words: String) -> ComposedNode {
        ComposedNode(id: id, component: "Text", props: ["text": .string(words)])
    }

    /// The cases of `page.spec.json`: who is told what, and what Tab reaches first.
    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func aPageDoesWhatItsSpecSays() async throws {
        let cases = try #require(A2UIJSON.parse(Data(contentsOf: ComponentSpecTests.root.appending(path: "page.spec.json")))["cases"]?.array)
        // This page can't load more or show one of its parts yet. #984 asks for both: play these then.
        let waiting: Set = ["more-to-press-for", "loading-more", "shows-one", "footer-after-more"]
        #expect(cases.count >= 10)
        #expect(waiting.isSubset(of: cases.compactMap { $0["id"]?.string }))
        for one in cases where !waiting.contains(one["id"]?.string ?? "") {
            let id = one["id"]?.string ?? "?", told = one["agent"]?["children"]?.array ?? [], hasBar = one["props"]?["hideTitle"] != .bool(true)
            let refresh = one["props"]?["refreshable"] == .bool(true) ? told.first { $0["role"]?.string == "button" }?["name"]?.string : nil
            let footer = Set((one["slots"]?["footer"]?.string ?? "").split(separator: ", ").map(String.init))
            // With a bar, its title is the heading; without one, the heading is the page's own.
            let parts = told.filter { part in
                switch part["role"]?.string {
                case "text": true
                case "button": part["name"]?.string != refresh
                case "heading": !hasBar
                default: false
                }
            }
            let content = parts.enumerated().map { index, part in
                let words = part["name"]?.string ?? ""
                return switch part["role"]?.string {
                case "text": Self.text("part-\(index)", words)
                case "heading": ComposedNode(id: "part-\(index)", component: "Heading", props: ["text": .string(words), "level": .number(1)])
                default: ComposedNode(id: "part-\(index)", component: "Screen.Button", props: ["label": .string(words)])
                }
            }
            let below = zip(content, parts).filter { footer.contains($1["name"]?.string ?? "") }.map { A2UIJSON.string($0.0.id) }
            #expect(below.count == footer.count, "\(id)")
            var props = one["props"]?.object ?? [:]
            if !below.isEmpty { props["footer"] = .array(below) }
            #expect(!content.isEmpty, "\(id)")
            let tree = Self.page(props, content)
            let (app, window) = try await show(tree, then: tree, margin: 0)
            let title = try #require(one["agent"]?["name"]?.string)
            _ = try await words(content[0].text("text") + content[0].text("label"), in: window)
            try await Task.sleep(for: .milliseconds(200))

            let nodes = window.nodes, read = nodes.map { "\($0.role) \($0.name) \($0.value ?? "")" }
            #expect(nodes.contains { $0.role == "AXGroup" && $0.name == title }, "\(id): nothing is the page: \(read)")
            let heading = told.first { $0["role"]?.string == "heading" }?["name"]?.string
            #expect(nodes.filter { $0.role == "AXHeading" }.map { $0.name.isEmpty ? $0.value as? String : $0.name } == [heading], "\(id): its one heading: \(read)")
            // What can be pressed is read in the page's order, its footer last.
            let names = told.filter { $0["role"]?.string == "button" }.compactMap { $0["name"]?.string }
            #expect(nodes.filter { $0.role == "AXButton" && names.contains($0.name) }.map(\.name) == names, "\(id): \(read)")
            let button = refresh.flatMap { name in nodes.first { $0.role == "AXButton" && $0.name == name } }
            #expect((button != nil) == (refresh != nil), "\(id): \(read)")
            let isBusy = one["props"]?["refreshing"] == .bool(true)
            if let button { #expect((button.value as? String == "Refreshing") == isBusy, "\(id): \(button.value ?? "")") }

            window.window.makeFirstResponder(nil)
            let buttons = content.filter { $0.component == "Screen.Button" }
            if refresh == nil, !buttons.isEmpty {
                // Each of its buttons in turn, the footer's last.
                for _ in buttons {
                    try window.key("Tab")
                    try await Task.sleep(for: .milliseconds(250))
                    try window.key("Space")
                    try await Task.sleep(for: .milliseconds(600))
                }
                #expect(app.heard == buttons.map { "press \($0.id) keyboard" }, "\(id)")
            } else if refresh != nil {
                try window.key("Tab")
                try await Task.sleep(for: .milliseconds(250))
                try window.key("Space")
                try await Task.sleep(for: .milliseconds(600))
                // While it refreshes, the button keeps the focus and does nothing.
                #expect(app.heard == (isBusy ? [] : ["refresh page ?"]), "\(id)")
            }
            #expect(app.problems.isEmpty, "\(id): \(app.problems)")
            await window.close()
        }
    }

    private func perform(_ name: String, in window: ReplayWindow) -> Bool {
        let actions = window.nodes.flatMap { $0.answer("accessibilityCustomActions") as? [NSAccessibilityCustomAction] ?? [] }
        guard let action = actions.first(where: { $0.name == name }) else { return false }
        if let handler = action.handler { return handler() }
        guard let target = action.target as? NSObject, let selector = action.selector else { return false }
        target.perform(selector, with: action)
        return true
    }

    /// However a person asks, the app hears it once, and hears nothing more until it has answered.
    @Test func aPageIsRefreshedOnceByEachWayToAsk() async throws {
        let tree = Self.page(["title": .string("Visits"), "refreshable": .bool(true)], [Self.text("row", "Maya")])
        let (app, window) = try await show(tree, then: tree, margin: 0)
        var ways: [(String, () async throws -> Void)] = [
            ("a click", { try await self.click("Refresh", in: window) }),
            ("Command-R", { try window.key("Command+R") }),
            ("an assistive press", { let did = try await self.atRest("Refresh", in: window).perform("accessibilityPerformPress"); #expect(did) }),
            ("the action on the page", { let did = self.perform("Refresh", in: window); #expect(did, "no action on the page") }),
        ]
        if ReplayWindow.keyboardNavigation {
            ways.append(("Space", {
                window.window.makeFirstResponder(nil)
                try window.key("Tab")
                try await Task.sleep(for: .milliseconds(250))
                try window.key("Space")
            }))
        }
        for (way, ask) in ways {
            (app.heard, app.answers) = ([], false)
            try await ask()
            try await until("\(way) told the app nothing") { app.heard.count == 1 }
            try await until("\(way): the button doesn't say it refreshes") { window.nodes.contains { $0.name == "Refresh" && $0.value as? String == "Refreshing" } }
            try window.key("Command+R")
            try await Task.sleep(for: .milliseconds(300))
            app.answers = true
            try await until("\(way): the page never stopped") { !window.nodes.contains { $0.name == "Refresh" && $0.value as? String == "Refreshing" } }
            #expect(app.heard == ["refresh page ?"], "\(way)")
        }
        await window.close()
    }

    /// What a refresh brings comes in above what somebody halfway down reads, and that stays where it is.
    @Test func aRefreshMovesNothingThatSomeoneReads() async throws {
        func tree(_ rows: [Int]) -> ComposedNode {
            Self.page(["title": .string("Visits"), "refreshable": .bool(true)], [
                ComposedNode(id: "list", component: "Stack", props: [:], children: rows.map { Self.text("row-\($0)", "Visit \($0) is here") }),
            ])
        }
        func scroll(_ view: NSView) -> NSScrollView? { (view as? NSScrollView) ?? view.subviews.lazy.compactMap { scroll($0) }.first }
        let old = Array(0..<60)
        let (app, window) = try await show(tree(old), then: tree([100, 101, 102] + old), margin: 0)
        _ = try await words("Visit 0 is", in: window)
        let page = try #require(window.window.contentView.flatMap(scroll))
        page.contentView.scroll(to: CGPoint(x: 0, y: 700))
        page.reflectScrolledClipView(page.contentView)
        try await Task.sleep(for: .milliseconds(300))
        let before = try await words("Visit 30 is", in: window), from = page.contentView.bounds.minY
        try window.key("Command+R")
        try await until("the app never heard it") { app.heard.count == 1 }
        try await until("the new rows never came") { page.contentView.bounds.minY > from + 20 }
        let after = try await words("Visit 30 is", in: window)
        #expect(abs(after.minY - before.minY) < 0.5, "it was at \(before), and is at \(after)")
        await window.close()
    }
}
#endif
