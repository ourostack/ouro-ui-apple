import SwiftUI

/// Where a page's footer goes, core's `pageFooterPlace`, in points.
package struct OuroPageFooterPlace: Equatable, Sendable {
    /// What a page with a footer has to fill, and how tall its parts are at the person's text size.
    package struct Room: Equatable, Sendable {
        /// The page's own height; in a tab, down to the tabs.
        var height: CGFloat
        /// How much of that the keyboard covers; 0 when it is away, or floats.
        var keyboard: CGFloat
        /// What the page keeps clear at its top: the bar with the space behind the clock, or that space alone.
        var top: CGFloat
        /// All it holds but the footer, with its margins.
        var content: CGFloat
        /// The footer with its margins, and with the home bar's space while the keyboard is away.
        var footer: CGFloat

        package init(height: CGFloat, keyboard: CGFloat, top: CGFloat, content: CGFloat, footer: CGFloat) {
            (self.height, self.keyboard, self.top, self.content, self.footer) = (height, keyboard, top, content, footer)
        }
    }

    /// It stays where it is while the rest scrolls. Otherwise it comes after the rest and scrolls with it.
    package var stays: Bool
    /// Its top from the page's, before anything is scrolled.
    package var from: CGFloat
    /// How far the page scrolls: until the last thing is clear of the footer.
    package var scrolls: CGFloat

    package init(_ room: Room) {
        let height = room.height - room.keyboard
        let bottom = height - room.footer
        stays = height - room.top - room.footer >= height * OuroPageMetrics.footerLeastFree
        from = stays ? bottom : max(bottom, room.top + room.content)
        scrolls = max(0, room.top + room.content - bottom)
    }
}

/// How tall a page is, and what of it is covered.
struct OuroPageRoom: Equatable {
    /// All of the page with the keyboard away, from behind the clock to behind the home bar or the tabs.
    var page: CGFloat = 0
    /// What the home bar or the tabs take with the keyboard away.
    var below: CGFloat = 0
    /// What the page scrolls in, without what covers it.
    var clear: CGFloat = 0
    /// What covers it: the bar at the top; the keyboard, the home bar or the tabs at the bottom; a notch at the sides.
    var covered = EdgeInsets()

    /// More than any home bar needs, so an app's tabs are there, and the page ends above them.
    private var tabs: CGFloat { below > 40 ? below : 0 }

    func stays(footer: CGFloat) -> Bool {
        // Not measured yet.
        guard page > 0, clear > 0 || covered.bottom > 0 else { return true }
        let keyboard = covered.bottom > below + 0.5 ? covered.bottom : 0
        return OuroPageFooterPlace(.init(height: page - tabs, keyboard: max(0, keyboard - tabs), top: page - covered.bottom - clear, content: 0,
                                         footer: footer + (keyboard > 0 || tabs > 0 ? 0 : below))).stays
    }
}

extension View {
    /// Tells how tall the page is with the keyboard away.
    func ouroPageHeight(_ action: @escaping (_ page: CGFloat, _ below: CGFloat) -> Void) -> some View {
        background {
            Color.clear.accessibilityHidden(true)
                .onGeometryChange(for: [CGFloat].self) { [$0.size.height + $0.safeAreaInsets.top + $0.safeAreaInsets.bottom, $0.safeAreaInsets.bottom] } action: { action($0[0], $0[1]) }
                .ignoresSafeArea(.keyboard)
        }
    }
}

/// What stays at a page's bottom, as the last thing in its scroll view. It is one view wherever it goes, so what is focused or
/// pressed in it stays so: while it stays, it takes no height of its own, and is drawn in the space the scroll view keeps clear
/// for it (``OuroPage`` sets that as a safe area, so the system keeps fields and focus clear of it too).
struct OuroPageFooter: View {
    let parts: AnyView
    let stays: Bool
    let height: CGFloat
    let covered: EdgeInsets
    let page: Color
    let line: Color
    let focus: OuroPageFocus
    let onHeight: (CGFloat) -> Void
    @FocusState private var hasFocus: Bool

    var body: some View {
        let (stays, height) = (stays, height)
        ZStack(alignment: .top) {
            VStack(spacing: OuroPageMetrics.footerGap) { parts }
                .focused($hasFocus)
                .onChange(of: hasFocus) { focus.isInFooter = hasFocus }
                .environment(\.ouroButtonFillsWidth, true)
                .multilineTextAlignment(.center)
                .frame(maxWidth: OuroPageMetrics.footerWidth)
                .padding(.horizontal, OuroPageMetrics.margin)
                .padding(.vertical, OuroPageMetrics.footerGap)
                .frame(maxWidth: .infinity)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeight($0) }
                .background {
                    // On behind the home bar and a notch. It takes the taps, so none reaches a row behind it.
                    page.padding(.bottom, -covered.bottom).padding(.leading, -covered.leading).padding(.trailing, -covered.trailing)
                }
                .visualEffect { view, geometry in view.offset(y: Self.drop(geometry, stays: stays, height: height)) }
            line.frame(height: 1).padding(.leading, -covered.leading).padding(.trailing, -covered.trailing)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .visualEffect { view, geometry in
                    let drop = Self.drop(geometry, stays: stays, height: height)
                    return view.offset(y: drop).opacity(stays && drop < -0.5 ? 1 : 0)
                }
        }
        .frame(height: stays ? 0 : nil, alignment: .top)
    }

    /// How far from the end of what the page holds to where the footer is drawn.
    nonisolated private static func drop(_ geometry: GeometryProxy, stays: Bool, height: CGFloat) -> CGFloat {
        guard let clear = geometry.bounds(of: .scrollView) else { return 0 }
        // While it stays, what is clear ends where the footer starts.
        return stays ? clear.maxY : max(0, clear.maxY - height)
    }
}
