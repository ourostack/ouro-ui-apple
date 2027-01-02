import SwiftUI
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

    @Test func startingToListenPartWayNeverTakesALiveKeyboardsSpace() {
        #expect(after(.willHide, .didHide).leftSpace(below: 292, already: false), "on its way out")
        #expect(!after(.willShow, .didHide).leftSpace(below: 292, already: false), "the next one is up")
        #expect(!after(.didHide).leftSpace(below: 292, already: false), "the next one may be up")
    }

    #if os(macOS)
    /// The content lands where it would have with no keyboard, whether it fills the sheet or not. A Mac has no keyboard
    /// space, so a plain inset stands in for it.
    @Test(arguments: [nil, 60, 150, 300, 500] as [CGFloat?]) @MainActor func contentLandsWhereItWouldWithNoKeyboard(height: CGFloat?) {
        let usual = landing(height, inset: 0, takesBack: false)
        #expect(landing(height, inset: 292, takesBack: true).frame == usual.frame)
        #expect(landing(height, inset: 292, takesBack: false).frame != usual.frame, "the inset has to move it for this to prove anything")
        #expect(landing(height, inset: 292, takesBack: false).inset == 292, "content of any height sees all of the space")
    }

    /// A sheet that sizes itself to its content asks it these; the kit's wrapper has to answer as the content would.
    @Test(arguments: [.unspecified, ProposedViewSize(width: 500, height: nil), ProposedViewSize(width: nil, height: 700), ProposedViewSize(width: 500, height: 700)])
    @MainActor func contentAnswersItsOwnSize(offered: ProposedViewSize) {
        let card = Color.red.frame(width: 320, height: 240)
        #expect(answer(AnyView(card.modifier(OuroSpaceTakenBack(takesBack: false))), to: offered) == CGSize(width: 320, height: 240))
        #expect(answer(AnyView(Color.red.modifier(OuroSpaceTakenBack(takesBack: false))), to: offered) == answer(AnyView(Color.red), to: offered))
    }

    /// Offered too little height, a field keeps all of it, so its edge stays around its text. Three lines stand in for the
    /// largest text, which a Mac doesn't have.
    @Test @MainActor func aFieldKeepsItsHeightWhenOfferedLess() {
        let field = AnyView(OuroTextField("Name", text: .constant("")).composedInput(multiline: true, number: false))
        let whole = answer(field, to: ProposedViewSize(width: 320, height: nil)).height
        #expect(whole > 80, "taller than the least a field can be, \(whole)")
        for less in [0, 50, 70] as [CGFloat] {
            #expect(answer(field, to: ProposedViewSize(width: 320, height: less)).height == whole)
        }
        // A long answer gives up room for what is around it, down to its three lines, and scrolls.
        let long = AnyView(OuroTextField("Name", text: .constant(String(repeating: "line\n", count: 20))).composedInput(multiline: true, number: false))
        #expect(answer(long, to: ProposedViewSize(width: 320, height: nil)).height > 200)
        #expect(answer(long, to: ProposedViewSize(width: 320, height: 150)).height <= 150)
    }

    @MainActor private func answer(_ view: AnyView, to offered: ProposedViewSize) -> CGSize {
        final class Said: @unchecked Sendable { var size = CGSize.zero }
        struct Ask: Layout {
            let offered: ProposedViewSize, said: Said
            func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { said.size = subviews[0].sizeThatFits(offered); return CGSize(width: 10, height: 10) }
            func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {}
        }
        let said = Said()
        _ = NSHostingView(rootView: Ask(offered: offered, said: said) { view }).fittingSize
        return said.size
    }

    @MainActor private func landing(_ height: CGFloat?, inset: CGFloat, takesBack: Bool) -> (frame: CGRect, inset: CGFloat) {
        final class Seen { var frame = CGRect.null; var inset: CGFloat = -1 }
        let seen = Seen()
        let host = NSHostingView(rootView: Color.red
            .frame(height: height)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { seen.frame = $0 }
            .modifier(OuroSpaceTakenBack(takesBack: takesBack, regions: .all) { seen.inset = $0 })
            // A sheet centres its content; a bare hosting view on a Mac doesn't.
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity))
        host.additionalSafeAreaInsets = NSEdgeInsets(top: 0, left: 0, bottom: inset, right: 0)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 390), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        for _ in 0..<20 { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
        defer { window.close() }
        return (seen.frame, seen.inset)
    }
    #endif
}
