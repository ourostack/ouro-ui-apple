import Foundation
@testable import OuroA2UI
import OuroHX
import SwiftUI
import Testing

/// Core's cases for an app's own screen (`standard/hx/composed/screens/screens.cases.json`, pinned in
/// `core-provenance.json`): every problem in each, by path and words. Ouro Current moves the file to each new core, which
/// can have parts and props before this kit draws them, so a case that needs one waits until it does.
@Suite struct ScreenCaseTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let json: A2UIJSON
        var testDescription: String { json["why"]?.string ?? "?" }
        var problems: [String] { (json["problems"]?.array ?? []).map(\.serialized) }
    }

    /// One of its trees is 602 deep, to be refused by the check rather than the reader.
    static let file: A2UIJSON = try! A2UIJSON.parse(Data(contentsOf: Bundle.module.url(forResource: "Screen", withExtension: nil)!.appending(path: "screens.cases.json")), maxDepth: 1024)
    static func cases(_ key: String) -> [Case] { (file[key]?.array ?? []).map(Case.init) }
    static func catalog() throws -> OuroScreenCatalog { try OuroScreenCatalog(parts: .object(parts)) }

    /// The app's parts in core's file, without what this kit doesn't read of them.
    static let parts: A2UIObject = {
        var parts = A2UIObject()
        for (name, part) in file["parts"]!.object!.pairs {
            var read = A2UIObject()
            for (field, value) in part.object!.pairs where OuroScreenCatalog.partFields.contains(field) { read[field] = value }
            parts[name] = .object(read)
        }
        return parts
    }()
    /// The app's parts this kit can't read all of.
    static let unread = Set(file["parts"]!.object!.pairs.filter { $1 != parts[$0] }.map(\.0))

    /// Whether this kit has every part and prop in a tree. `whole` leaves out the app's parts it can't read all of too.
    /// It keeps its own list: one tree is 301 deep, and a call for each level fills a test thread's 512 KB stack.
    static func has(_ tree: A2UIJSON, whole: Bool) -> Bool {
        var left = [tree]
        while let node = left.popLast() {
            left += node["children"]?.array ?? []
            guard let name = node["component"]?.string else { continue }
            if whole, unread.contains(name) { return false }
            guard name.hasPrefix("Screen.") else { continue }
            guard let part = OuroScreenCatalog.screenParts.first(where: { $0.0 == name })?.1 else { return false }
            let known = part.spec.props.map(\.name)
            guard (node["props"]?.object?.keys ?? []).allSatisfy({ $0.hasPrefix("@") || known.contains($0) }) else { return false }
        }
        return true
    }
    static let trees = cases("trees").filter { has($0.json["tree"]!, whole: true) }
    static let events = cases("events").filter { c in
        [c.json["screen"], c.json["drawn"]].allSatisfy { name in name?.string.map { has(file["screens"]![$0]!, whole: false) } ?? true }
    }

    /// Core's words with the names of the screen parts this kit doesn't have taken out of its lists.
    static func here(_ problems: [String]) -> [String] {
        problems.map { problem in
            problem.replacing(#/, (Screen\.[A-Za-z]+)/#) { match in
                OuroScreenCatalog.screenParts.contains { $0.0 == match.1 } ? String(match.0) : ""
            }
        }
    }

    static func agents() throws -> A2UICatalog { try A2UICatalog(json: A2UIJSON.parse(Data(contentsOf: ConformanceTests.root.appending(path: "catalog.json")))) }

    private func written(_ problems: [ComposedTreeProblem]) -> [String] {
        problems.map { A2UIJSON.object(["path": .string($0.path), "message": .string($0.message)]).serialized }
    }

    /// How many this kit ran when it last gained a part. A newer core can only add to them.
    @Test func noCaseIsLost() {
        #expect(Self.trees.count >= 33)
        #expect(Self.events.count >= 72)
        #expect(Self.cases("catalogs").count >= 4)
        #expect(Self.cases("fills").count >= 12)
    }

    @Test(arguments: trees) func aTreesProblems(_ c: Case) throws {
        #expect(written(try Self.catalog().treeProblems(c.json["tree"]!)) == Self.here(c.problems))
    }

    @Test(arguments: events) func anEventsProblems(_ c: Case) throws {
        let screens = Self.file["screens"]!, name = c.json["screen"]!.string!
        let tree = try ComposedNode(json: screens[name]!), drawn = try ComposedNode(json: screens[c.json["drawn"]?.string ?? name]!)
        #expect(written(try Self.catalog().eventProblems(c.json["event"]!, on: tree, drawn: drawn)) == c.problems)
    }

    /// What is drawn on a colour of the app's own, to the byte.
    @Test(arguments: cases("fills")) func aFillsColors(_ c: Case) throws {
        let want = c.json["colors"]!, got = try #require(OuroFillColors(c.json["fill"]!.string!, moreContrast: c.json["moreContrast"] == .bool(true)))
        #expect([got.fill, got.words, got.hover, got.pressed] == ["fill", "words", "hover", "pressed"].map { want[$0]?.string })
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

    @Test func typingPartsOnlyAcceptEditNumbers() throws {
        let catalog = try Self.catalog()
        func problems(_ component: String, _ edit: String?) -> [ComposedTreeProblem] {
            var props: A2UIObject = ["label": .string("Note")]
            if let edit { props["edit"] = .string(edit) }
            return catalog.treeProblems(.object(["id": .string("note"), "component": .string(component), "props": .object(props), "children": .array([])]))
        }
        for edit in [nil, "0", "4", "999999999999999"] {
            #expect(problems("App.Note", edit).isEmpty)
        }
        for edit in ["", "01", "-1", "5.0", "1000000000000000", "٤", "1\n"] {
            let found = problems("App.Note", edit)
            #expect(found.count == 1)
            #expect(found.first?.path == "/props/edit")
            #expect(found.first?.message == "edit is \(A2UIJSON.string(edit).serialized), which isn't the number of an edit. Fix: send back the one its last change had, in digits such as 4, or leave it out.")
        }
        #expect(problems("App.Switch", "not a number").isEmpty)
    }

    @Test func typingEventsOnlyAcceptEditNumbersThatTreesCanReturn() throws {
        let catalog = try Self.catalog()
        let node = ComposedNode(id: "note", component: "App.Note", props: ["label": .string("Note")])
        func problems(_ edit: Double) -> [ComposedTreeProblem] {
            let event = OuroScreenEvent(id: "note", event: "change", value: ["text": .string("Hello"), "edit": .number(edit)])
            return catalog.eventProblems(event, on: node, drawn: node)
        }
        for edit in [0.0, 4, 999_999_999_999_999] {
            #expect(problems(edit).isEmpty)
        }
        for edit in [-1.0, 1.5, 1_000_000_000_000_000] {
            let found = problems(edit)
            #expect(found.count == 1)
            #expect(found.first?.path == "/value/edit")
            #expect(found.first?.message == "edit is a whole number from 0, of up to 15 digits.")
        }
        let submit = OuroScreenEvent(id: "note", event: "submit", value: ["text": .string("Hello"), "edit": .number(1.5)])
        #expect(catalog.eventProblems(submit, on: node, drawn: node).isEmpty)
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
