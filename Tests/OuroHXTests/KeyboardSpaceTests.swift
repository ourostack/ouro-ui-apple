import Testing
@testable import OuroHX

/// A sheet takes back the space of a keyboard that has gone, and never a live one's (#868).
struct KeyboardSpaceTests {
    private func after(_ news: OuroKeyboardPresence.News...) -> OuroKeyboardPresence {
        var presence = OuroKeyboardPresence()
        news.forEach { presence.hear($0) }
        return presence
    }

    @Test func spaceLeftByAGoneKeyboardIsTakenBack() {
        // What a shut Duo's sheet kept: 292 points, where 34 were the home indicator's.
        let gone = after(.willShow, .willHide, .didHide)
        #expect(gone.leftSpace(below: 292, already: false))
        #expect(gone.leftSpace(below: 34, already: true), "taking it back mustn't undo itself")
        #expect(!gone.leftSpace(below: 34, already: false))
    }

    @Test func aKeyboardThatIsUpOrMovingKeepsItsSpace() {
        #expect(!after().leftSpace(below: 292, already: false), "nothing heard yet")
        #expect(!after(.willShow, .willHide).leftSpace(below: 292, already: false), "still sliding away")
        #expect(!after(.willShow, .willHide, .didHide, .willShow).leftSpace(below: 292, already: true))
        #expect(!after(.willShow, .willHide, .willShow, .didHide).leftSpace(below: 292, already: false), "on to the next field")
    }
}
