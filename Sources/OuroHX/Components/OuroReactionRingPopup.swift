import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// The ring and its close button share one window-sized hit surface, so dismissing it never presses the page behind it.
#if canImport(UIKit)
struct OuroReactionRingPopup<Popup: View>: UIViewRepresentable {
    let isPresented: Bool
    let openerEnabled: Bool
    let label: String
    let position: CGRect
    let popup: (CGRect) -> Popup

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> Anchor {
        let view = Anchor()
        view.isUserInteractionEnabled = false
        view.changed = { [weak coordinator = context.coordinator] in coordinator?.update() }
        context.coordinator.anchor = view
        return view
    }

    func updateUIView(_ view: Anchor, context: Context) {
        context.coordinator.content = self
        context.coordinator.update()
    }

    static func dismantleUIView(_ view: Anchor, coordinator: Coordinator) { coordinator.remove() }

    final class Anchor: UIView {
        var changed: (() -> Void)?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            DispatchQueue.main.async { [weak self] in self?.changed?() }
        }
    }

    @MainActor final class Coordinator {
        weak var anchor: Anchor?
        var content: OuroReactionRingPopup?
        private var host: UIHostingController<Popup>?

        func update() {
            guard let content, content.isPresented, let anchor, let window = anchor.window else { return remove() }
            let root = content.popup(anchor.convert(anchor.bounds, to: window))
            if let host {
                host.rootView = root
            } else {
                let host = UIHostingController(rootView: root)
                self.host = host
                host.view.backgroundColor = .clear
                host.view.accessibilityViewIsModal = true
                window.rootViewController?.addChild(host)
                host.view.frame = window.bounds
                host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                window.addSubview(host.view)
                host.didMove(toParent: window.rootViewController)
            }
        }

        func remove() {
            guard let host else { return }
            self.host = nil
            let window = anchor?.window
            let frame = anchor.map { UIAccessibility.convertToScreenCoordinates($0.bounds, in: $0) }
            host.willMove(toParent: nil)
            host.view.removeFromSuperview()
            host.removeFromParent()
            if content?.openerEnabled == false, let window, let frame, let label = content?.label {
                OuroFocusReturn.advance(in: window, from: label, frame: frame)
            }
        }
    }
}
#elseif os(macOS)
struct OuroReactionRingPopup<Popup: View>: NSViewRepresentable {
    let isPresented: Bool
    let openerEnabled: Bool
    let label: String
    let position: CGRect
    let popup: (CGRect) -> Popup

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> Anchor {
        let view = Anchor()
        view.changed = { [weak coordinator = context.coordinator] in coordinator?.update() }
        context.coordinator.anchor = view
        return view
    }

    func updateNSView(_ view: Anchor, context: Context) {
        context.coordinator.content = self
        context.coordinator.update()
    }

    static func dismantleNSView(_ view: Anchor, coordinator: Coordinator) { coordinator.remove() }

    final class Anchor: NSView {
        var changed: (() -> Void)?
        var passingFocus = false
        override var acceptsFirstResponder: Bool { passingFocus }
        override var canBecomeKeyView: Bool { passingFocus }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func isAccessibilityElement() -> Bool { false }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in self?.changed?() }
        }
    }

    @MainActor final class Coordinator {
        weak var anchor: Anchor?
        var content: OuroReactionRingPopup?
        private var host: NSHostingView<Popup>?

        func update() {
            guard let content, content.isPresented, let anchor, let parent = anchor.window?.contentView else { return remove() }
            var frame = anchor.convert(anchor.bounds, to: parent)
            if !parent.isFlipped { frame.origin.y = parent.bounds.maxY - frame.maxY }
            let root = content.popup(frame)
            if let host {
                host.rootView = root
            } else {
                let host = NSHostingView(rootView: root)
                self.host = host
                host.sizingOptions = []
                host.frame = parent.bounds
                host.autoresizingMask = [.width, .height]
                parent.addSubview(host, positioned: .above, relativeTo: nil)
            }
        }

        func remove() {
            guard let host else { return }
            self.host = nil
            host.removeFromSuperview()
            if content?.openerEnabled == false, let anchor, let window = anchor.window {
                anchor.passingFocus = true
                window.recalculateKeyViewLoop()
                window.makeFirstResponder(anchor)
                if anchor.nextValidKeyView === window.contentView?.nextValidKeyView {
                    window.selectPreviousKeyView(nil)
                } else {
                    window.selectNextKeyView(nil)
                }
                if window.firstResponder === anchor { window.makeFirstResponder(nil) }
                anchor.passingFocus = false
                window.recalculateKeyViewLoop()
            }
        }
    }
}
#endif

struct OuroReactionRingPlacement: Equatable {
    let disc: CGRect?
    let panel: CGRect

    init(window: CGSize, opener: CGRect, disc: CGFloat, gap: CGFloat, count: Int, rightToLeft: Bool) {
        let bounds = CGRect(origin: .zero, size: window)
        func clamped(_ value: CGFloat, upper: CGFloat) -> CGFloat { min(max(0, value), max(0, upper)) }
        let left = opener.minX - gap, right = bounds.maxX - opener.maxX - gap
        let above = opener.minY - gap, below = bounds.maxY - opener.maxY - gap
        if count <= 10, disc <= bounds.width, disc <= bounds.height {
            if max(left, right) >= disc {
                let onRight = right > left || (right == left && !rightToLeft)
                self.disc = CGRect(
                    x: onRight ? opener.maxX + gap : opener.minX - gap - disc,
                    y: clamped(opener.midY - disc / 2, upper: window.height - disc),
                    width: disc, height: disc
                )
                panel = .zero
                return
            }
            if max(above, below) >= disc {
                self.disc = CGRect(
                    x: clamped(opener.midX - disc / 2, upper: window.width - disc),
                    y: below >= above ? opener.maxY + gap : opener.minY - gap - disc,
                    width: disc, height: disc
                )
                panel = .zero
                return
            }
        }
        self.disc = nil
        let width = min(OuroReactionRingMetrics.panelWidth, max(0, window.width - 2 * gap))
        let height = min(OuroReactionRingMetrics.panelHeight, max(0, window.height - 2 * gap))
        panel = CGRect(x: (window.width - width) / 2, y: (window.height - height) / 2, width: width, height: height)
    }
}
