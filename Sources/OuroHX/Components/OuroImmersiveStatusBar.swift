import SwiftUI

enum OuroImmersiveStatusBar {
    static func regions(_ reported: [CGRect], safeArea: EdgeInsets, statusBar: CGRect?) -> [CGRect] {
        guard safeArea.top <= 0, let statusBar, !statusBar.isEmpty else { return reported }
        return reported + [statusBar]
    }
}

#if os(iOS)
import UIKit

struct OuroImmersiveStatusBarReader: UIViewRepresentable {
    @Binding var frame: CGRect?
    @Binding var isReady: Bool

    func makeUIView(context: Context) -> StatusBarView {
        let view = StatusBarView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.onChange = { frame = $0; isReady = true }
        return view
    }

    func updateUIView(_ view: StatusBarView, context: Context) {
        view.onChange = { frame = $0; isReady = true }
        view.report()
    }

    final class StatusBarView: UIView {
        var onChange: ((CGRect?) -> Void)?
        private var lastFrame: CGRect?
        private var hasReported = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            report()
        }

        func report() {
            guard window != nil, !bounds.isEmpty else { return }
            var frame: CGRect?
            if UIDevice.current.userInterfaceIdiom == .pad,
               let scene = window?.windowScene, scene.interfaceOrientation.isLandscape,
               let bar = scene.statusBarManager, !bar.isStatusBarHidden {
                let local = scene.coordinateSpace.convert(bar.statusBarFrame, to: self)
                if local.intersects(bounds) {
                    frame = local
                }
            }
            guard !hasReported || frame != lastFrame else { return }
            hasReported = true
            lastFrame = frame
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.onChange?(self.lastFrame)
            }
        }
    }
}
#endif
