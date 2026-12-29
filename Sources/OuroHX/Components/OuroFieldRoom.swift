import SwiftUI

/// What a field paints, for Ouro Feel to read. A field's accessible frame is its line of text alone, so its box, error
/// and description can be under the keyboard with nothing in the tree to say so (#765). Linking OuroFeel sets
/// `OURO_FEEL_PAINTED` on every launch of a UI test; only then is there an element the size of what the focused field
/// paints. It has no name or action, and an app a person opens never has it. Its value is its identifier too, since an
/// app's own `.accessibilityIdentifier` on the field replaces the identifier of everything in it.
struct OuroPaintedBounds: View {
    static let identifier = "ouro.painted.field"
    static let asked = ProcessInfo.processInfo.environment["OURO_FEEL_PAINTED"] == "1"

    var body: some View {
        if Self.asked {
            Color.clear
                .accessibilityElement()
                .accessibilityIdentifier(Self.identifier)
                .accessibilityValue(Self.identifier)
        }
    }
}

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
            // Asked for before the keyboard is up too, so the guide is already following it when it arrives.
            let guide = window.keyboardLayoutGuide
            window.layoutIfNeeded()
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
            let keys = guide.layoutFrame
            // With the keyboard away, or undocked, the guide is no taller than the home indicator's room.
            guard !scrolledByPerson, !found.isTracking, !found.isDragging,
                  keys.height > window.safeAreaInsets.bottom + 1 else { return }
            let field = convert(bounds, to: nil), page = found.convert(found.bounds, to: nil)
            let inset = found.adjustedContentInset
            let shownEnd = min(keys.minY - Self.gap, page.maxY - inset.bottom)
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
