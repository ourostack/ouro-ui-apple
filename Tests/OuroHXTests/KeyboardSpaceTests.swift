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

    @Test func aKeyboardOnItsWayOutWhenTheFirstSheetOpensHasGone() {
        #expect(after(.willHide, .didHide).leftSpace(below: 292, already: false))
        #expect(after(.didHide).leftSpace(below: 292, already: false))
    }

    #if os(macOS)
    /// The content lands where it would have with no keyboard, whether it fills the sheet or not. A Mac has no keyboard
    /// space, so a plain inset stands in for it.
    @Test(arguments: [nil, 60, 150, 300] as [CGFloat?]) @MainActor func contentLandsWhereItWouldWithNoKeyboard(height: CGFloat?) {
        let usual = landing(height, inset: 0, takesBack: false)
        #expect(landing(height, inset: 292, takesBack: true).frame == usual.frame)
        #expect(landing(height, inset: 292, takesBack: false).frame != usual.frame, "the inset has to move it for this to prove anything")
        #expect(landing(height, inset: 292, takesBack: false).inset == 292, "short content still sees the space")
    }

    @MainActor private func landing(_ height: CGFloat?, inset: CGFloat, takesBack: Bool) -> (frame: CGRect, inset: CGFloat) {
        final class Seen { var frame = CGRect.null; var inset: CGFloat = -1 }
        let seen = Seen()
        let host = NSHostingView(rootView: Color.red
            .frame(height: height)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { seen.frame = $0 }
            .modifier(OuroSpaceTakenBack(takesBack: takesBack, regions: .all) { seen.inset = $0 }))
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
