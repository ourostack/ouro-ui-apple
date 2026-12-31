import Foundation
import OuroA2UI
import Testing
@testable import OuroApp

/// Core's rules for a screen, as the host asks them.
@Suite struct PartsTests {
    private let rules: any OuroAppScreenRules = try! OuroScreenCatalog(parts: .parse(#"""
        {"App.Rating":{"description":"Stars.","props":{"label":{"description":"Its name.","required":true,"type":{"kind":"string"}}},"namedBy":"label","events":{
          "rate":{"description":"They chose.","value":{"stars":{"description":"How many.","type":"number"}}}}}}
        """#))
    private let tree = ComposedNode(id: "page", component: "Stack", props: [:], children: [
        ComposedNode(id: "add", component: "Screen.Button", props: ["label": .string("Add")]),
        ComposedNode(id: "rating", component: "App.Rating", props: ["label": .string("Rating")]),
    ])

    @Test func aGoodTreeAndItsEventsPass() {
        #expect(rules.problems(in: tree) == [])
        #expect(rules.problems(with: OuroAppEvent(id: "add", "press", origin: "keyboard"), on: tree, drawn: tree) == [])
        #expect(rules.problems(with: OuroAppEvent(id: "rating", "rate", value: ["stars": 4]), on: tree, drawn: tree) == [])
    }

    @Test(arguments: [
        OuroAppEvent(id: "gone", "press"), OuroAppEvent(id: "add", "hold"), OuroAppEvent(id: "add", "press", value: ["times": 2]),
        OuroAppEvent(id: "rating", "rate"), OuroAppEvent(id: "rating", "rate", value: ["stars": "four"]), OuroAppEvent(id: "rating", "rate", value: ["stars": .bytes(Data())]),
    ]) func anEventThatDoesntCountIsRefused(_ event: OuroAppEvent) {
        #expect(rules.problems(with: event, on: tree, drawn: tree) != [])
    }

    @Test func aPartNobodyDeclaredIsRefused() {
        #expect(rules.problems(in: ComposedNode(id: "x", component: "App.Other", props: [:])) != [])
    }

    @Test func aPartsEventReachesTheHostWhole() {
        let event = OuroAppEvent(OuroScreenEvent(id: "rating", event: "rate", value: ["stars": .number(4), "why": .array([.string("good"), .bool(true), .null])], origin: .pointer))
        #expect(event == OuroAppEvent(id: "rating", "rate", value: ["stars": 4, "why": ["good", true, nil]], origin: "pointer"))
    }
}
