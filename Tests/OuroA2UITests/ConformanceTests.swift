import Foundation
@testable import OuroA2UI
import Testing

/// Core's conformance cases (`standard/hx/a2ui/conformance`, each pinned in `core-provenance.json`'s `tree`): each
/// stream must resolve to the case's `expect`, byte for byte as core's reference resolver writes it: every surface's
/// tree, or every problem.
@Suite struct ConformanceTests {
    static let root = Bundle.module.url(forResource: "Conformance", withExtension: nil)!

    static var cases: [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: root.appending(path: "cases").path))?.filter { $0.hasSuffix(".json") }.sorted() ?? []
    }

    static func load(_ path: String) throws -> A2UIJSON { try A2UIJSON.parse(Data(contentsOf: root.appending(path: path))) }

    /// When OURO_CASE_RESULTS names a file, each case appends `<case>\t<pass|FAIL>` there, which CI turns into a per-case table.
    static func record(_ name: String, _ passed: Bool) {
        guard let path = ProcessInfo.processInfo.environment["OURO_CASE_RESULTS"] else { return }
        let line = "\(name)\t\(passed ? "pass" : "FAIL")\n"
        let fd = open(path, O_WRONLY | O_APPEND | O_CREAT, 0o644)
        guard fd >= 0 else { return }
        defer { close(fd) }
        _ = line.withCString { write(fd, $0, strlen($0)) }
    }

    @Test func everyCaseIsHere() {
        #expect(Self.cases.count == 21)
    }

    @Test(arguments: cases.filter { !NameRule.cases.contains($0) }) func resolvesToExpect(_ name: String) throws {
        let c = try Self.load("cases/\(name)")
        let catalog = try A2UICatalog(json: Self.load(c["catalog"]!.string!))
        let got: A2UIJSON
        switch A2UI.resolve(c["messages"]!, catalog: catalog) {
        case .success(let surfaces):
            var o = A2UIObject()
            for (id, node) in surfaces { o[id] = node?.json ?? .null }
            got = .object(["surfaces": .object(o)])
        case .failure(let p):
            got = .object(["problems": .array(p.problems.map(\.json))])
        }
        let passed = got.serialized == c["expect"]!.serialized && name.hasPrefix("invalid-") == (got["problems"] != nil)
        Self.record(name, passed)
        #expect(got.serialized == c["expect"]!.serialized, "\(name)")
        #expect(name.hasPrefix("invalid-") == (got["problems"] != nil))
    }

    /// Core's "every tree the A2UI adapter resolves passes the composed tree's own validator", for every valid case.
    @Test(arguments: cases.filter { !$0.hasPrefix("invalid-") && !NameRule.cases.contains($0) })
    func everyResolvedTreePassesTheTreesValidator(_ name: String) throws {
        let c = try Self.load("cases/\(name)")
        let catalog = try A2UICatalog(json: Self.load(c["catalog"]!.string!))
        let surfaces = try #require(c["expect"]?["surfaces"]?.object)
        for (id, tree) in surfaces.pairs where tree != .null {
            #expect(ComposedTree.validate(tree, catalog: catalog) == [], "\(name) surface \(id)")
            #expect(try ComposedTree(tree: tree, catalog: catalog).root.json.serialized == tree.serialized)
        }
    }

    @Test(.enabled(if: NameRule.isHere, NameRule.waits), arguments: NameRule.cases)
    func aCaseAboutNamesDoesTooAtTheNameRulesRelease(_ name: String) throws {
        try resolvesToExpect(name)
        if !name.hasPrefix("invalid-") { try everyResolvedTreePassesTheTreesValidator(name) }
    }

    @Test func numbersReadAsJavaScriptWritesThem() {
        #expect(A2UIJSON.numberText(4) == "4")
        #expect(A2UIJSON.numberText(0.5) == "0.5")
        #expect(A2UIJSON.numberText(-12.25) == "-12.25")
        #expect(A2UIJSON.numberText(1e-7) == "1e-7")
        #expect(A2UIJSON.numberText(1e21) == "1e+21")
    }

    @Test func jsonRoundTripsKeyOrder() throws {
        let text = #"{"b":1,"a":[true,null,"x\n\"y"],"c":{"z":0.5,"y":"é"}}"#
        #expect(try A2UIJSON.parse(text).serialized == text)
    }

    @Test func aPressedButtonSaysThePersonPressedIt() throws {
        let c = try Self.load("cases/action-buttons.json")
        let catalog = try A2UICatalog(json: Self.load("recipe.catalog.json"))
        guard case .success(let surfaces) = A2UI.resolve(c["messages"]!, catalog: catalog), let root = surfaces.first?.1 else {
            Issue.record("action-buttons.json didn't resolve")
            return
        }
        let byPress = Dictionary(grouping: root.children, by: { $0.text("press") })
        let shop = try #require(root.children.first { $0.text("action") == "add_recipe_to_shopping_list" })
        let msg = try #require(A2UI.actionMessage(surfaceId: "buttons", button: shop, timestamp: "2026-11-13T00:00:00Z"))
        #expect(msg.serialized == #"{"version":"1.0","action":{"name":"add_recipe_to_shopping_list","surfaceId":"buttons","sourceComponentId":"shop","timestamp":"2026-11-13T00:00:00Z","userMessage":"Add ingredients to list","context":{"recipe":"rcp_123","servings":4},"metadata":{"extensions":{"bot_ouroboros_action":{"consent":"write","by":"person"}}}}}"#)
        let share = try #require(byPress["confirm"]?.first)
        #expect(A2UI.actionMessage(surfaceId: "buttons", button: share, timestamp: "t") == nil)
        #expect(A2UI.actionMessage(surfaceId: "buttons", button: share, timestamp: "t", confirmed: true)?["action"]?["metadata"]?["extensions"]?["bot_ouroboros_action"]?["confirmed"] == .bool(true))
        let order = try #require(byPress["handoff"]?.first)
        #expect(A2UI.actionMessage(surfaceId: "buttons", button: order, timestamp: "t", confirmed: true) == nil)
    }

    /// Core's "a pressed button's action message says how the press arrived, and every origin sends the same action and
    /// input" (`test/a2ui.test.mts`), on the same case and buttons: `action-buttons.json`'s `shop` and `share`.
    @Test func aPressedButtonsMessageSaysHowThePressArrived() throws {
        let c = try Self.load("cases/action-buttons.json")
        let catalog = try A2UICatalog(json: Self.load("recipe.catalog.json"))
        guard case .success(let surfaces) = A2UI.resolve(c["messages"]!, catalog: catalog), let root = surfaces.first?.1 else {
            Issue.record("action-buttons.json didn't resolve")
            return
        }
        let shop = try #require(root.children.first { $0.id == "shop" })
        let share = try #require(root.children.first { $0.id == "share" })
        let sent = try A2UIPressOrigin.allCases.map { origin in
            try #require(A2UI.actionMessage(surfaceId: "buttons", button: shop, timestamp: "t", origin: origin)?["action"]?.object)
        }
        func extensionOf(_ action: A2UIObject) -> A2UIObject? { action["metadata"]?["extensions"]?[A2UI.actionExtensionKey]?.object }
        func withoutMetadata(_ action: A2UIObject) -> A2UIObject {
            var rest = action
            rest["metadata"] = nil
            return rest
        }
        for action in sent {
            #expect(withoutMetadata(action) == withoutMetadata(sent[0]), "the same action, input and label from every origin")
            #expect(extensionOf(action)?.keys == ["consent", "by", "origin"])
        }
        #expect(sent.map { extensionOf($0)?["origin"]?.string } == ["pointer", "keyboard", "assistive-technology"])
        let confirmed = try #require(A2UI.actionMessage(surfaceId: "b", button: share, timestamp: "t", confirmed: true, origin: .keyboard))
        #expect(confirmed["action"]?["metadata"]?.serialized
                == #"{"extensions":{"bot_ouroboros_action":{"consent":"consequential","by":"person","confirmed":true,"origin":"keyboard"}}}"#)
    }
}
