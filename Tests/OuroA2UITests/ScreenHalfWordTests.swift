@testable import OuroA2UI
@testable import OuroHX
import Testing

/// A field on iPhone is told of each step of a half-composed word, and one on a Mac only of the finished word. `ScreenTypingTests`
/// composes in a Mac's real field, and this is the iPhone's order.
@Suite @MainActor struct ScreenHalfWordTests {
    @MainActor private final class Keyboard {
        var isHalf = false
        var all = ""
        var heard: [String] = []
        private(set) lazy var typing = OuroScreenTyping(halfWord: OuroHalfWord { self.isHalf } finish: {
            self.isHalf = false
            return self.all
        })

        func draws(_ text: String, _ edit: Int) -> OuroTypedField {
            let node = ComposedNode(id: "name", component: "Screen.TextField", props: ["label": .string("Name"), "text": .string(text), "edit": .string(String(edit))])
            typing.redrawn(node) { self.heard.append("\($0.value?["text"]?.string ?? "") \(Int($0.value?["edit"]?.number ?? -1))") }
            return typing.field(node)
        }
        func composes(_ text: String, in field: OuroTypedField) {
            (isHalf, all) = (true, text)
            field.typed(text)
        }
    }

    @Test func aTreeWithTheLatestEditWaitsUntilTheWordIsFinished() async throws {
        let keyboard = Keyboard(), field = keyboard.draws("", 0)
        keyboard.composes("に", in: field)
        keyboard.composes("にほ", in: field)
        _ = keyboard.draws("NIHO", 2)
        try await Task.sleep(for: OuroTypedField.pause + .milliseconds(200))
        #expect(field.text == "にほ")
        #expect(keyboard.heard.isEmpty)
        keyboard.isHalf = false
        for _ in 0..<200 where field.text != "NIHO" { try await Task.sleep(for: .milliseconds(10)) }
        #expect(field.text == "NIHO")
    }

    @Test func aWordIsFinishedBeforeTheAppIsToldAnythingElse() {
        let keyboard = Keyboard(), field = keyboard.draws("", 0)
        keyboard.composes("にほ", in: field)
        keyboard.typing.tellBeforeOthers()
        #expect(!keyboard.isHalf)
        #expect(keyboard.heard == ["にほ 1"])
        // Text from another device isn't this person's, and a field nobody typed in says nothing.
        let other = Keyboard()
        _ = other.draws("from elsewhere", 7)
        other.typing.tellBeforeOthers()
        #expect(other.heard.isEmpty)
    }
}
