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

    @Test func everyCaseIsHere() {
        #expect(Self.cases("trees").count == 28)
        #expect(Self.cases("events").count == 66)
        #expect(Self.cases("catalogs").count == 4)
    }

    @Test(arguments: cases("trees")) func aTreesProblems(_ c: Case) throws {
        #expect(written(try Self.catalog().treeProblems(c.json["tree"]!)) == c.problems)
    }

    @Test(arguments: cases("events")) func anEventsProblems(_ c: Case) throws {
        let screens = Self.file["screens"]!, name = c.json["screen"]!.string!
        let tree = try ComposedNode(json: screens[name]!), drawn = try ComposedNode(json: screens[c.json["drawn"]?.string ?? name]!)
        #expect(written(try Self.catalog().eventProblems(c.json["event"]!, on: tree, drawn: drawn)) == c.problems)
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
}
