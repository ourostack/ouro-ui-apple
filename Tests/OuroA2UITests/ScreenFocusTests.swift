import Foundation
@testable import OuroA2UI
import Testing

/// Focus follows a part the tree moves to another parent, and is never taken from somebody who has moved on.
@MainActor @Suite struct ScreenFocusTests {
    private func screen(_ children: ComposedNode...) -> ComposedNode { ComposedNode(id: "screen", component: "Stack", props: A2UIObject(), children: children) }
    private func send(disabled: Bool = false) -> ComposedNode {
        ComposedNode(id: "send", component: "Screen.Button", props: ["label": .string("Send"), "disabled": .bool(disabled)])
    }
    private func card(_ child: ComposedNode) -> ComposedNode { ComposedNode(id: "card", component: "Card", props: A2UIObject(), children: [child]) }

    @Test func aPartThatMovedGetsItBack() async {
        let memory = OuroScreenFocusMemory()
        var restored: [[UInt8]] = []
        memory.moved(to: bytes("send"))
        memory.moved(to: nil)
        await memory.redrawn(from: screen(send()), to: screen(card(send()))) { restored.append($0) }?.value
        #expect(restored == [bytes("send")])
    }

    @Test func aPartThatWasDisabledDoesNotTakeItBackLater() async {
        let memory = OuroScreenFocusMemory()
        var restored: [[UInt8]] = []
        let on = screen(send()), off = screen(send(disabled: true))
        memory.moved(to: bytes("send"))
        await memory.redrawn(from: on, to: off) { restored.append($0) }?.value
        memory.moved(to: nil)
        await memory.redrawn(from: off, to: on) { restored.append($0) }?.value
        #expect(restored.isEmpty)
    }

    @Test func aPartThatCouldNotTakeItIsNotTriedAgain() async {
        let memory = OuroScreenFocusMemory()
        var tries = 0
        let outside = screen(send(disabled: true)), inside = screen(card(send(disabled: true)))
        memory.moved(to: bytes("send"))
        await memory.redrawn(from: outside, to: inside) { _ in tries += 1 }?.value
        await memory.redrawn(from: inside, to: outside) { _ in tries += 1 }?.value
        #expect(tries == 1)
    }
}
