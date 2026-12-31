import Foundation
@testable import OuroA2UI
import SwiftUI
import Testing

/// Core's cases for an app's own screen (`standard/hx/composed/screens/screens.cases.json`, pinned in
/// `core-provenance.json`): every problem in each, by path and words.
@Suite struct ScreenCaseTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let json: A2UIJSON
        var testDescription: String { json["why"]?.string ?? "?" }
        var problems: [String] { (json["problems"]?.array ?? []).map(\.serialized) }
    }

    /// One of its trees is 602 deep, to be refused by the check rather than the reader.
    static let file: A2UIJSON = try! A2UIJSON.parse(Data(contentsOf: Bundle.module.url(forResource: "Screen", withExtension: nil)!.appending(path: "screens.cases.json")), maxDepth: 1024)
    static func cases(_ key: String) -> [Case] { (file[key]?.array ?? []).map(Case.init) }
    static func catalog() throws -> OuroScreenCatalog { try OuroScreenCatalog(parts: file["parts"]!) }

    static func agents() throws -> A2UICatalog { try A2UICatalog(json: A2UIJSON.parse(Data(contentsOf: ConformanceTests.root.appending(path: "catalog.json")))) }

    private func written(_ problems: [ComposedTreeProblem]) -> [String] {
        problems.map { A2UIJSON.object(["path": .string($0.path), "message": .string($0.message)]).serialized }
    }

    private static var reactionTrees: [Case] {
        cases("trees").filter {
            containsReaction($0.json["tree"] ?? .null) && !containsUnsupportedScreenPart($0.json["tree"] ?? .null)
        }
    }

    private static var reactionEvents: [Case] {
        cases("events").filter { c in
            guard let screen = c.json["screen"]?.string,
                  let tree = file["screens"]?[screen] else { return false }
            return reactionComponent(for: c.json["event"]?["id"]?.string, in: tree)
        }
    }

    private static var pendingTrees: [Case] {
        cases("trees").filter {
            containsUnsupportedScreenPart($0.json["tree"] ?? .null)
                || $0.json["why"]?.string == "A colour an app's own part can't use"
                || $0.problems.contains { message in unsupportedScreenParts.contains { message.contains($0) } }
        }
    }

    private static var supportedTrees: [Case] {
        cases("trees").filter { c in !pendingTrees.contains { $0.json == c.json } }
    }

    private static var pendingEvents: [Case] {
        cases("events").filter { c in
            [c.json["screen"]?.string, c.json["drawn"]?.string].compactMap { $0 }.contains { name in
                guard let tree = file["screens"]?[name] else { return false }
                return containsUnsupportedScreenPart(tree)
            }
        }
    }

    private static var supportedEvents: [Case] {
        cases("events").filter { c in !pendingEvents.contains { $0.json == c.json } }
    }

    private static func containsReaction(_ tree: A2UIJSON) -> Bool {
        var pending = [tree]
        while let node = pending.popLast(), let object = node.object {
            if ["Screen.Reaction", "Screen.ReactionRing"].contains(object["component"]?.string ?? "") { return true }
            pending += object["children"]?.array ?? []
        }
        return false
    }

    private static let unsupportedScreenParts: Set<String> = [
        "Screen.Item", "Screen.ItemGroup", "Screen.SwipeActions", "Screen.Page", "Screen.Tab", "Screen.TabView",
        "Screen.Empty", "Screen.ConfirmDialog", "Screen.Toast", "Screen.Sheet", "Screen.EmojiPicker", "Screen.TextField",
    ]

    private static func containsUnsupportedScreenPart(_ tree: A2UIJSON) -> Bool {
        var pending = [tree]
        while let node = pending.popLast(), let object = node.object {
            if unsupportedScreenParts.contains(object["component"]?.string ?? "") { return true }
            pending += object["children"]?.array ?? []
        }
        return false
    }

    private static func reactionComponent(for id: String?, in tree: A2UIJSON) -> Bool {
        guard let id else { return false }
        var pending = [tree]
        while let node = pending.popLast(), let object = node.object {
            if object["id"]?.string == id {
                return ["Screen.Reaction", "Screen.ReactionRing"].contains(object["component"]?.string ?? "")
            }
            pending += object["children"]?.array ?? []
        }
        return false
    }

    @Test func coreRingCasesArePresentAndSelected() {
        #expect(Self.reactionTrees.count == 7)
        #expect(Self.reactionEvents.count == 4)
        #expect(Self.supportedTrees.count + Self.pendingTrees.count == Self.cases("trees").count)
        #expect(Self.supportedEvents.count == 67)
        #expect(Self.cases("catalogs").count == 4)
    }

    @Test(arguments: supportedTrees) func aTreesProblems(_ c: Case) throws {
        #expect(written(try Self.catalog().treeProblems(c.json["tree"]!)) == c.problems)
    }

    @Test(.disabled("Core cases for unimplemented Screen parts, app colours, and diagnostics enumerating those parts."),
          arguments: pendingTrees)
    func aPendingTreesProblems(_ c: Case) throws {
        #expect(written(try Self.catalog().treeProblems(c.json["tree"]!)) == c.problems)
    }

    @Test(.disabled("Core cases for Screen parts not drawn by this ring change."),
          arguments: pendingEvents)
    func aPendingEventsProblems(_ c: Case) throws {
        try checkEvent(c)
    }

    @Test(arguments: supportedEvents) func anEventsProblems(_ c: Case) throws {
        try checkEvent(c)
    }

    private func checkEvent(_ c: Case) throws {
        let screens = Self.file["screens"]!, name = c.json["screen"]!.string!
        let tree = try ComposedNode(json: screens[name]!), drawn = try ComposedNode(json: screens[c.json["drawn"]?.string ?? name]!)
        #expect(written(try Self.catalog().eventProblems(c.json["event"]!, on: tree, drawn: drawn)) == c.problems)
    }

    @Test(arguments: ["ActionButton", "TextField", "App.Unknown"])
    func aScreenRefusesUndeclaredAndAgentParts(_ component: String) throws {
        let tree = ComposedNode(id: "unknown", component: component, props: [:])
        let problems = try Self.catalog().treeProblems(tree.json)
        #expect(problems.count == 1)
        #expect(problems.first?.path == "/component")
        #expect(problems.first?.message.hasPrefix("\(A2UIJSON.string(component).serialized) is not in this catalog;") == true)
    }

    /// Of core's refusers, this kit has only `loadCatalog`: everything else here takes an `A2UICatalog` that it made. It
    /// throws at the first problem, and never takes a component of an agent's own, such as `WineCard`.
    @Test(arguments: cases("catalogs")) func anAgentsCatalogRefusesAScreensNames(_ c: Case) throws {
        let card = try A2UIJSON.parse(Data(contentsOf: ConformanceTests.root.appending(path: "catalog.json")))
        var components = A2UIObject()
        for name in c.json["components"]!.array!.compactMap(\.string) { components[name] = card["components"]!["Card"]! }
        var catalog = card.object!
        catalog["components"] = .object(components)
        let error = #expect(throws: A2UICatalogError.self) { try A2UICatalog(json: .object(catalog)) }
        let expected = c.json["problems"]!.array!.first?["message"]?.string
        if let expected { #expect(error?.description == expected) } else { #expect(error?.description.contains("screen part") == false) }
    }

    /// A card an agent sends can't hold a screen's button, so it can't pretend to be the app.
    @Test func aCardRefusesAScreensButton() throws {
        let button: A2UIJSON = .object(["id": .string("send"), "component": .string("Screen.Button"), "props": .object(["label": .string("Send")]), "children": .array([])])
        let agents = try Self.agents()
        #expect(!ComposedTree.validate(button, catalog: agents).isEmpty)
        #expect(OuroScreenCatalog().treeProblems(button).isEmpty)
    }

    /// A card is drawn even when nobody checked it, so the drawing leaves a screen's button out too.
    @MainActor @Test func aCardDrawsNoScreensButton() throws {
        func card(_ label: String, _ component: String = "Screen.Button", prop: String = "label") throws -> DrawnPicture {
            let node = ComposedNode(id: "send", component: component, props: [prop: .string(label)])
            return try DrawnPicture(VStack { Text("Card"); ComposedSurface(node, onPress: { _ in }, onHandoff: { _, _ in }) })
        }
        #expect(try card("Send") == card("Delete everything"))
        #expect(try card("Send", "Text", prop: "text") != card("Delete everything", "Text", prop: "text"))
    }

    @Test func aPartThatCantBeCheckedIsRefused() {
        func part(_ name: String, _ json: String) throws -> A2UIJSON { try A2UIJSON.parse(Data("{\"\(name)\":\(json)}".utf8)) }
        #expect(throws: OuroScreenCatalogError.self) { try OuroScreenCatalog(parts: part("Wheel", #"{"description":"A wheel.","props":{}}"#)) }
        #expect(throws: OuroScreenCatalogError.self) { try OuroScreenCatalog(parts: part("App.Wheel", #"{"description":"A wheel.","props":{},"namedBy":"name"}"#)) }
        #expect(throws: OuroScreenCatalogError.self) {
            try OuroScreenCatalog(parts: part("App.Wheel", #"{"description":"A wheel.","props":{},"events":{"pick":{"description":"It stopped.","value":{"option":{"description":"Where.","type":"string","names":"options"}}}}}"#))
        }
        #expect(throws: Never.self) { try OuroScreenCatalog(parts: part("App.Wheel", #"{"description":"A wheel.","props":{}}"#)) }
    }

    @Test func anAppsContentOnlyPartRestrictsItsChildrenToThatScreenPart() throws {
        let parts = try A2UIJSON.parse(#"{"App.Reactions":{"description":"A row of reactions.","props":{"children":{"description":"Its reactions.","type":{"kind":"children"}}},"contentOnly":"Screen.Reaction"}}"#)
        let catalog = try OuroScreenCatalog(parts: parts)
        let invalid = A2UIJSON.object([
            "id": .string("row"), "component": .string("App.Reactions"), "props": .object(A2UIObject()),
            "children": .array([.object([
                "id": .string("send"), "component": .string("Screen.Button"),
                "props": .object(["label": .string("Send")]), "children": .array([]),
            ])]),
        ])
        #expect(catalog.treeProblems(invalid).map(\.description) == [
            #"{"path":"/children/0","message":"App.Reactions is made of Screen.Reaction, and \"send\" isn't one. Fix: make it one."}"#,
        ])
        let valid = A2UIJSON.object([
            "id": .string("row"), "component": .string("App.Reactions"), "props": .object(A2UIObject()),
            "children": .array([.object([
                "id": .string("hands"), "component": .string("Screen.Reaction"),
                "props": .object(["label": .string("Raised hands"), "emoji": .string("🙌")]), "children": .array([]),
            ])]),
        ])
        #expect(catalog.treeProblems(valid).isEmpty)
    }
}
