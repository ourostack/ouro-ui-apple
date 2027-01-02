import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Puts VoiceOver, or Switch Control, back on the control that opened a sheet or a dialog once it has closed, however
/// it closed: core's `focus.returns`. Left alone, iOS moves VoiceOver to the top of the screen when the element it was
/// on goes away with the surface: on an iOS 27.2 simulator, after Done closed a dialog it was on the gallery's version
/// line, and after Close closed a sheet on the gallery's first control, never the button that opened either.
///
/// The presenter calls ``remember()`` as the surface opens, while focus is still on what opened it, and ``restore()``
/// once the surface has gone. On a Mac it is the keyboard's focus that goes back, for a dialog, to what had it as the dialog opened: the presenter also calls
/// ``enter()`` as the panel appears, and ``edges`` keep Tab inside it. A sheet is its own window there, and AppKit gives
/// each window its own focus.
@MainActor final class OuroFocusReturn {
    #if canImport(UIKit)
    private var opener: NSObject?
    private var label: String?
    private var frame: CGRect = .null
    private weak var window: UIWindow?
    #elseif os(macOS)
    /// What had focus in each window as the dialog opened: which window it opens in is known once its panel is there.
    private let focused = NSMapTable<NSWindow, NSResponder>.weakToWeakObjects()
    private weak var leaving: NSResponder?
    private weak var window: NSWindow?
    /// Where that was in its window.
    private let frames = NSMapTable<NSWindow, NSValue>.weakToStrongObjects()
    private var opener: NSResponder? { window.flatMap(focused.object(forKey:)) }
    /// Where the person was in each text field being edited: its selection, and how long its text was.
    private let places = NSMapTable<NSResponder, Place>.weakToStrongObjects()

    @MainActor private final class Place {
        let selected: [NSValue]
        let length: Int
        init(_ editor: NSTextView) { (selected, length) = (editor.selectedRanges, editor.string.utf16.count) }
    }
    let edges = OuroFocusEdges()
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
        #elseif os(macOS)
        forget()
        for window in NSApp?.windows ?? [] {
            let view = Self.focused(in: window)
            focused.setObject(view, forKey: window)
            if let view = view as? NSView { frames.setObject(NSValue(rect: view.convert(view.bounds, to: nil)), forKey: window) }
            rememberPlace(in: window)
        }
        #endif
    }

    /// Leaves focus alone when its panel goes.
    func forget() {
        #if canImport(UIKit)
        opener = nil
        #elseif os(macOS)
        focused.removeAllObjects()
        frames.removeAllObjects()
        places.removeAllObjects()
        window = nil
        #endif
    }

    /// Takes over what `other` remembers, for a panel that stays open, or opens, where that one goes.
    func take(from other: OuroFocusReturn) {
        #if canImport(UIKit)
        (opener, label, frame, window) = (other.opener, other.label, other.frame, other.window)
        #elseif os(macOS)
        forget()
        for case let window as NSWindow in other.focused.keyEnumerator() {
            focused.setObject(other.focused.object(forKey: window), forKey: window)
        }
        // Apart from those: a window whose opener has gone is no longer in them, and then its place is all there is.
        for case let window as NSWindow in other.frames.keyEnumerator() { frames.setObject(other.frames.object(forKey: window), forKey: window) }
        for case let field as NSResponder in other.places.keyEnumerator() { places.setObject(other.places.object(forKey: field), forKey: field) }
        // The window of a panel that is there already; one that is opening finds its own in `enter()`.
        window = edges.content?.window
        #endif
        other.forget()
    }

    /// Moves VoiceOver and Switch Control back to what ``remember()`` found, and forgets it.
    func restore() {
        #if canImport(UIKit)
        guard let opener else { return }
        self.opener = nil
        let target = window.flatMap { Self.element(in: $0, for: opener, label: label, frame: frame) } ?? opener
        UIAccessibility.post(notification: .layoutChanged, argument: target)
        #elseif os(macOS)
        // Only when focus went with the panel: an app that moved it on purpose keeps it where it put it.
        guard let window, let opener = opener.flatMap({ Self.isThere($0, in: window) ? $0 : nil }) ?? frames.object(forKey: window).flatMap({ Self.control(nearest: $0.rectValue, in: window) }) else { return }
        focused.removeAllObjects()
        frames.removeAllObjects()
        let now = Self.focused(in: window)
        // A view around the opener, such as the window's own, is no control.
        let around = (now as? NSView).map { (opener as? NSView)?.isDescendant(of: $0) == true } ?? false
        guard now === leaving || now === window || now === window.contentView || around || (now as? OuroFocusEdges.Edge)?.edges === edges else { return }
        window.makeFirstResponder(opener)
        // AppKit selects all of a text field's text as it gives it focus, and the next key would replace it (#821).
        if let place = places.object(forKey: opener), let editor = Self.fieldEditor(in: window), editor.delegate === opener {
            let length = editor.string.utf16.count
            editor.selectedRanges = length == place.length ? place.selected : [NSValue(range: NSRange(location: length, length: 0))]
        }
        places.removeAllObjects()
        #endif
    }

    #if os(macOS)
    /// Notes what had focus as the panel starts to close.
    func leave() {
        // One that was only ever under another never had `enter()` find its window.
        window = window ?? edges.content?.window
        leaving = window.flatMap(Self.focused(in:))
    }

    /// Moves the keyboard's focus into the panel, to its first stop, unless something in the panel took it already. Tries
    /// for a second: AppKit can't focus a control the panel is still bringing in.
    func enter() {
        Task { @MainActor in
            for _ in 0..<20 {
                if let first = edges.content, let window = first.window {
                    self.window = window
                    guard !edges.holdControl(besides: opener) else { return }
                    // Keys pressed since the dialog was asked for still went to the field.
                    if let opener, Self.focused(in: window) === opener { rememberPlace(in: window) }
                    window.makeFirstResponder(first)
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    /// What has the keyboard's focus in `window`: for a text field being edited, the field and not the editor AppKit lends it.
    static func focused(in window: NSWindow) -> NSResponder? {
        if let editor = fieldEditor(in: window) { return editor.delegate as? NSResponder }
        return window.firstResponder
    }

    private static func isThere(_ responder: NSResponder, in window: NSWindow) -> Bool { (responder as? NSView).map { $0.window === window } ?? true }

    /// The control nearest `frame`, which took the opener's place when what was confirmed took the opener away.
    private static func control(nearest frame: CGRect, in window: NSWindow) -> NSView? {
        func controls(_ view: NSView) -> [NSView] {
            guard !view.isHidden, !(view is OuroFocusEdges.Edge) else { return [] }
            let inside = view.subviews.flatMap(controls)
            return inside.isEmpty && view !== window.contentView && view.canBecomeKeyView ? [view] : inside
        }
        func distance(_ view: NSView) -> CGFloat {
            let at = view.convert(view.bounds, to: nil)
            return hypot(at.midX - frame.midX, at.midY - frame.midY)
        }
        return window.contentView.map(controls)?.min { distance($0) < distance($1) }
    }

    /// The editor AppKit lends the text field being edited in `window`.
    private static func fieldEditor(in window: NSWindow) -> NSTextView? {
        (window.firstResponder as? NSTextView).flatMap { $0.isFieldEditor ? $0 : nil }
    }

    private func rememberPlace(in window: NSWindow) {
        guard let editor = Self.fieldEditor(in: window), let field = editor.delegate as? NSResponder else { return }
        places.setObject(Place(editor), forKey: field)
    }
    #endif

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

#if os(macOS)
/// Keeps Tab inside a dialog on a Mac. SwiftUI walks a window's controls in the order they lie on screen and takes the
/// panel's and those behind it together, so the panel holds three unseen stops: at its top, just before its content and
/// at its bottom. Tab onto the bottom one goes on to the first control in the panel, and Shift-Tab onto the top one to
/// the last. The one before the content is where focus starts, so it goes to the content and not to the close button above.
@MainActor final class OuroFocusEdges {
    enum Place { case top, content, bottom }

    weak var top: Edge?
    weak var content: Edge?
    weak var bottom: Edge?
    /// How many edges in a row have passed focus on without it reaching a control.
    private var passes = 0
    /// Which way focus was going when one edge handed it to another, for the edge that takes it.
    fileprivate var handedBackward: Bool?

    /// Where the panel is in its window.
    var panel: CGRect? {
        guard let top, let bottom else { return nil }
        return top.convert(top.bounds, to: nil).union(bottom.convert(bottom.bounds, to: nil))
    }

    fileprivate func pass(from edge: Edge, backward: Bool) {
        guard let window = edge.window, window.firstResponder === edge else { return }
        // With no control to land on, as when keyboard navigation is off or the panel is still arriving, focus rests here: a
        // key pressed now must not reach a field behind the dialog. Tab tries again.
        guard passes < 3 else { return passes = 0 }
        if let far = backward ? bottom : top, edge === (backward ? top : bottom) {
            handedBackward = backward
            window.makeFirstResponder(far)
            return
        }
        passes += 1
        // From the edge that has focus: macOS 15 finds no SwiftUI button from a view without it, as `selectKeyView(following:)` asks.
        if backward { window.selectPreviousKeyView(nil) } else { window.selectNextKeyView(nil) }
        if !(window.firstResponder is Edge) { passes = 0 }
    }

    /// Whether focus is on a control in the panel, and not on `opener`, which can lie right behind it.
    func holdControl(besides opener: NSResponder?) -> Bool {
        guard let window = content?.window, let panel, let view = OuroFocusReturn.focused(in: window) as? NSView, view !== opener, !(view is Edge) else { return false }
        return view !== window.contentView && panel.contains(view.convert(view.bounds, to: nil))
    }

    final class Edge: NSView {
        weak var edges: OuroFocusEdges?
        override var acceptsFirstResponder: Bool { true }
        override var canBecomeKeyView: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func isAccessibilityElement() -> Bool { false }

        override func becomeFirstResponder() -> Bool {
            let backward = edges?.handedBackward ?? (window?.keyViewSelectionDirection == .selectingPrevious)
            edges?.handedBackward = nil
            // AppKit is still moving focus here, so pass it on once it has.
            DispatchQueue.main.async { [self] in edges?.pass(from: self, backward: backward) }
            return true
        }

        override func keyDown(with event: NSEvent) {
            // Tab from here, where focus rests, tries the panel again: AppKit would take it to what is behind.
            guard event.keyCode == 48 else { return super.keyDown(with: event) }
            edges?.pass(from: self, backward: event.modifierFlags.contains(.shift))
        }
    }
}

struct OuroFocusEdge: NSViewRepresentable {
    let place: OuroFocusEdges.Place
    let edges: OuroFocusEdges

    func makeNSView(context: Context) -> OuroFocusEdges.Edge {
        let edge = OuroFocusEdges.Edge()
        edge.focusRingType = .none
        edge.edges = edges
        switch place {
        case .top: edges.top = edge
        case .content: edges.content = edge
        case .bottom: edges.bottom = edge
        }
        return edge
    }

    func updateNSView(_ edge: OuroFocusEdges.Edge, context: Context) {}
}

extension EnvironmentValues {
    /// The unseen stops of the dialog around this view.
    @Entry var ouroFocusEdges: OuroFocusEdges?
}
#endif

extension View {
    /// Presses the button this is on with Return while it has focus, as on the web and as core's behaviour cases say. A Mac's
    /// own buttons take only Space.
    func ouroReturnPresses(_ action: @escaping () -> Void) -> some View {
        #if os(macOS)
        onKeyPress(.return, phases: .down) { press in
            guard press.modifiers.isDisjoint(with: [.command, .control, .option, .shift]) else { return .ignored }
            action()
            return .handled
        }
        #else
        self
        #endif
    }

    /// Presses a toggle for assistive technology on a Mac, where a button whose own label is ignored
    /// (`.accessibilityElement(children: .ignore)`) loses the press; iPhone and iPad keep it. With an action of its own it
    /// would read as a button there, so it gives that trait up and stays a checkbox.
    func ouroAssistivePresses(_ action: @escaping () -> Void) -> some View {
        #if os(macOS)
        accessibilityAction(.default, action).accessibilityRemoveTraits(.isButton)
        #else
        self
        #endif
    }
}
