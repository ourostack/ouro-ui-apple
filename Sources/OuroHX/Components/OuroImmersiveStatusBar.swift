import SwiftUI

/// An iPad's status bar as its window scene gives it, for controls over a view the system tells nothing about: iOS
/// reports the bar only to a view that touches the strip it reports, which on an iPad on its side or upside down isn't
/// where the bar is (#750, #766).
struct OuroImmersiveStatusBar: Equatable {
    /// The bar in the window's points; nil when it is hidden.
    var frame: CGRect?

    /// `reported` and the bar, in the points of a view whose top-left corner is at `origin` in the window. Nothing is
    /// added where a safe area already keeps the top clear, or where a report already covers the bar.
    func added(to reported: [CGRect], safeAreaTop: CGFloat, origin: CGPoint) -> [CGRect] {
        guard safeAreaTop <= 0, let frame, !frame.isEmpty else { return reported }
        let bar = frame.offsetBy(dx: -origin.x, dy: -origin.y)
        return reported.contains { $0.contains(bar) } ? reported : reported + [bar]
    }
}

#if os(iOS)
import UIKit

/// Reads the status bar of the window this view is in. It draws nothing.
struct OuroImmersiveStatusBarReader: UIViewRepresentable {
    /// Nil until the bar has been read.
    @Binding var statusBar: OuroImmersiveStatusBar?

    func makeUIView(context: Context) -> Reader {
        let view = Reader()
        view.isUserInteractionEnabled = false
        view.onRead = { statusBar = $0 }
        return view
    }

    func updateUIView(_ view: Reader, context: Context) {
        view.onRead = { statusBar = $0 }
        view.read()
    }

    final class Reader: UIView {
        var onRead: ((OuroImmersiveStatusBar) -> Void)?
        private var last: OuroImmersiveStatusBar?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            read()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            read()
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            read()
        }

        func read() {
            guard let window, let scene = window.windowScene else { return }
            var now = OuroImmersiveStatusBar()
            if let bar = scene.statusBarManager, !bar.isStatusBarHidden {
                now.frame = window.convert(bar.statusBarFrame, from: scene.coordinateSpace)
            }
            guard now != last else { return }
            last = now
            // SwiftUI can be in the middle of an update here, when its state mustn't change.
            Task { @MainActor [weak self] in
                guard let self, let last = self.last else { return }
                self.onRead?(last)
            }
        }
    }
}
#endif
