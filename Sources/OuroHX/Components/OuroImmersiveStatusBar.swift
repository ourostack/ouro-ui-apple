import SwiftUI

/// The band an iPad's status bar takes at the top of its window, for controls over a view that has no safe area there.
///
/// The system's report can't be used instead. An app hears nothing before iOS 27.1, or when it is built with an older SDK.
/// From then on only a view that touches where the system says the bar is hears of it, and on an iPad on its side or
/// upside down that is somewhere else (#750, #766).
struct OuroImmersiveStatusBar: Equatable {
    /// The band's height, from the window's top: none until it is read.
    var height: CGFloat = 0

    /// How far down a view must keep its controls when its top is `y` below the window's: the part of the band over it,
    /// and never more than the band. So controls move with a view that scrolls away under the bar, rather than sticking.
    func inset(at y: CGFloat) -> CGFloat {
        min(height, max(0, height - y))
    }

    /// Whether `region` is a report of the status bar, wherever the system says it is: thin and long. On iPadOS 27.2 it is
    /// always as long as the screen, even for a window or a view that is smaller, and the window's own buttons, which
    /// controls must keep clear of, are 41 by 22 points.
    static func isReport(_ region: CGRect) -> Bool {
        min(region.width, region.height) <= OuroOcclusions.tallestStatusBar && max(region.width, region.height) >= 200
    }

    /// What controls keep clear of in a view whose top is `y` below the window's: `safeArea` down to the band's foot at
    /// least, and `reported` (as the system gives it, uncorrected) without the status bar, which the band stands for.
    func surroundings(safeArea: EdgeInsets, reported: [CGRect], y: CGFloat) -> (safeArea: EdgeInsets, occlusions: [CGRect]) {
        var safeArea = safeArea
        safeArea.top = max(safeArea.top, inset(at: y))
        return (safeArea, reported.filter { !Self.isReport($0) })
    }

    /// The band's height when the window's top inset is `inset`. While a bar hides, a window at the screen's top keeps
    /// the height it was last `seen` with, so controls that come and go with the bar hold still. A window further down
    /// goes by its inset, which on iPadOS 27.2 is 10 points with the bar shown or hidden, and leaves `seen` as it was.
    static func height(inset: CGFloat, isAtScreenTop: Bool, seen: inout CGFloat?) -> CGFloat {
        guard isAtScreenTop else { return inset }
        if inset > 0 { seen = inset }
        return seen ?? 0
    }
}

#if os(iOS)
import UIKit

/// Reads the band from the window this view is in. Show it with no opacity: a still picture (`ImageRenderer`) draws a
/// placeholder for any UIKit view.
struct OuroImmersiveStatusBarReader: UIViewRepresentable {
    /// Where the view is in its window, and whether its controls are up: a change in either is a reason to read again,
    /// because nothing says when a window has moved.
    var y: CGFloat
    var isPresented: Bool
    @Binding var statusBar: OuroImmersiveStatusBar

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
        /// The height each window's band was last seen with at the screen's top, for a view made while the bar is hidden.
        private static let seen = NSMapTable<UIWindow, NSNumber>.weakToStrongObjects()
        var onRead: ((OuroImmersiveStatusBar) -> Void)?
        private var last = OuroImmersiveStatusBar()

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
            let isAtScreenTop = window.windowScene.map { window.convert(window.bounds, to: $0.screen.coordinateSpace).minY < 1 } ?? true
            var seen = Self.seen.object(forKey: window).map { CGFloat($0.doubleValue) }
            let now = OuroImmersiveStatusBar(height: OuroImmersiveStatusBar.height(inset: inset, isAtScreenTop: isAtScreenTop, seen: &seen))
            if let seen { Self.seen.setObject(NSNumber(value: Double(seen)), forKey: window) }
            guard now != last else { return }
            last = now
            onRead?(now)
        }
    }
}
#endif
