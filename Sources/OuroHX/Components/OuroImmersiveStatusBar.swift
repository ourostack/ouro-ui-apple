import SwiftUI

/// The band an iPad's status bar takes at the top of its window, for controls over a view that has no safe area there.
///
/// The system can't be asked instead: before iOS 27.1 it reports nothing, and from then on it reports the bar only to a
/// view that touches where it says the bar is, which on an iPad on its side or upside down is somewhere else (#750, #766).
struct OuroImmersiveStatusBar: Equatable {
    /// The band's height, from the window's top.
    var height: CGFloat

    /// How far down a view must keep its controls when its top is `y` below the window's: the part of the band over it,
    /// and never more than the band. So controls move with a view that scrolls away under the bar, rather than sticking.
    func inset(at y: CGFloat) -> CGFloat {
        min(height, max(0, height - y))
    }

    /// `reported` without the status bar, which ``inset(at:)`` stands for, in the points of a view of `size` whose top is
    /// `y` below the window's.
    func others(in reported: [CGRect], size: CGSize, y: CGFloat) -> [CGRect] {
        reported.filter { region in
            !(region.height <= OuroOcclusions.tallestStatusBar && region.minX <= 0 && region.maxX >= size.width && region.minY + y <= 0)
        }
    }

    /// The band once the window's top inset is `inset`: a hidden bar keeps the band it had, so controls that come and go
    /// with the bar hold still. Nil when it isn't known, before a hidden bar has been seen.
    static func next(after last: Self?, inset: CGFloat, isHidden: Bool) -> Self? {
        inset <= 0 && isHidden ? last : Self(height: max(0, inset))
    }
}

#if os(iOS)
import UIKit

/// Reads the band from the window this view is in. Show it with no opacity: a still picture (`ImageRenderer`) draws a
/// placeholder for any UIKit view.
struct OuroImmersiveStatusBarReader: UIViewRepresentable {
    @Binding var statusBar: OuroImmersiveStatusBar?

    func makeUIView(context: Context) -> Reader {
        let view = Reader()
        view.isUserInteractionEnabled = false
        view.onRead = { statusBar = $0 }
        return view
    }

    func updateUIView(_ view: Reader, context: Context) {
        view.onRead = { statusBar = $0 }
        view.setNeedsLayout()
    }

    final class Reader: UIView {
        var onRead: ((OuroImmersiveStatusBar?) -> Void)?
        private var last: OuroImmersiveStatusBar?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            setNeedsLayout()
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            setNeedsLayout()
        }

        /// Read in the layout pass, after SwiftUI's own update and before the frame is drawn.
        override func layoutSubviews() {
            super.layoutSubviews()
            guard let window else { return }
            let isHidden = window.windowScene?.statusBarManager?.isStatusBarHidden ?? false
            let now = OuroImmersiveStatusBar.next(after: last, inset: window.safeAreaInsets.top, isHidden: isHidden)
            guard now != last else { return }
            last = now
            onRead?(now)
        }
    }
}
#endif
