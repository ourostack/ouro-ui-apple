import SwiftUI

#if os(iOS) || os(visionOS)
import UIKit

private struct OuroSheetScrollKey: EnvironmentKey {
    static let defaultValue: OuroSheetScrollHost? = nil
}

extension EnvironmentValues {
    /// The host of a sheet whose whole sheet scrolls: it places the sheet for the keyboard, so a field in it asks the
    /// host and never scrolls it itself.
    var ouroSheetScroll: OuroSheetScrollHost? {
        get { self[OuroSheetScrollKey.self] }
        set { self[OuroSheetScrollKey.self] = newValue }
    }
}
#endif

#if os(iOS)
/// What a field paints, for Ouro Feel to read. A field's accessible frame is its line of text alone, so its box, error
/// and description can be under the keyboard with nothing in the tree to say so (#765). Linking OuroFeel sets
/// `OURO_FEEL_PAINTED` on every launch of a UI test; only then is there an element that says it, and an app a person
/// opens never has it. The frame is in its value, since an app's own `.accessibilityIdentifier` on the field replaces
/// the identifier of everything in it. The element itself is one point: at the field's size, a test couldn't press the
/// field through it.
struct OuroPaintedBounds: UIViewRepresentable {
    static let asked = ProcessInfo.processInfo.environment["OURO_FEEL_PAINTED"] == "1"

    func makeUIView(context: Context) -> PaintedView {
        let view = PaintedView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = true
        return view
    }

    func updateUIView(_ view: PaintedView, context: Context) {}

    final class PaintedView: UIView {
        static var why = ""
        override var accessibilityLabel: String? { get { Self.why } set {} }
        private var painted: CGRect { UIAccessibility.convertToScreenCoordinates(bounds, in: self) }

        override var accessibilityFrame: CGRect {
            get { CGRect(origin: painted.origin, size: CGSize(width: 1, height: 1)) }
            set {}
        }

        override var accessibilityValue: String? {
            get { "ouro.painted.field \(painted.minX) \(painted.minY) \(painted.width) \(painted.height)" }
            set {}
        }
    }
}

/// Where the keyboard last said it would come to rest, in screen coordinates.
@MainActor private final class OuroKeyboardPlace: NSObject {
    static let shared = OuroKeyboardPlace()
    private(set) var frame: CGRect?

    override private init() {
        super.init()
        for name in [UIResponder.keyboardWillChangeFrameNotification, UIResponder.keyboardDidChangeFrameNotification, UIResponder.keyboardDidShowNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(moved), name: name, object: nil)
        }
    }

    @objc private func moved(_ note: Notification) {
        frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
    }

    /// The top of a keyboard that covers the foot of `window`, in its coordinates; nil when none does.
    func top(in window: UIWindow) -> CGFloat? {
        guard let frame else { return nil }
        let keys = window.convert(frame, from: window.screen.coordinateSpace)
        // One that floats, or that has gone below the screen, has nothing to scroll clear of.
        guard keys.height > window.safeAreaInsets.bottom + 1, keys.minY < window.bounds.maxY - 1, keys.maxY >= window.bounds.maxY - 1 else { return nil }
        return keys.minY
    }
}

/// An empty view the size of what the focused field paints, which scrolls the page until all of it is above the
/// keyboard. iOS scrolls only the line of text clear, so the box's lower edge, the error and the description stayed
/// under the keys (#765). It follows as the keyboard arrives or changes, as the field grows and as you type, and stops
/// once you scroll the page yourself, until you type again.
struct OuroKeyboardRoom: UIViewRepresentable {
    let text: String
    let animated: Bool
    @Environment(\.ouroSheetScroll) var sheet

    func makeUIView(context: Context) -> RoomView {
        let view = RoomView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.text = text
        updateUIView(view, context: context)
        return view
    }

    func updateUIView(_ view: RoomView, context: Context) {
        view.animated = animated
        view.sheet = sheet
        guard view.text != text else { return }
        view.text = text
        view.scrolledByPerson = false
        view.follow()
    }

    final class RoomView: UIView {
        var text = ""
        var animated = true
        weak var sheet: OuroSheetScrollHost?
        var scrolledByPerson = false
        private weak var scroll: UIScrollView?
        private var size = CGSize.zero

        override init(frame: CGRect) {
            super.init(frame: frame)
            // First, so that it has heard of a move before this view asks.
            _ = OuroKeyboardPlace.shared
            for name in [UIResponder.keyboardDidShowNotification, UIResponder.keyboardDidChangeFrameNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(keyboardMoved), name: name, object: nil)
            }
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else {
                scroll?.panGestureRecognizer.removeTarget(self, action: #selector(panned))
                scroll = nil
                return
            }
            follow()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.size != size else { return }
            size = bounds.size
            follow()
        }

        @objc private func keyboardMoved() { follow() }

        @objc private func panned() { scrolledByPerson = true }

        /// Now, and once more when the system's own scroll to the line of text has had time to finish.
        func follow() {
            Task { @MainActor [weak self] in
                for wait in [0, 350] {
                    try? await Task.sleep(for: .milliseconds(wait))
                    self?.reveal()
                }
            }
        }

        private func reveal() {
            guard let window else { return }
            let (g1, g2) = (window.keyboardLayoutGuide.layoutFrame, keyboardLayoutGuide.layoutFrame)
            OuroPaintedBounds.PaintedView.why += "[sheet \(sheet != nil) scroll \(scrollingAncestor.map { "\(type(of: $0)) offset \($0.contentOffset.y) size \($0.contentSize.height) inset \($0.adjustedContentInset.bottom)" } ?? "none") person \(scrolledByPerson) note \(OuroKeyboardPlace.shared.frame.map { "\($0)" } ?? "none") windowGuide \(g1) ownGuide \(convert(g2, to: nil)) field \(convert(bounds, to: nil))]"
            if let sheet {
                if sheet.follows { sheet.keepFocusedFieldInView(animated: animated) }
                return
            }
            guard let found = scrollingAncestor else { return }
            if found !== scroll {
                scroll?.panGestureRecognizer.removeTarget(self, action: #selector(panned))
                found.panGestureRecognizer.addTarget(self, action: #selector(panned))
                scroll = found
            }
            guard !scrolledByPerson, !found.isTracking, !found.isDragging,
                  let keys = OuroKeyboardPlace.shared.top(in: window) else { return }
            let field = convert(bounds, to: nil), page = found.convert(found.bounds, to: nil)
            let inset = found.adjustedContentInset
            let shownEnd = min(keys - Self.gap, page.maxY - inset.bottom)
            // A field taller than the room keeps its top, the label and the box, in view.
            let under = min(field.maxY - shownEnd, field.minY - (page.minY + inset.top))
            let end = found.contentSize.height + inset.bottom - found.bounds.height
            let y = min(found.contentOffset.y + under, end)
            guard y > found.contentOffset.y + 0.5 else { return }
            found.setContentOffset(CGPoint(x: found.contentOffset.x, y: y), animated: animated)
        }

        /// The room left between the field and the keyboard, in points.
        private static let gap: CGFloat = 8

        /// The nearest scroll view above that can be scrolled up and down.
        private var scrollingAncestor: UIScrollView? {
            var view = superview
            while let v = view {
                if let scroll = v as? UIScrollView, !(v is UITextView), scroll.isScrollEnabled,
                   scroll.contentSize.height + scroll.adjustedContentInset.top + scroll.adjustedContentInset.bottom > scroll.bounds.height + 0.5 {
                    return scroll
                }
                view = v.superview
            }
            return nil
        }
    }
}
#endif
