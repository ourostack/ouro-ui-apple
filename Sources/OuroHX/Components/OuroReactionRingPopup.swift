import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif os(macOS)
import AppKit
#endif

#if canImport(UIKit)
/// Takes the keyboard back from anything behind an open ring: a field a hardware keyboard would type in, or a control Space
/// would press. A sheet over the ring keeps its own.
@MainActor private final class OuroReactionRingGuard: NSObject {
    private weak var ring: UIView?
    private let enter: () -> Void

    init(ring: UIView, enter: @escaping () -> Void) {
        self.ring = ring
        self.enter = enter
        super.init()
        for name in [UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(began), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(moved), name: UIFocusSystem.didUpdateNotification, object: nil)
        DispatchQueue.main.async { [weak self] in self?.ring?.window?.endEditing(true) }
    }

    private func isBehind(_ view: UIView) -> Bool {
        guard let ring, let window = ring.window, view.window === window,
              let its = window.subviews.firstIndex(where: { view.isDescendant(of: $0) }),
              let own = window.subviews.firstIndex(of: ring) else { return false }
        return its < own
    }

    @objc private func began(_ note: Notification) {
        guard let field = note.object as? UIView, isBehind(field) else { return }
        DispatchQueue.main.async { [enter] in
            field.endEditing(true)
            enter()
        }
    }

    @objc private func moved(_ note: Notification) {
        guard let ring, var item: any UIFocusEnvironment = UIFocusSystem.focusSystem(for: ring)?.focusedItem else { return }
        // SwiftUI's controls aren't views, so find the view around the one that has focus.
        while !(item is UIView), let parent = item.parentFocusEnvironment { item = parent }
        guard let view = item as? UIView, isBehind(view) else { return }
        enter()
    }
}
#elseif os(macOS)
/// Where the keyboard's focus rests until a reaction takes it, and all along when a Mac's keyboard navigation is off. While
/// its ring is on top it takes focus back from anything on the page behind, so no key reaches it.
private final class OuroReactionRingRest: NSView {
    weak var ring: NSView?
    var enter: () -> Void = {}
    var escape: () -> Void = {}
    private var watching: NSKeyValueObservation?

    /// Whether no other ring is open over this one.
    var isOnTop: Bool { superview?.subviews.last { $0 is OuroReactionRingRest } === self }

    override var acceptsFirstResponder: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 48: enter()
        case 53: escape()
        default: break
        }
    }

    func hold() {
        takeBack()
        watching = window?.observe(\.firstResponder) { [weak self] _, _ in
            DispatchQueue.main.async { [weak self] in self?.takeBack() }
        }
    }

    func letGo() {
        watching = nil
        removeFromSuperview()
    }

    private func takeBack() {
        guard let window, let ring, isOnTop, window.firstResponder !== self else { return }
        if (window.firstResponder as? NSView)?.isDescendant(of: ring) == true { return }
        window.makeFirstResponder(self)
        // Back to the reaction the person was on, when the Mac's keyboard goes to buttons at all.
        enter()
    }
}
#endif

/// Where a ring's button is, so focus can go back to it when a dialog that opened from the ring shuts: to that button, to
/// the one that took its place when the ring was made again elsewhere, or else to a control near where it was.
@MainActor final class OuroReactionRingButton {
    private static let all = NSHashTable<OuroReactionRingButton>.weakObjects()

    /// Puts the keyboard's focus and VoiceOver on the button, or in its ring when that is open.
    var focus: () -> Void = {}
    private(set) weak var window: OuroOpenSurface.PlatformWindow?
    private weak var anchor: OuroOpenSurface.PlatformView?
    private var label = ""
    private var enabled = true
    /// On the screen for UIKit, in the window for AppKit.
    private var frame = CGRect.zero

    private var isShown: Bool { anchor?.window != nil }

    func note(_ anchor: OuroOpenSurface.PlatformView, label: String, enabled: Bool) {
        (self.anchor, self.label, self.enabled) = (anchor, label, enabled)
        guard let window = anchor.window else { return }
        self.window = window
        #if canImport(UIKit)
        frame = UIAccessibility.convertToScreenCoordinates(anchor.bounds, in: anchor)
        #else
        frame = anchor.convert(anchor.bounds, to: nil)
        #endif
        Self.all.add(self)
    }

    /// Lets go of the ring's view, which `focus` holds.
    func gone() {
        anchor = nil
        focus = {}
    }

    func takeBack() {
        #if canImport(UIKit)
        // An app that has put the person in a field keeps them there.
        if let window, Self.isEditing(in: window) { return }
        #endif
        func distance(_ other: OuroReactionRingButton) -> CGFloat { hypot(other.frame.midX - frame.midX, other.frame.midY - frame.midY) }
        let target = isShown ? self : Self.all.allObjects
            .filter { $0.isShown && $0.window === window && $0.label == label }
            .min { distance($0) < distance($1) }
        if let target, target.enabled { target.focus() } else { (target ?? self).advance() }
    }

    #if canImport(UIKit)
    private static func isEditing(in view: UIView) -> Bool {
        (view.isFirstResponder && view is UITextInput) || view.subviews.contains(where: isEditing)
    }

    /// Moves VoiceOver to the control after the button, or the nearest when the button has gone.
    func advance() {
        guard let window else { return }
        OuroFocusReturn.advance(in: window, from: label, frame: frame)
    }
    #else
    /// Moves the keyboard's focus to the control after the button, or after where it was.
    func advance() {
        guard let window, let content = window.contentView else { return }
        let stop: OuroReactionRingAnchor
        if isShown, let anchor = anchor as? OuroReactionRingAnchor {
            stop = anchor
        } else {
            stop = OuroReactionRingAnchor(frame: content.convert(frame, from: nil))
            content.addSubview(stop)
        }
        stop.passingFocus = true
        window.recalculateKeyViewLoop()
        window.makeFirstResponder(stop)
        if stop.nextValidKeyView === content.nextValidKeyView {
            window.selectPreviousKeyView(nil)
        } else {
            window.selectNextKeyView(nil)
        }
        if window.firstResponder === stop { window.makeFirstResponder(nil) }
        stop.passingFocus = false
        if stop !== anchor { stop.removeFromSuperview() }
        window.recalculateKeyViewLoop()
    }
    #endif
}

#if os(macOS)
final class OuroReactionRingAnchor: NSView {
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
#endif

/// The ring and its close button share one window-sized hit surface, so dismissing it never presses the page behind it.
#if canImport(UIKit)
struct OuroReactionRingPopup<Popup: View>: UIViewRepresentable {
    let isPresented: Bool
    let openerEnabled: Bool
    let label: String
    let position: CGRect
    let button: OuroReactionRingButton
    let opened: (OuroOpenSurface.PlatformWindow) -> Void
    /// Focus into the ring, Escape, and shut, for what the popup hears outside SwiftUI.
    let enter: () -> Void
    let escape: () -> Void
    let close: () -> Void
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

    static func dismantleUIView(_ view: Anchor, coordinator: Coordinator) {
        coordinator.remove()
        coordinator.content?.button.gone()
    }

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
        private var guardian: OuroReactionRingGuard?

        func update() {
            if let content, let anchor { content.button.note(anchor, label: content.label, enabled: content.openerEnabled) }
            guard let content, content.isPresented, let anchor, let window = anchor.window else { return remove() }
            let opener = anchor.convert(anchor.bounds, to: window)
            let root = content.popup(opener)
            settle(from: opener)
            if let host {
                host.rootView = root
            } else {
                let host = UIHostingController(rootView: root)
                self.host = host
                host.view.backgroundColor = .clear
                host.view.accessibilityViewIsModal = true
                // No parent: a tab bar or a navigation controller would take a child for a tab or a page of its own.
                host.view.frame = window.bounds
                host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                window.addSubview(host.view)
                guardian = OuroReactionRingGuard(ring: host.view) { [weak self] in self?.content?.enter() }
                content.opened(window)
            }
        }

        /// The button can still be on its way to where this update puts it.
        private func settle(from opener: CGRect) {
            DispatchQueue.main.async { [weak self] in
                guard let self, let anchor, let window = anchor.window, anchor.convert(anchor.bounds, to: window) != opener else { return }
                update()
            }
        }

        func remove() {
            guard let host else { return }
            self.host = nil
            guardian = nil
            host.view.removeFromSuperview()
            // The button is hidden from VoiceOver until SwiftUI has drawn the ring shut.
            if content?.openerEnabled == false { DispatchQueue.main.async { [button = content?.button] in button?.advance() } }
        }
    }
}
#elseif os(macOS)
struct OuroReactionRingPopup<Popup: View>: NSViewRepresentable {
    let isPresented: Bool
    let openerEnabled: Bool
    let label: String
    let position: CGRect
    let button: OuroReactionRingButton
    let opened: (OuroOpenSurface.PlatformWindow) -> Void
    /// Focus into the ring, Escape, and shut, for what the popup hears outside SwiftUI.
    let enter: () -> Void
    let escape: () -> Void
    let close: () -> Void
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

    static func dismantleNSView(_ view: Anchor, coordinator: Coordinator) {
        coordinator.remove()
        coordinator.content?.button.gone()
    }

    typealias Anchor = OuroReactionRingAnchor

    @MainActor final class Coordinator {
        weak var anchor: Anchor?
        var content: OuroReactionRingPopup?
        private var host: NSHostingView<Popup>?
        private var rest: OuroReactionRingRest?
        private var clicks: Any?

        func update() {
            if let content, let anchor { content.button.note(anchor, label: content.label, enabled: content.openerEnabled) }
            guard let content, content.isPresented, let anchor, let parent = anchor.window?.contentView else { return remove() }
            var frame = anchor.convert(anchor.bounds, to: parent)
            if !parent.isFlipped { frame.origin.y = parent.bounds.maxY - frame.maxY }
            let root = content.popup(frame)
            settle(from: anchor.convert(anchor.bounds, to: nil))
            if let host {
                host.rootView = root
            } else {
                let host = NSHostingView(rootView: root)
                self.host = host
                host.sizingOptions = []
                host.frame = parent.bounds
                host.autoresizingMask = [.width, .height]
                host.setAccessibilityModal(true)
                parent.addSubview(host, positioned: .above, relativeTo: nil)
                let rest = OuroReactionRingRest()
                self.rest = rest
                rest.ring = host
                rest.enter = { [weak self] in self?.content?.enter() }
                rest.escape = { [weak self] in self?.content?.escape() }
                rest.focusRingType = .none
                parent.addSubview(rest, positioned: .above, relativeTo: host)
                listen()
                // Once the ring has remembered what had focus.
                DispatchQueue.main.async { [weak self] in
                    guard let self, let rest = self.rest, let window = rest.window else { return }
                    self.content?.opened(window)
                    rest.hold()
                }
            }
        }

        /// The button can still be on its way to where this update puts it.
        private func settle(from opener: CGRect) {
            DispatchQueue.main.async { [weak self] in
                guard let self, let anchor, anchor.window != nil, anchor.convert(anchor.bounds, to: nil) != opener else { return }
                update()
            }
        }

        /// A press on the window's toolbar is outside the ring too, though it isn't in the view the ring covers.
        private func listen() {
            clicks = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                guard let self, let host, rest?.isOnTop == true, let window = host.window, event.window === window,
                      let hit = window.contentView?.superview?.hitTest(event.locationInWindow), !hit.isDescendant(of: host) else { return event }
                let own: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
                if own.contains(where: { window.standardWindowButton($0).map(hit.isDescendant(of:)) == true }) { return event }
                content?.close()
                return nil
            }
        }

        func remove() {
            guard let host else { return }
            self.host = nil
            if let clicks { NSEvent.removeMonitor(clicks) }
            clicks = nil
            rest?.letGo()
            rest = nil
            host.removeFromSuperview()
            if content?.openerEnabled == false { content?.button.advance() }
        }
    }
}
#endif

struct OuroReactionRingPlacement: Equatable {
    let disc: CGRect?
    let panel: CGRect
    /// Where the button is, or the nearest place in view when the page has scrolled or moved it out.
    let opener: CGRect

    /// Everything is kept in what's left of `window` inside `safe`: clear of the status bar, a title bar and the keyboard.
    init(window: CGSize, safe: EdgeInsets = EdgeInsets(), opener: CGRect, disc: CGFloat, gap: CGFloat, count: Int, rightToLeft: Bool) {
        let bounds = CGRect(
            x: safe.leading, y: safe.top,
            width: max(0, window.width - safe.leading - safe.trailing), height: max(0, window.height - safe.top - safe.bottom)
        )
        func clamped(_ value: CGFloat, _ lower: CGFloat, _ upper: CGFloat) -> CGFloat { min(max(lower, value), max(lower, upper)) }
        let opener = CGRect(
            x: clamped(opener.minX, bounds.minX, bounds.maxX - opener.width),
            y: clamped(opener.minY, bounds.minY, bounds.maxY - opener.height),
            width: opener.width, height: opener.height
        )
        self.opener = opener
        let left = opener.minX - bounds.minX - gap, right = bounds.maxX - opener.maxX - gap
        let above = opener.minY - bounds.minY - gap, below = bounds.maxY - opener.maxY - gap
        if count <= 10, disc <= bounds.width, disc <= bounds.height {
            if max(left, right) >= disc {
                let onRight = right > left || (right == left && !rightToLeft)
                self.disc = CGRect(
                    x: onRight ? opener.maxX + gap : opener.minX - gap - disc,
                    y: clamped(opener.midY - disc / 2, bounds.minY, bounds.maxY - disc),
                    width: disc, height: disc
                )
                panel = .zero
                return
            }
            if max(above, below) >= disc {
                self.disc = CGRect(
                    x: clamped(opener.midX - disc / 2, bounds.minX, bounds.maxX - disc),
                    y: below >= above ? opener.maxY + gap : opener.minY - gap - disc,
                    width: disc, height: disc
                )
                panel = .zero
                return
            }
        }
        self.disc = nil
        let width = min(OuroReactionRingMetrics.panelWidth, max(0, bounds.width - 2 * gap))
        let height = min(OuroReactionRingMetrics.panelHeight, max(0, bounds.height - 2 * gap))
        panel = CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height)
    }
}
