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
    /// The rings that were open, or just shut, as this surface opened. What had focus in one goes when it shuts.
    private var rings: [OuroReactionRingButton] = []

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
    /// A ring gives focus back to its own button.
    func remember(forRing: Bool = false) {
        rings = forRing ? [] : OuroOpenSurface.ringButtons
        #if canImport(UIKit)
        let focused = UIAccessibility.focusedElement(using: .notificationVoiceOver)
            ?? UIAccessibility.focusedElement(using: .notificationSwitchControl)
        opener = focused as? NSObject
        label = opener?.accessibilityLabel
        frame = opener?.accessibilityFrame ?? .null
        window = opener.flatMap(Self.window(of:))
        #elseif os(macOS)
        focused.removeAllObjects()
        places.removeAllObjects()
        window = nil
        for window in NSApp?.windows ?? [] {
            focused.setObject(Self.focused(in: window), forKey: window)
            rememberPlace(in: window)
        }
        #endif
    }

    /// Moves VoiceOver and Switch Control back to what ``remember()`` found, and forgets it.
    func restore() {
        let rings = rings
        self.rings = []
        #if canImport(UIKit)
        let opener = self.opener
        self.opener = nil
        // With a keyboard alone nothing was remembered, and the ring still knows its button.
        if let ring = rings.last(where: { window == nil || $0.window === window }), opener.map({ Self.holds($0, in: window) }) != true {
            // SwiftUI is still drawing the page back.
            DispatchQueue.main.async { ring.takeBack() }
            return
        }
        guard let opener else { return }
        let target = window.flatMap { Self.element(in: $0, for: opener, label: label, frame: frame) } ?? opener
        UIAccessibility.post(notification: .layoutChanged, argument: target)
        #elseif os(macOS)
        // Only when focus went with the panel: an app that moved it on purpose keeps it where it put it.
        guard let window else { return }
        let opener = self.opener
        let gone = opener == nil || opener === window || (opener as? NSView).map { $0.window !== window || $0 === window.contentView } == true
        focused.removeAllObjects()
        let now = Self.focused(in: window)
        // A view around the opener, such as the window's own, is no control.
        let around = (now as? NSView).map { (opener as? NSView)?.isDescendant(of: $0) == true } ?? false
        guard now === leaving || now === window || now === window.contentView || around || (now as? OuroFocusEdges.Edge)?.edges === edges else { return }
        if gone, let ring = rings.last(where: { $0.window === window }) {
            // SwiftUI is still drawing the page back.
            DispatchQueue.main.async { ring.takeBack() }
            return
        }
        guard let opener else { return }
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
    func leave() { leaving = window.flatMap(Self.focused(in:)) }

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

    /// A panel that takes the keyboard's focus by itself has opened in `window`.
    func opened(in window: NSWindow) {
        self.window = window
        if let opener, Self.focused(in: window) === opener { rememberPlace(in: window) }
    }

    /// What has the keyboard's focus in `window`: for a text field being edited, the field and not the editor AppKit lends it.
    static func focused(in window: NSWindow) -> NSResponder? {
        if let editor = fieldEditor(in: window) { return editor.delegate as? NSResponder }
        return window.firstResponder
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
    /// A disabled opener cannot take focus: use the next control in reading order, or the preceding one at the end. For
    /// an opener that has gone, use the nearest.
    static func advance(in window: UIWindow, from label: String, frame: CGRect) {
        var elements: [NSObject] = []
        collect(window, depth: 0, into: &elements)
        let named = elements.indices.filter { elements[$0].accessibilityLabel == label }
        func nearer(_ a: Int, _ b: Int) -> Bool {
            let a = elements[a].accessibilityFrame, b = elements[b].accessibilityFrame
            return hypot(a.midX - frame.midX, a.midY - frame.midY) < hypot(b.midX - frame.midX, b.midY - frame.midY)
        }
        func usable(_ element: NSObject) -> Bool {
            let traits = element.accessibilityTraits
            guard !traits.contains(.notEnabled) else { return false }
            let controls: UIAccessibilityTraits = [.button, .link, .adjustable, .searchField, .keyboardKey]
            return !traits.intersection(controls).isEmpty || traits.intersection([.staticText, .image, .header]).isEmpty
        }
        guard let index = named.min(by: nearer) else {
            guard let nearest = elements.indices.filter({ usable(elements[$0]) }).min(by: nearer) else { return }
            return UIAccessibility.post(notification: .layoutChanged, argument: elements[nearest])
        }
        let target = elements.dropFirst(index + 1).first(where: usable)
            ?? elements.prefix(index).reversed().first(where: usable)
        UIAccessibility.post(notification: .layoutChanged, argument: target)
    }

    private static func holds(_ element: NSObject, in window: UIWindow?) -> Bool {
        guard let window else { return false }
        var elements: [NSObject] = []
        collect(window, depth: 0, into: &elements)
        return elements.contains { $0 === element }
    }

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
