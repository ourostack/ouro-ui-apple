import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Puts VoiceOver, or Switch Control, back on the control that opened a sheet or a dialog once it has closed, however
/// it closed: core's `focus.returns`. Left alone, iOS moves VoiceOver to the top of the screen when the element it was
/// on goes away with the surface: on an iOS 27.2 simulator, after Done closed a dialog it was on the gallery's version
/// line, and after Close closed a sheet on the gallery's first control, never the button that opened either.
///
/// The presenter calls ``remember()`` as the surface opens, while focus is still on what opened it, and ``restore()``
/// once the surface has gone. On the Mac it does nothing yet: Tab doesn't reach every control there (ouro-ui-apple#305).
@MainActor final class OuroFocusReturn {
    #if canImport(UIKit)
    private var opener: NSObject?
    private var label: String?
    private var frame: CGRect = .null
    private weak var window: UIWindow?
    #endif

    /// Remembers the element VoiceOver is on, or else the one Switch Control is on, with its name, where it is and its
    /// window. Without either running, there is nothing to remember.
    func remember() {
        #if canImport(UIKit)
        let focused = UIAccessibility.focusedElement(using: .notificationVoiceOver)
            ?? UIAccessibility.focusedElement(using: .notificationSwitchControl)
        opener = focused as? NSObject
        label = opener?.accessibilityLabel
        frame = opener?.accessibilityFrame ?? .null
        window = opener.flatMap(Self.window(of:))
        #endif
    }

    /// Moves VoiceOver and Switch Control back to what ``remember()`` found, and forgets it.
    func restore() {
        #if canImport(UIKit)
        guard let opener else { return }
        self.opener = nil
        let target = window.flatMap { Self.element(in: $0, for: opener, label: label, frame: frame) } ?? opener
        UIAccessibility.post(notification: .layoutChanged, argument: target)
        #endif
    }

    #if canImport(UIKit)
    /// The element in `window` to give focus back to: the opener, while the window's tree still holds it; else the
    /// element with the opener's name nearest where it was (SwiftUI can rebuild an element when the screen around it
    /// changes, as when a confirmed action adds a line beside its button); else the element nearest where it was, which
    /// took its place (the next row, when the action took the opener's row away). Nil when the window holds none.
    static func element(in window: UIWindow, for opener: NSObject, label: String?, frame: CGRect) -> NSObject? {
        var elements: [NSObject] = []
        collect(window, depth: 0, into: &elements)
        if elements.contains(where: { $0 === opener }) { return opener }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        func distance(_ element: NSObject) -> CGFloat {
            let f = element.accessibilityFrame
            return hypot(f.midX - center.x, f.midY - center.y)
        }
        let named = elements.filter { label != nil && $0.accessibilityLabel == label }
        return (named.isEmpty ? elements : named).min { distance($0) < distance($1) }
    }

    /// The elements VoiceOver can move to under `object`, in its order: an element's own children are left out, as
    /// VoiceOver never moves inside one, and so is anything hidden from it.
    private static func collect(_ object: NSObject, depth: Int, into elements: inout [NSObject]) {
        guard depth < 80, !object.accessibilityElementsHidden else { return }
        if let view = object as? UIView, view.isHidden || view.alpha < 0.01 { return }
        if object.isAccessibilityElement { return elements.append(object) }
        if let children = object.accessibilityElements as? [NSObject] {
            for child in children { collect(child, depth: depth + 1, into: &elements) }
        } else if !(object is UIView) || (object as? UIView)?.subviews.isEmpty == true,
                  case let count = object.accessibilityElementCount(), count > 0, count != NSNotFound {
            // A container that lists its children only by count and index.
            for i in 0..<count {
                if let child = object.accessibilityElement(at: i) as? NSObject { collect(child, depth: depth + 1, into: &elements) }
            }
        } else if let view = object as? UIView {
            for sub in view.subviews { collect(sub, depth: depth + 1, into: &elements) }
        }
    }

    /// The window `element` is drawn in, found through its accessibility containers. `accessibilityContainer` is on every
    /// element at run time, but Swift sees it only on some classes, so it is asked for by selector.
    private static func window(of element: NSObject) -> UIWindow? {
        var current: Any? = element
        let getter = NSSelectorFromString("accessibilityContainer")
        for _ in 0..<40 {
            if let view = current as? UIView { return view.window }
            guard let object = current as? NSObject, object.responds(to: getter) else { return nil }
            current = object.perform(getter)?.takeUnretainedValue()
        }
        return nil
    }
    #endif
}

/// Whether a dialog presented inside a view is open. A sheet or a dialog around it reads this to leave Escape to the
/// dialog on top: Escape closes the innermost surface, never the one under it.
struct OuroDialogOpenKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}
