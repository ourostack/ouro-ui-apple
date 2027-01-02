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

    /// How much further down to scroll so that what is kept ends above `bottom`, its top never past `top`; less than 0
    /// when it is above `top`, and 0 when it already shows.
    func hidden(top: CGFloat, bottom: CGFloat) -> CGFloat {
        let kept = kept(in: bottom - top)
        let (past, short) = (kept.upperBound - bottom, kept.lowerBound - top)
        if past > 0 { return max(0, min(past, short)) }
        return min(0, max(past, short))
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

/// Where a scroll view was sent, and when: its offset only gets there as the scroll plays.
private final class OuroScrollGoing {
    let y: CGFloat
    let at = ContinuousClock.now
    init(_ y: CGFloat) { self.y = y }
}

@MainActor private let ouroGoing = NSMapTable<UIScrollView, OuroScrollGoing>.weakToStrongObjects()

extension UIScrollView {
    /// Scrolls there, and remembers it for ``ouroLeft``.
    func ouroScroll(toY y: CGFloat, animated: Bool) {
        ouroGoing.setObject(animated ? OuroScrollGoing(y) : nil, forKey: self)
        setContentOffset(CGPoint(x: contentOffset.x, y: y), animated: animated)
    }

    /// How much further down a scroll begun by ``ouroScroll(toY:animated:)`` still has to go. What is placed while it plays
    /// counts on that, so a sheet and a list in it don't both make room for the same field. UIKit's scroll takes 0.3 s.
    var ouroLeft: CGFloat {
        guard let going = ouroGoing.object(forKey: self), !isTracking, !isDragging,
              ContinuousClock.now - going.at < .milliseconds(330) else { return 0 }
        return going.y - contentOffset.y
    }
}

extension UIView {
    /// How much further up this view goes once the scroll views around it, up to `top`, have come to rest.
    func ouroRise(below top: UIView? = nil) -> CGFloat {
        var rise: CGFloat = 0, view = superview
        while let v = view, v !== top {
            if let scroll = v as? UIScrollView { rise += scroll.ouroLeft }
            view = v.superview
        }
        return rise
    }
}

extension CGRect {
    var ouroHeights: ClosedRange<CGFloat> { minY...max(minY, maxY) }
}

private struct OuroSheetScrollKey: EnvironmentKey {
    static let defaultValue: OuroSheetScrollHost? = nil
}

extension EnvironmentValues {
    /// The host of the sheet this is in. While the whole sheet scrolls it places the sheet for the keyboard, so a field in
    /// it asks the host and never scrolls it itself.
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
/// arrives or changes, as you type and as the words around the box come or grow (an error), and stops once you scroll
/// yourself, until you type again. Text the app puts in the field isn't typing, and moves nothing.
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
            view.resized()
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
        /// Whether the keyboard was up when it last moved.
        private var hadKeys = false
        private var typedAt: ContinuousClock.Instant?
        /// The field as it was when last looked at.
        private var laid: Laid?
        private let watched = NSHashTable<UIScrollView>.weakObjects()
        private weak var input: UIView?
        private var size = CGSize.zero

        private struct Laid {
            var width: CGFloat
            var text: UIContentSizeCategory
            var box: CGFloat
            var around: CGFloat
        }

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
                watch([])
                return
            }
            Self.current = self
            hadKeys = hasKeys
            follow()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.size != size else { return }
            size = bounds.size
            resized()
        }

        /// The field has a new size. The person's typing, words around the box (an error, a longer description), a turn, a
        /// new window size and a new text size are followed; text the app put in it isn't. The box's own height can reach
        /// here a moment after the field's.
        fileprivate func resized() {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(50))
                guard let self else { return }
                let height = self.box.upperBound - self.box.lowerBound, was = laid
                let now = Laid(width: bounds.width, text: traitCollection.preferredContentSizeCategory, box: height, around: bounds.height - height)
                laid = now
                let typed = typedAt.map { ContinuousClock.now - $0 < .seconds(1) } ?? false
                if let was, !typed, abs(now.width - was.width) <= 0.5, now.text == was.text, abs(now.around - was.around) <= 0.5 { return }
                follow()
            }
        }

        /// Whether a keyboard is up, and not only the bar of shortcuts an iPad has with keys of its own.
        private var hasKeys: Bool {
            guard let window, let top = OuroKeyboardPlace.shared.top(in: window) else { return false }
            return window.bounds.maxY - top > OuroSheetMetrics.keyboardInset
        }

        /// Its arrival shows the field, whatever was scrolled before.
        @objc private func keyboardMoved() {
            let keys = hasKeys
            if keys, !hadKeys { scrolledByPerson = false }
            hadKeys = keys
            follow()
        }

        @objc private func panned() {
            // An iPad's bar of shortcuts counts too: the field is kept above that as well.
            guard let window, OuroKeyboardPlace.shared.top(in: window) != nil else { return }
            scrolledByPerson = true
            if let sheet, sheet.holds(self) { sheet.onScroll() }
        }

        @objc private func inputChanged(_ note: Notification) {
            guard let changed = note.object as? UIView, holds(changed) else { return }
            edited()
        }

        /// The person typed, pasted, dictated or cleared.
        func edited() {
            scrolledByPerson = false
            typedAt = .now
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

        /// What this field has to show, in the coordinates of `view`: where it is, or where it will be once the scroll
        /// views between them have come to rest.
        func shown(in view: UIView?, atRest: Bool = true) -> OuroFieldShown {
            let up = atRest ? ouroRise(below: view) : 0
            if input?.isFirstResponder != true { input = window?.ouroFirstResponder }
            let field = convert(bounds, to: view).ouroHeights
            let box = convert(CGRect(x: 0, y: self.box.lowerBound, width: bounds.width, height: self.box.upperBound - self.box.lowerBound), to: view).ouroHeights
            let line = input.flatMap { holds($0) ? $0.convert(OuroFieldShown.line(in: $0), to: view).ouroHeights : nil }
            func after(_ heights: ClosedRange<CGFloat>) -> ClosedRange<CGFloat> { (heights.lowerBound - up)...(heights.upperBound - up) }
            return OuroFieldShown(line: after(line ?? box), box: after(box), field: after(field))
        }

        /// The sheet whose own scroll view this field is in. What it hands down also reaches a sheet or cover opened over
        /// it, whose fields it can't move.
        private var host: OuroSheetScrollHost? {
            guard let sheet, let scroll = sheet.scroll, isDescendant(of: scroll) else { return nil }
            return sheet
        }

        private func reveal() {
            guard let window else { return }
            let host = host, steered = host?.steered == true
            let ours = scrollViews(below: steered ? host?.scroll : nil)
            watch(ours + [host?.scroll].compactMap { $0 })
            guard !scrolledByPerson, !watched.allObjects.contains(where: { $0.isTracking || $0.isDragging }) else { return }
            scroll(ours, in: window, lift: steered ? .infinity : 0)
            if steered, let host, host.follows { host.keepFocusedFieldInView(animated: animated, onlyIfHidden: true) }
        }

        /// Before the sheet places itself: the scroll views in it around this field go first, so that the sheet moves only
        /// for what they can't show.
        func revealInside(_ sheet: UIScrollView) {
            guard let window, !scrolledByPerson else { return }
            scroll(scrollViews(below: sheet), in: window, lift: .infinity)
        }

        /// From the nearest out, each counting on where those before it are going (``UIScrollView/ouroLeft``).
        /// One that can show the whole field above the keyboard does. Any other goes only as far as its own edges ask when those
        /// around it can lift it clear: by the sliver of it that shows now, it would cut off the top of the field. `lift` is how far what is around them all goes.
        private func scroll(_ ours: [UIScrollView], in window: UIWindow, lift: CGFloat) {
            guard let keys = OuroKeyboardPlace.shared.top(in: window), let input = window.ouroFirstResponder, holds(input) else { return }
            for (index, found) in ours.enumerated() where !found.isTracking && !found.isDragging {
                let around = ours[(index + 1)...].reduce(lift) { $0 + max(0, Self.end(of: $1) - $1.contentOffset.y - $1.ouroLeft) }
                let room = Self.room(of: found), rise = found.ouroRise(), shown = self.shown(in: nil)
                let from = found.contentOffset.y + found.ouroLeft
                let top = room.lowerBound - rise, foot = min(keys - Self.gap, room.upperBound - rise), alone = shown.hidden(top: top, bottom: foot)
                let isEnough = shown.field.upperBound - shown.field.lowerBound <= foot - top && from + alone <= Self.end(of: found)
                let under = isEnough ? alone : shown.hidden(top: top, bottom: min(keys - Self.gap + around, room.upperBound - rise))
                let y = under > 0 ? max(from, min(from + under, Self.end(of: found))) : min(from, max(from + under, -found.adjustedContentInset.top))
                if abs(y - from) > 0.5 { found.ouroScroll(toY: y, animated: animated) }
            }
        }

        /// The room left between the field and the keyboard, in points.
        private static let gap: CGFloat = 8

        /// Where a scroll view shows its content, in the window.
        private static func room(of scroll: UIScrollView) -> ClosedRange<CGFloat> {
            let page = scroll.convert(scroll.bounds, to: nil), inset = scroll.adjustedContentInset
            return (page.minY + inset.top)...max(page.minY + inset.top, page.maxY - inset.bottom)
        }

        /// The furthest down a scroll view goes.
        private static func end(of scroll: UIScrollView) -> CGFloat {
            scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height
        }

        /// The scroll views around the field that can be scrolled up and down, the nearest first, up to `top`.
        private func scrollViews(below top: UIScrollView?) -> [UIScrollView] {
            var found: [UIScrollView] = [], view = superview
            while let v = view, v !== top {
                if let scroll = v as? UIScrollView, !(v is UITextView), scroll.isScrollEnabled,
                   scroll.contentSize.height + scroll.adjustedContentInset.top + scroll.adjustedContentInset.bottom > scroll.bounds.height + 0.5 {
                    found.append(scroll)
                }
                view = v.superview
            }
            return found
        }

        /// Hears of a scroll by hand in any of these, and in no other.
        private func watch(_ scrolls: [UIScrollView]) {
            for old in watched.allObjects where !scrolls.contains(old) {
                old.panGestureRecognizer.removeTarget(self, action: #selector(panned))
                watched.remove(old)
            }
            for new in scrolls where !watched.contains(new) {
                new.panGestureRecognizer.addTarget(self, action: #selector(panned))
                watched.add(new)
            }
        }

        /// Where the room the field can be shown in starts, in the window, when the keyboard starts at `keys`: an inner
        /// scroll view only comes up as far as those around it still scroll, and shows no more than its own height.
        private func roomTop(keys: CGFloat?) -> CGFloat? {
            let host = host.flatMap { $0.steered ? $0.scroll : nil }
            // The sheet can always bring what is in it to its top.
            var top = host.map { Self.room(of: $0).lowerBound }, lift = host == nil ? 0 : CGFloat.infinity
            for scroll in scrollViews(below: host).reversed() {
                let own = Self.room(of: scroll).lowerBound - lift
                top = max(top ?? own, own)
                if let keys { top = max(top ?? own, keys - (Self.room(of: scroll).upperBound - Self.room(of: scroll).lowerBound)) }
                lift += max(0, Self.end(of: scroll) - scroll.contentOffset.y)
            }
            return top
        }

        /// What ``OuroPaintedMark`` says: the field's frame, where the keyboard starts (`-` with none over the page's
        /// foot), the line's and the box's top and height, where the room it can be shown in starts, and whether the person
        /// has scrolled since they last typed.
        var painted: String? {
            guard let window else { return nil }
            func onScreen(_ heights: ClosedRange<CGFloat>) -> String {
                let r = window.convert(CGRect(x: 0, y: heights.lowerBound, width: 1, height: heights.upperBound - heights.lowerBound), to: window.screen.coordinateSpace)
                return "\(r.minY) \(r.height)"
            }
            let field = UIAccessibility.convertToScreenCoordinates(bounds, in: self), shown = self.shown(in: nil, atRest: false)
            func onScreen(_ y: CGFloat) -> String { "\(window.convert(CGPoint(x: 0, y: y), to: window.screen.coordinateSpace).y)" }
            let keyboard = OuroKeyboardPlace.shared.top(in: window), keys = keyboard.map { onScreen($0) } ?? "-"
            let scrolled = scrolledByPerson || host?.scrolledByPerson == true ? " scrolled" : ""
            let top = roomTop(keys: keyboard).map { " " + onScreen($0) } ?? ""
            return "ouro.painted.field \(field.minX) \(field.minY) \(field.width) \(field.height) \(keys) \(onScreen(shown.line)) \(onScreen(shown.box))\(top)\(scrolled)"
        }
    }
}
#endif
