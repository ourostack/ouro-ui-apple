import Foundation
@testable import OuroA2UI
@testable import OuroHX
import SwiftUI
import Testing

/// What a tree's `Screen.ConfirmDialog`s ask, in what order, and what is left of the tree without them.
@Suite struct ScreenQuestionTests {
    private func node(_ id: String, _ component: String = "Stack", _ props: A2UIObject = [:], _ children: ComposedNode...) -> ComposedNode {
        ComposedNode(id: id, component: component, props: props, children: children)
    }

    private func question(_ id: String) -> ComposedNode {
        node(id, "Screen.ConfirmDialog", ["title": .string("Delete recipe?"), "confirmLabel": .string("Delete"), "tone": .string("destructive")])
    }

    private func ids(_ tree: ComposedNode, under covering: Set<String> = []) -> [String] {
        tree.questions(under: covering).map { String(decoding: $0.id, as: UTF8.self) }
    }

    @Test func theLastInTheTreeIsOnTopHoweverDeepItIs() {
        #expect(ids(node("root", "Stack", [:], node("group", "Stack", [:], question("first")), question("second"))) == ["first", "second"])
    }

    /// Nothing a person did to one under the app's own cover would count, so it isn't asked until the cover goes.
    @Test func oneWaitsUnderAnAppsOwnCoverThatComesAfterIt() {
        let tree = node("root", "Stack", [:], question("under"), node("note", "App.Note", [:], question("inside")), question("over"))
        #expect(ids(tree, under: ["App.Note"]) == ["inside", "over"])
        #expect(ids(tree) == ["under", "inside", "over"])
    }

    @Test func theTreeIsLaidOutAsIfItHeldNone() {
        let plain = node("root", "Stack", [:], node("words", "Text", ["text": .string("Lemon orzo")]), node("group"))
        let asks = node("root", "Stack", [:], question("a"), node("words", "Text", ["text": .string("Lemon orzo")]), node("group", "Stack", [:], question("b")))
        #expect(asks.withoutQuestions == plain)
        #expect(plain.withoutQuestions == plain)
        #expect(question("alone").withoutQuestions == nil)
    }

    @Test func itsWordsAreTheTreesAndCancelIsTheUsualNo() throws {
        let asked = try #require(question("sure").questions(under: []).first)
        #expect(asked == OuroQuestion(id: Array("sure".utf8), title: "Delete recipe?", spokenTitle: nil, description: nil, confirmLabel: "Delete", cancelLabel: nil, tone: .destructive, isBusy: false))
        #expect(asked.cancelLabel == "Cancel")
    }

    /// A screen drawn small asks over its whole window; one with room asks in its own middle, over the window's scrim.
    @Test func aSmallScreenAsksOverItsWindow() {
        let window = CGRect(x: -40, y: -100, width: 400, height: 800), safe = CGRect(x: -40, y: -50, width: 400, height: 700)
        let small = OuroQuestionPlace(area: CGSize(width: 320, height: 120), window: window, safe: safe)
        #expect(small.room == safe)
        #expect(small.insets(to: small.room, .leftToRight) == EdgeInsets(top: -50, leading: -40, bottom: -530, trailing: -40))
        let roomy = OuroQuestionPlace(area: CGSize(width: 320, height: 600), window: window, safe: safe)
        #expect(roomy.room == nil)
        #expect(roomy.insets(to: roomy.room, .leftToRight) == EdgeInsets())
        #expect(roomy.insets(to: CGRect(x: -10, y: 0, width: 320, height: 600), .rightToLeft) == EdgeInsets(top: 0, leading: 10, bottom: 0, trailing: -10))
    }
}
