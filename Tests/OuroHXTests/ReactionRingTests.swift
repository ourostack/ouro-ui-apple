@testable import OuroHX
import SwiftUI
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

    @Test func theDiscUsesTheRoomierSideAndClampsVertically() {
        let placement = OuroReactionRingPlacement(
            window: CGSize(width: 800, height: 600), opener: CGRect(x: 700, y: 10, width: 44, height: 44),
            disc: 224, gap: 8, count: 2, rightToLeft: false
        )
        #expect(placement.disc == CGRect(x: 468, y: 0, width: 224, height: 224))
    }

    @Test(arguments: [false, true]) func equalSidesPreferTheEndSide(rightToLeft: Bool) {
        let placement = OuroReactionRingPlacement(
            window: CGSize(width: 800, height: 600), opener: CGRect(x: 378, y: 278, width: 44, height: 44),
            disc: 224, gap: 8, count: 2, rightToLeft: rightToLeft
        )
        #expect(placement.disc?.minX == (rightToLeft ? 146 : 430))
        #expect(placement.disc?.midY == 300)
    }

    @Test func theDiscUsesVerticalRoomBeforeFallingBackToAPanel() {
        let placement = OuroReactionRingPlacement(
            window: CGSize(width: 320, height: 700), opener: CGRect(x: 138, y: 20, width: 44, height: 44),
            disc: 224, gap: 8, count: 2, rightToLeft: false
        )
        #expect(placement.disc == CGRect(x: 48, y: 72, width: 224, height: 224))
    }

    @Test(arguments: [2, 11]) func aPanelIsCentredAndInsideTheWindow(count: Int) {
        let placement = OuroReactionRingPlacement(
            window: CGSize(width: 320, height: 300), opener: CGRect(x: 138, y: 128, width: 44, height: 44),
            disc: 224, gap: 8, count: count, rightToLeft: false
        )
        #expect(placement.disc == nil)
        #expect(placement.panel == CGRect(x: 8, y: 8, width: 304, height: 284))
    }

    @Test func largeTextFallsBackInsteadOfClippingTheDisc() {
        let placement = OuroReactionRingPlacement(
            window: CGSize(width: 800, height: 600), opener: CGRect(x: 378, y: 278, width: 44, height: 44),
            disc: 672, gap: 24, count: 2, rightToLeft: false
        )
        #expect(placement.disc == nil)
        #expect(CGRect(x: 0, y: 0, width: 800, height: 600).contains(placement.panel))
    }

    @Test func moreThanTenReactionsUseAPanelEvenWithRoomForADisc() {
        let placement = OuroReactionRingPlacement(
            window: CGSize(width: 1200, height: 900), opener: CGRect(x: 20, y: 20, width: 44, height: 44),
            disc: 224, gap: 8, count: 11, rightToLeft: false
        )
        #expect(placement.disc == nil)
        #expect(placement.panel.midX == 600)
        #expect(placement.panel.midY == 450)
    }

    @Test func theDiscKeepsClearOfTheStatusBarAndTheKeyboard() {
        let safe = EdgeInsets(top: 59, leading: 0, bottom: 336, trailing: 0)
        let usable = CGRect(x: 0, y: 59, width: 800, height: 505)
        for y in [CGFloat(60), 500] {
            let placement = OuroReactionRingPlacement(
                window: CGSize(width: 800, height: 900), safe: safe, opener: CGRect(x: 20, y: y, width: 44, height: 44),
                disc: 224, gap: 8, count: 6, rightToLeft: false
            )
            #expect(placement.disc.map(usable.contains) == true)
            #expect(usable.contains(placement.opener))
        }
    }

    @Test(arguments: [CGPoint(x: 20, y: -400), CGPoint(x: 20, y: 2000), CGPoint(x: -300, y: 40), CGPoint(x: 900, y: 40)])
    func aRingWhoseButtonIsOutOfViewStillOpensInView(at origin: CGPoint) {
        let window = CGRect(x: 0, y: 0, width: 390, height: 844)
        let placement = OuroReactionRingPlacement(
            window: window.size, opener: CGRect(origin: origin, size: CGSize(width: 44, height: 44)),
            disc: 224, gap: 8, count: 6, rightToLeft: false
        )
        #expect(window.contains(placement.opener))
        #expect(placement.disc.map(window.contains) == true)
        #expect(placement.disc?.intersects(placement.opener) == false)
    }

    @Test(arguments: OuroThemeName.allCases, [ColorScheme.light, .dark])
    func theIconAndEdgesReadInEveryTheme(theme: OuroThemeName, scheme: ColorScheme) {
        for contrast in [ColorSchemeContrast.standard, .increased] {
            let palette = OuroReactionRingPalette(style: OuroHXStyle(theme: OuroTokens.theme(theme), scheme: scheme, contrast: contrast))
            #expect(OuroColor.contrastRatio(palette.icon, palette.buttonFill) >= (contrast == .increased ? 7 : 5))
            #expect(OuroColor.contrastRatio(palette.buttonBorder, palette.buttonFill) >= 3)
            #expect(OuroColor.contrastRatio(palette.discBorder, palette.discFill) >= 3)
            #expect(OuroColor.contrastRatio(palette.ring, palette.discFill) >= 3)
        }
    }
}
