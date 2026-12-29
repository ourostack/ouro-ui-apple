import SwiftUI

/// The band an iPad's status bar takes at the top of its window, for controls over a view that has no safe area there.
///
/// The system's report can't be used instead. An app hears nothing before iOS 27.1, or when it is built with an older SDK.
/// From then on only a view that touches where the system says the bar is hears of it, and on an iPad on its side or
/// upside down that is somewhere else (#750, #766).
struct OuroImmersiveStatusBar: Equatable {
    /// The band's height, from the window's top.
    var height: CGFloat
    /// The window's size, which a report of its status bar is as long as one side of.
    var window: CGSize

    /// How far down a view must keep its controls when its top is `y` below the window's: the part of the band over it,
    /// and never more than the band. So controls move with a view that scrolls away under the bar, rather than sticking.
    func inset(at y: CGFloat) -> CGFloat {
        min(height, max(0, height - y))
    }

    /// Whether `region`, as the system reports it, is the status bar: a thin strip as long as a side of the window,
    /// wherever it is said to be. A camera or sensor housing is never that long.
    func isReport(_ region: CGRect) -> Bool {
        min(region.width, region.height) <= OuroOcclusions.tallestStatusBar
            && max(region.width, region.height) >= min(window.width, window.height) - 1
    }

    /// What controls keep clear of in a view whose top is `y` below the window's: `safeArea` down to the band's foot at
    /// least, and `reported` (as the system gives it, uncorrected) without the status bar, which the band stands for.
    func surroundings(safeArea: EdgeInsets, reported: [CGRect], y: CGFloat) -> (safeArea: EdgeInsets, occlusions: [CGRect]) {
        var safeArea = safeArea
        safeArea.top = max(safeArea.top, inset(at: y))
        return (safeArea, reported.filter { !isReport($0) })
    }

    /// The band's height when the window's top inset is `inset`. A hidden bar keeps the height it was last `seen` with,
    /// so controls that come and go with the bar hold still; nil when it hasn't been seen.
    static func height(inset: CGFloat, isHidden: Bool, seen: CGFloat?) -> CGFloat? {
        if inset > 0 { return inset }
        return isHidden ? seen : 0
    }
}

#if os(iOS)
import UIKit

/// Reads the band from the window this view is in. Show it with no opacity: a still picture (`ImageRenderer`) draws a
/// placeholder for any UIKit view.
struct OuroImmersiveStatusBarReader: UIViewRepresentable {
    /// Where the view is in its window: a new place is a reason to read again.
    var y: CGFloat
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
        /// The height each window's band was last seen with, for a view made while the bar is hidden.
        private static let seen = NSMapTable<UIWindow, NSNumber>.weakToStrongObjects()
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

        /// Read in the layout pass, not in the middle of SwiftUI's own update, when its state mustn't change.
        override func layoutSubviews() {
            super.layoutSubviews()
            guard let window else { return }
            let inset = window.safeAreaInsets.top
            if inset > 0 { Self.seen.setObject(NSNumber(value: Double(inset)), forKey: window) }
            let height = OuroImmersiveStatusBar.height(
                inset: inset, isHidden: window.windowScene?.statusBarManager?.isStatusBarHidden ?? false,
                seen: Self.seen.object(forKey: window).map { CGFloat($0.doubleValue) })
            let now = height.map { OuroImmersiveStatusBar(height: $0, window: window.bounds.size) }
            guard now != last else { return }
            last = now
            onRead?(now)
        }
    }
}
#endif
