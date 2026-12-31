@testable import OuroHX
import Testing

@Suite struct ReactionRingTests {
    @Test func positionsComeFromTheSharedTurnRule() {
        for count in 1...12 {
            for index in 0..<count {
                let place = OuroReactionRingMetrics.place(index: index, count: count)
                let turn = OuroTurn.place(index: index, count: count)
                #expect(abs(place.angle - turn.angle) < 0.000_001)
                #expect(abs(place.x - turn.x) < 0.000_001)
                #expect(abs(place.y - turn.y) < 0.000_001)
            }
        }
    }

    @Test func reactionsKeepTheirTreeIdentityAndState() {
        let reaction = OuroReactionRingItem(id: "hands", label: "Raised hands", emoji: "🙌", mine: true, disabled: false)
        #expect(reaction.id == "hands")
        #expect(reaction.mine)
        #expect(!reaction.disabled)
    }

    @Test func theControlKeepsCoreTouchTargets() {
        #expect(OuroReactionRingMetrics.button == 44)
        #expect(OuroReactionRingMetrics.target == 50)
    }
}
