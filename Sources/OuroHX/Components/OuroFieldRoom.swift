import SwiftUI

/// What of a field being typed in has to stay in view, as heights on one scale: the line with the caret, the box around
/// it, and all the field draws (label, description, box and error).
struct OuroFieldShown: Equatable {
    var line: ClosedRange<CGFloat>
    var box: ClosedRange<CGFloat>
    var field: ClosedRange<CGFloat>

    /// All of the field where it fits in `room`. Where it doesn't, what you type comes before the words above it, and
    /// the error under it before the label: the most that fits, always with the line you're typing.
    func kept(in room: CGFloat) -> ClosedRange<CGFloat> {
        let box = min(box.lowerBound, line.lowerBound)...max(box.upperBound, line.upperBound)
        let field = min(field.lowerBound, box.lowerBound)...max(field.upperBound, box.upperBound)
        let choices = [field, box.lowerBound...field.upperBound, line.lowerBound...field.upperBound, box, line.lowerBound...box.upperBound]
        return choices.first { $0.upperBound - $0.lowerBound <= room } ?? line
    }

    /// How much further down to scroll so that what is kept ends above `bottom`, its top never past `top`; 0 when it
    /// already does.
    func hidden(top: CGFloat, bottom: CGFloat) -> CGFloat {
        let kept = kept(in: bottom - top)
        return max(0, min(kept.upperBound - bottom, kept.lowerBound - top))
    }
}

#if os(iOS) || os(visionOS)
import UIKit

extension OuroFieldShown {
    /// The line with the caret in a text input, in its own coordinates; all of it when it has no caret to ask about.
    @MainActor static func line(in input: UIView) -> CGRect {
        guard let text = input as? any UITextInput, let end = text.selectedTextRange?.end else { return input.bounds }
        let caret = text.caretRect(for: end)
        guard !caret.isNull, !caret.isInfinite, caret.minY.isFinite, caret.height > 0 else { return input.bounds }
        return caret
    }
}

extension UIView {
    /// This view or the one in it that has the keyboard.
    var ouroFirstResponder: UIView? {
        if isFirstResponder { return self }
        for sub in subviews { if let found = sub.ouroFirstResponder { return found } }
        return nil
    }
}

extension CGRect {
    var ouroHeights: ClosedRange<CGFloat> { minY...max(minY, maxY) }
}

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
/// What the focused field draws, for Ouro Feel to read. A field's accessible frame is its line of text alone, so its box,
/// error and description can be under the keyboard with nothing in the tree to say so (#765). Linking OuroFeel sets
/// `OURO_FEEL_PAINTED` on every launch of a UI test; only then is there an element that says it, and an app a person
/// opens never has it. It is all in its value (`FeelPaintedField` in OuroFeelCore reads it), with where the keyboard
/// starts, as iOS tells only the app that: the keyboard's own element starts 17 points below the edge it is drawn from
/// on iOS 26. The view itself is one point: laid out at the field's size, it took the presses meant for the field.
struct OuroPaintedMark: UIViewRepresentable {
    static let asked = ProcessInfo.processInfo.environment["OURO_FEEL_PAINTED"] == "1"

    func makeUIView(context: Context) -> PaintedView {
        let view = PaintedView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = true
        return view
    }

    func updateUIView(_ view: PaintedView, context: Context) {}

    final class PaintedView: UIView {
        override var accessibilityValue: String? {
            get { OuroKeyboardRoom.RoomView.current?.painted }
            set {}
        }

        override var accessibilityLabel: String? {
            get { "The field being typed in" }
            set {}
        }

        // An app's own identifier on the field goes to everything in it, and its tests look the field up by that.
        override var accessibilityIdentifier: String? {
            get { "ouro.painted" }
            set {}
        }
    }
}

/// Where the keyboard last said it would come to rest, in screen coordinates. A text field starts it as it appears, so
/// that it has heard of a keyboard another field brought up.
@MainActor final class OuroKeyboardPlace: NSObject {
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
        // One that was up before the first Ouro field appeared has told nobody here where it is.
        let keys = frame.map { window.convert($0, from: window.screen.coordinateSpace) } ?? window.keyboardLayoutGuide.layoutFrame
        // One that floats, or that has gone below the screen, has nothing to scroll clear of.
        guard keys.height > window.safeAreaInsets.bottom + 1, keys.minY < window.bounds.maxY - 1, keys.maxY >= window.bounds.maxY - 1 else { return nil }
        return keys.minY
    }
}

/// An empty view the size of all the focused field draws, which scrolls the page until that is above the keyboard
/// (``OuroFieldShown`` says what comes first when it can't all be). iOS scrolls only the line of text clear, so the
/// box's lower edge, the error and the description under it stayed under the keys (#765). It follows as the keyboard
/// arrives or changes, as the field grows and as you type, and stops once you scroll the page yourself, until you type
/// again. Text the app changes isn't typing.
struct OuroKeyboardRoom: UIViewRepresentable {
    /// The box's heights in the field.
    let box: ClosedRange<CGFloat>
    /// How many times the field's own button has cleared it, which UIKit doesn't report as an edit.
    let clears: Int
    let animated: Bool
    @Environment(\.ouroSheetScroll) var sheet

    func makeUIView(context: Context) -> RoomView {
        let view = RoomView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.clears = clears
        updateUIView(view, context: context)
        return view
    }

    func updateUIView(_ view: RoomView, context: Context) {
        view.animated = animated
        view.sheet = sheet
        if view.box != box {
            view.box = box
            view.follow()
        }
        guard view.clears != clears else { return }
        view.clears = clears
        view.edited()
    }

    final class RoomView: UIView {
        /// The one around the field being typed in: only one has the focus.
        private(set) static weak var current: RoomView?
        var box: ClosedRange<CGFloat> = 0...0
        var clears = 0
        var animated = true
        weak var sheet: OuroSheetScrollHost?
        private var scrolledByPerson = false
        private weak var scroll: UIScrollView?
        private weak var input: UIView?
        private var size = CGSize.zero

        override init(frame: CGRect) {
            super.init(frame: frame)
            // First, so that it has heard of a move before this view asks.
            _ = OuroKeyboardPlace.shared
            for name in [UIResponder.keyboardDidShowNotification, UIResponder.keyboardDidChangeFrameNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(keyboardMoved), name: name, object: nil)
            }
            // UIKit posts these for a person's edits (keys, paste, dictation), never for text the app sets.
            for name in [UITextField.textDidChangeNotification, UITextView.textDidChangeNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(inputChanged), name: name, object: nil)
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
            Self.current = self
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

        @objc private func inputChanged(_ note: Notification) {
            guard let changed = note.object as? UIView, holds(changed) else { return }
            edited()
        }

        /// The person typed, pasted, dictated or cleared.
        func edited() {
            scrolledByPerson = false
            if let host { host.edited() }
            follow()
        }

        /// Now, and once more when the system's own scroll to the line of text has had time to finish.
        func follow() {
            Task { @MainActor [weak self] in
                for wait in [0, 350] {
                    try? await Task.sleep(for: .milliseconds(wait))
                    self?.reveal()
                }
            }
        }

        private func holds(_ view: UIView) -> Bool {
            guard view.window === window, window != nil else { return false }
            return bounds.contains(view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: self))
        }

        /// What this field has to show, in the coordinates of `view`.
        func shown(in view: UIView?) -> OuroFieldShown {
            if input?.isFirstResponder != true { input = window?.ouroFirstResponder }
            let field = convert(bounds, to: view).ouroHeights
            let box = convert(CGRect(x: 0, y: self.box.lowerBound, width: bounds.width, height: self.box.upperBound - self.box.lowerBound), to: view).ouroHeights
            let line = input.flatMap { holds($0) ? $0.convert(OuroFieldShown.line(in: $0), to: view).ouroHeights : nil }
            return OuroFieldShown(line: line ?? box, box: box, field: field)
        }

        /// The sheet whose own scroll view this field is in. What it hands down also reaches a sheet or cover opened over
        /// it, whose fields it can't move.
        private var host: OuroSheetScrollHost? {
            guard let sheet, let scroll = sheet.scroll, isDescendant(of: scroll) else { return nil }
            return sheet
        }

        private func reveal() {
            guard let window else { return }
            let host = host
            if let found = scrollingAncestor {
                // In such a sheet, only a scroll view of the app's own between the two.
                let ours = host?.scroll.map { found !== $0 && found.isDescendant(of: $0) } ?? true
                if ours { reveal(in: found, window) }
            }
            if let host, host.follows { host.keepFocusedFieldInView(animated: animated, onlyIfHidden: true) }
        }

        private func reveal(in found: UIScrollView, _ window: UIWindow) {
            if found !== scroll {
                scroll?.panGestureRecognizer.removeTarget(self, action: #selector(panned))
                found.panGestureRecognizer.addTarget(self, action: #selector(panned))
                scroll = found
            }
            guard !scrolledByPerson, !found.isTracking, !found.isDragging,
                  let keys = OuroKeyboardPlace.shared.top(in: window) else { return }
            let page = found.convert(found.bounds, to: nil), inset = found.adjustedContentInset
            let under = shown(in: nil).hidden(top: page.minY + inset.top, bottom: min(keys - Self.gap, page.maxY - inset.bottom))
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

        /// What ``OuroPaintedMark`` says: the field's frame, where the keyboard starts (`-` with none over the page's
        /// foot), the line's and the box's top and height, and whether the person has scrolled since they last typed.
        var painted: String? {
            guard let window else { return nil }
            func onScreen(_ heights: ClosedRange<CGFloat>) -> String {
                let r = window.convert(CGRect(x: 0, y: heights.lowerBound, width: 1, height: heights.upperBound - heights.lowerBound), to: window.screen.coordinateSpace)
                return "\(r.minY) \(r.height)"
            }
            let field = UIAccessibility.convertToScreenCoordinates(bounds, in: self), shown = shown(in: nil)
            let keys = OuroKeyboardPlace.shared.top(in: window).map { "\(window.convert(CGPoint(x: 0, y: $0), to: window.screen.coordinateSpace).y)" } ?? "-"
            let scrolled = scrolledByPerson || host?.scrolledByPerson == true ? " scrolled" : ""
            return "ouro.painted.field \(field.minX) \(field.minY) \(field.width) \(field.height) \(keys) \(onScreen(shown.line)) \(onScreen(shown.box))\(scrolled)"
        }
    }
}
#endif
