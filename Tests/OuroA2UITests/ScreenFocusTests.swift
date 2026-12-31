import Foundation
@testable import OuroA2UI
import Testing

/// Focus follows a part that a new tree draws as a new view, and is never taken from somebody who has moved on.
@MainActor @Suite struct ScreenFocusTests {
    private func screen(_ children: ComposedNode..., props: A2UIObject = A2UIObject()) -> ComposedNode { ComposedNode(id: "screen", component: "Stack", props: props, children: children) }
    private func send(_ props: A2UIObject = A2UIObject()) -> ComposedNode { ComposedNode(id: "send", component: "Screen.Button", props: props) }
    private func card(_ child: ComposedNode) -> ComposedNode { ComposedNode(id: "card", component: "Card", props: A2UIObject(), children: [child]) }

    /// Moved to another parent, laid out the other way, and named: SwiftUI makes a new view for each.
    @Test(arguments: 0..<3) func aPartThatIsANewViewGetsItBack(_ change: Int) async {
        let now = [screen(card(send())), screen(send(), props: ["direction": .string("horizontal")]), screen(send(["@label": .string("Send it")]))][change]
        let memory = OuroScreenFocusMemory()
        var restored: [[UInt8]] = []
        memory.moved(to: bytes("send"))
        memory.moved(to: nil)
        await memory.redrawn(from: screen(send()), to: now) { restored.append($0) }?.value
        #expect(restored == [bytes("send")])
    }

    @Test func aPartThatWasDisabledDoesNotTakeItBackLater() async {
        let memory = OuroScreenFocusMemory()
        var restored: [[UInt8]] = []
        let on = screen(send()), off = screen(send(["disabled": .bool(true)]))
        memory.moved(to: bytes("send"))
        await memory.redrawn(from: on, to: off) { restored.append($0) }?.value
        memory.moved(to: nil)
        await memory.redrawn(from: off, to: on) { restored.append($0) }?.value
        #expect(restored.isEmpty)
    }

    @Test func aPartThatCouldNotTakeItIsNotTriedAgain() async {
        let memory = OuroScreenFocusMemory()
        var tries = 0
        memory.moved(to: bytes("send"))
        memory.moved(to: nil)
        await memory.redrawn(from: screen(send()), to: screen(card(send()))) { _ in tries += 1 }?.value
        await memory.redrawn(from: screen(card(send())), to: screen(send())) { _ in tries += 1 }?.value
        #expect(tries == 1)
    }

    @Test func aPartThatKeptItIsRememberedForTheNextChange() async {
        let memory = OuroScreenFocusMemory()
        var restored: [[UInt8]] = []
        let titled = screen(send(), props: ["gap": .string("lg")])
        memory.moved(to: bytes("send"))
        await memory.redrawn(from: screen(send()), to: titled) { restored.append($0) }?.value
        #expect(restored.isEmpty)
        memory.moved(to: nil)
        await memory.redrawn(from: titled, to: screen(card(send()))) { restored.append($0) }?.value
        #expect(restored == [bytes("send")])
    }
}
