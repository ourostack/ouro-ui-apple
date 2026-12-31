import SwiftUI
#if os(macOS)
import AppKit

/// Whether a person last used a key or the pointer, so a focus ring shows after a key and a click hides it, as web's
/// `:focus-visible` does. A key held with Command or Control is a shortcut, which says nothing about how they move.
@MainActor @Observable final class OuroLastInput {
    static let shared = OuroLastInput()
    private(set) var isKey = false
    @ObservationIgnored private var monitor: Any?
    /// The kit's own click, which opens a select for a key a person pressed.
    var skipsClick = false

    /// Starts listening. A key that arrives before anything listens would leave the first control Tab reaches without its ring.
    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]) { event in
            let isKey = event.type == .keyDown
            if isKey, !event.modifierFlags.isDisjoint(with: [.command, .control]) { return event }
            MainActor.assumeIsolated {
                if isKey, event.keyCode == 48, let content = event.window?.contentView { OuroTabOrder.link(content) }
                let last = OuroLastInput.shared
                if !isKey, last.skipsClick { last.skipsClick = false } else { last.note(isKey: isKey) }
            }
            return event
        }
    }

    func note(isKey: Bool) {
        if self.isKey != isKey { self.isKey = isKey }
    }
}
#endif

#if os(macOS)
/// Tab's order in a window with kit controls: the order the page declares, as on the web. AppKit's own order goes by where each
/// view is, so it takes two columns row by row, and leaves a list for what is under it before the rows scrolled out of sight.
@MainActor enum OuroTabOrder {
    /// Links the window's stops just before a Tab, since a list builds its rows as it scrolls.
    static func link(_ content: NSView) {
        var stops = stops(in: content)
        guard stops.contains(where: { $0 is OuroStopView.Stop }) else { return }
        // A dialog's top stop is drawn over its content, so it comes late; Shift-Tab from the content has to meet it first.
        for case let edge as OuroFocusEdges.Edge in stops {
            guard let edges = edge.edges, edges.top === edge, let first = stops.firstIndex(where: { $0 === edges.content }),
                  let last = stops.firstIndex(of: edge), first < last else { continue }
            stops.insert(stops.remove(at: last), at: first)
        }
        let window = content.window
        probe("TAB from \(name(window?.firstResponder)) order \(stops.map { name($0) })")
        for (stop, next) in zip(stops, stops.dropFirst() + stops.prefix(1)) where stop.nextKeyView !== next { stop.nextKeyView = next }
        for stop in stops where stop is NSControl || stop is NSText { probe("  field \(name(stop)) next \(name(stop.nextKeyView)) valid \(name(stop.nextValidKeyView))") }
        DispatchQueue.main.async { probe("  soon \(name(window?.firstResponder))") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { probe("  later \(name(window?.firstResponder)) scroll \(ProcessInfo.processInfo.systemUptime)") }
    }

    static func probe(_ words: String) {
        let line = Data((words + "\n").utf8)
        let path = "/tmp/ouro-tab-probe.log"
        if let file = FileHandle(forWritingAtPath: path) { file.seekToEndOfFile(); file.write(line); try? file.close() } else { NSLog("OUROTAB %@", words) }
    }

    static func name(_ object: AnyObject?) -> String {
        guard let view = object as? NSView else { return object.map { "\(type(of: $0))" } ?? "nil" }
        var words = "\(type(of: view))"
        if let stop = view as? OuroStopView.Stop, let control = stop.accessibilityFocusedUIElement as? NSObject,
           control.responds(to: NSSelectorFromString("accessibilityLabel")),
           let label = control.perform(NSSelectorFromString("accessibilityLabel"))?.takeUnretainedValue() as? String { words = "Stop[\(label)]" }
        let frame = view.convert(view.bounds, to: nil)
        return "\(words)@\(Int(frame.minX)),\(Int(frame.minY)) \(ObjectIdentifier(view).hashValue % 9973)"
    }

    /// SwiftUI keeps its views in the order they are drawn, which is the order they are declared unless a `zIndex` says otherwise.
    private static func stops(in view: NSView) -> [NSView] {
        if view.isHidden { return [] }
        let own = view.canBecomeKeyView ? [view] : []
        // The parts of a text field aren't stops of their own.
        return view is NSControl || view is NSText ? own : own + view.subviews.flatMap { stops(in: $0) }
    }
}
#endif

/// Whether a control that draws its own ring shows it: on a Mac, while it has focus and a key was the last input; on
/// iPhone and iPad, while it has focus.
@MainActor func ouroShowsRing(focused: Bool) -> Bool {
    #if os(macOS)
    focused && OuroLastInput.shared.isKey
    #else
    focused
    #endif
}

/// Where a control's focus ring goes.
package enum OuroStopRing {
    /// Around the control, at the theme's control corner.
    case control
    /// Around the control, at this corner.
    case around(CGFloat)
    /// Around the control, as a capsule or a circle.
    case round
    /// Just inside the control's edge, for a row whose list would clip a ring around it.
    case inside
    /// The control draws its own.
    case none
}

extension View {
    /// Makes the button this is on a stop for Tab on a Mac, pressed by `keys`. A Mac's own buttons are stops only once a person
    /// turns keyboard navigation on in System Settings, and `focusable()` would let a click take focus from a text field.
    ///
    /// Draw the button with the kit's ``styled(_:)``, put this right after it, before the app's own modifiers, and give it the
    /// button's action. After one of the kit's styles through `buttonStyle`, which brings a stop of its own, it would be a second.
    @ViewBuilder package func ouroKeyStop(_ ring: OuroStopRing = .control, keys: Set<KeyEquivalent> = [.space, .return], _ action: @escaping () -> Void) -> some View {
        #if os(macOS)
        modifier(OuroKeyStop(ring: ring, onKey: { key in
            guard keys.contains(key) else { return false }
            action()
            return true
        }))
        #else
        self
        #endif
    }

    #if os(macOS)
    /// Makes a row of choices one stop for Tab, whose keys the row takes. It draws its own ring from `focused`, and VoiceOver's
    /// focus goes to the choice that is selected.
    /// `isOn` is whether any of the choices can be chosen.
    func ouroChoiceStop(focused: Binding<Bool>, isOn: Bool, onKey: @escaping (KeyEquivalent) -> Bool) -> some View {
        modifier(OuroKeyStop(ring: .none, isRow: true, isOn: isOn, onFocus: { focused.wrappedValue = $0 }, onKey: onKey))
    }
    #endif
}

extension EnvironmentValues {
    /// Whether the control around this view has the keyboard's focus through an ``OuroKeyStop``, which `isFocused` doesn't say.
    @Entry var ouroStopFocused = false
}

#if os(macOS)
/// One stop for Tab, whatever the Mac's keyboard navigation setting: an unseen AppKit view just behind the control, which takes
/// the keys and never a click.
struct OuroKeyStop: ViewModifier {
    let ring: OuroStopRing
    var isRow = false
    var isOn = true
    var onFocus: ((Bool) -> Void)?
    let onKey: (KeyEquivalent) -> Bool
    @State private var focused = false
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .environment(\.ouroStopFocused, focused)
            // Or the control would be a second stop where keyboard navigation is on.
            .focusable(false)
            // With no opacity: a still picture (`ImageRenderer`) draws a placeholder for any AppKit view.
            .background { OuroStopView(isEnabled: isEnabled && isOn, isRow: isRow, onKey: onKey, onFocus: { focused = $0; onFocus?($0) }).opacity(0) }
            .overlay { if ouroShowsRing(focused: focused) { Ring(ring: ring) } }
    }

    struct Ring: View {
        let ring: OuroStopRing
        @Environment(\.ouroTheme) private var theme
        @Environment(\.colorScheme) private var scheme
        @Environment(\.colorSchemeContrast) private var contrast

        var body: some View {
            let color = Color(OuroCheckboxPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast)).ring)
            let width = OuroChoiceMetrics.focusRingWidth, out = OuroChoiceMetrics.focusRingOffset + width / 2
            Group {
                switch ring {
                case .control: around(theme.controlCorner, out: out, color, width)
                case .around(let corner): around(corner, out: out, color, width)
                case .round: around(.infinity, out: out, color, width)
                case .inside: RoundedRectangle(cornerRadius: theme.radius(.md), style: .continuous).strokeBorder(color, lineWidth: width)
                case .none: EmptyView()
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }

        private func around(_ corner: CGFloat, out: CGFloat, _ color: Color, _ width: CGFloat) -> some View {
            let shape = corner.isFinite ? AnyShape(RoundedRectangle(cornerRadius: corner + out, style: .continuous)) : AnyShape(Capsule(style: .continuous))
            return shape.stroke(color, lineWidth: width).padding(-out)
        }
    }
}

struct OuroStopView: NSViewRepresentable {
    let isEnabled: Bool
    let isRow: Bool
    let onKey: (KeyEquivalent) -> Bool
    let onFocus: (Bool) -> Void

    func makeNSView(context: Context) -> Stop {
        OuroLastInput.shared.start()
        let stop = Stop()
        stop.focusRingType = .none
        return stop
    }

    func updateNSView(_ stop: Stop, context: Context) {
        stop.isOn = isEnabled
        stop.isRow = isRow
        stop.onKey = onKey
        stop.onFocus = onFocus
    }

    final class Stop: NSView {
        var isOn = true
        var isRow = false
        var onKey: ((KeyEquivalent) -> Bool)?
        var onFocus: ((Bool) -> Void)?

        override var acceptsFirstResponder: Bool { isOn }
        override var canBecomeKeyView: Bool { isOn && !isHiddenOrHasHiddenAncestor }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func isAccessibilityElement() -> Bool { false }

        override func becomeFirstResponder() -> Bool {
            if window?.keyViewSelectionDirection != .directSelection { scrollToVisible(bounds.insetBy(dx: -8, dy: -8)) }
            tell(true)
            return true
        }

        override func resignFirstResponder() -> Bool {
            tell(false)
            return true
        }

        /// Tells VoiceOver where the keyboard is. A test listens in here.
        static var announce: @MainActor (NSObject) -> Void = { control in
            guard NSWorkspace.shared.isVoiceOverEnabled else { return }
            NSAccessibility.post(element: control, notification: .focusedUIElementChanged)
        }

        private func announceFocus() {
            guard window?.firstResponder === self, let control = control as? NSObject else { return }
            Self.announce(control)
        }

        /// Focus can move while SwiftUI updates its views, when they can't take a change.
        private func tell(_ focused: Bool) {
            // The key that brought the focus here may have come before anything listened for keys.
            let byKey = NSApp.currentEvent.map { $0.type == .keyDown && $0.modifierFlags.isDisjoint(with: [.command, .control]) } ?? false
            DispatchQueue.main.async { [self] in
                if focused, byKey { OuroLastInput.shared.note(isKey: true) }
                onFocus?(focused)
                if focused { announceFocus() }
            }
        }

        override func keyDown(with event: NSEvent) {
            let key: KeyEquivalent? = switch event.keyCode {
            case 49: .space
            case 36, 76: .return
            case 123: .leftArrow
            case 124: .rightArrow
            case 125: .downArrow
            case 126: .upArrow
            case 115: .home
            case 119: .end
            default: nil
            }
            guard isOn, let key, event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]) else { return super.keyDown(with: event) }
            // One press, however long the key is held. An arrow goes on along a row.
            if event.isARepeat, key == .space || key == .return { return }
            OuroLastInput.shared.note(isKey: true)
            guard onKey?(key) == true else { return super.keyDown(with: event) }
            // The row moved its choice, and SwiftUI names the new one as chosen once it has drawn it.
            guard isRow else { return }
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(50))
                self?.announceFocus()
            }
        }

        /// The control in front, so VoiceOver follows the keyboard to it. AppKit asks on the main thread, but doesn't declare it.
        override var accessibilityFocusedUIElement: Any? {
            nonisolated(unsafe) var found: Any?
            MainActor.assumeIsolated { found = control }
            return found
        }

        private var control: Any? {
            guard let window, let content = window.contentView else { return nil }
            let whole = window.convertToScreen(convert(bounds, to: nil))
            if isRow {
                let row = whole.insetBy(dx: -3, dy: -3)
                if let chosen = Self.find(in: content, where: { row.contains(Self.frame(of: $0)) && Self.isSelected($0) }) { return chosen }
                if let first = Self.find(in: content, where: { Self.isControl($0) && Self.says("isAccessibilityEnabled", $0) && row.contains(Self.frame(of: $0)) }) { return first }
            }
            let shown = visibleRect.isEmpty ? bounds : visibleRect, frame = window.convertToScreen(convert(shown, to: nil))
            let hit = content.accessibilityHitTest(NSPoint(x: frame.midX, y: frame.midY))
            // A control in this one, its words, or something over it can lie at its middle, so the control that fills
            // the stop best is the one it stands for.
            if let object = hit as? NSObject, Self.isControl(object), Self.frame(of: object).isAbout(whole) { return hit }
            var best: (control: NSObject, share: CGFloat)?
            _ = Self.find(in: content) { object in
                guard Self.isControl(object) else { return false }
                let share = Self.frame(of: object).share(with: whole)
                if share > (best?.share ?? 0.5) { best = (object, share) }
                return false
            }
            return best?.control ?? hit
        }

        private static func find(in object: NSObject, depth: Int = 0, where matches: (NSObject) -> Bool) -> NSObject? {
            guard depth < 60 else { return nil }
            if matches(object) { return object }
            let children = NSSelectorFromString("accessibilityChildren")
            guard object.responds(to: children), let found = object.perform(children)?.takeUnretainedValue() as? [NSObject] else { return nil }
            for child in found { if let match = find(in: child, depth: depth + 1, where: matches) { return match } }
            return nil
        }

        private static func isControl(_ object: NSObject) -> Bool {
            let selector = NSSelectorFromString("accessibilityRole")
            guard object.responds(to: selector), let role = object.perform(selector)?.takeUnretainedValue() as? String else { return false }
            return ["AXButton", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXSwitch", "AXRadioButton", "AXSlider"].contains(role)
        }

        private static func isSelected(_ object: NSObject) -> Bool { says("isAccessibilitySelected", object) }

        private static func says(_ name: String, _ object: NSObject) -> Bool {
            let selector = NSSelectorFromString(name)
            guard object.responds(to: selector) else { return false }
            return unsafeBitCast(object.method(for: selector), to: (@convention(c) (NSObject, Selector) -> ObjCBool).self)(object, selector).boolValue
        }

        /// SwiftUI's accessibility nodes answer without declaring the protocol, so they are asked by name.
        private static func frame(of object: NSObject) -> CGRect {
            let selector = NSSelectorFromString("accessibilityFrame")
            guard object.responds(to: selector) else { return .null }
            return unsafeBitCast(object.method(for: selector), to: (@convention(c) (NSObject, Selector) -> CGRect).self)(object, selector)
        }
    }
}

extension CGRect {
    /// How much of the two together is in both: 1 for the same rectangle, 0 for two apart.
    fileprivate func share(with other: CGRect) -> CGFloat {
        let both = intersection(other)
        guard !both.isNull, !both.isEmpty else { return 0 }
        let common = both.width * both.height
        return common / (width * height + other.width * other.height - common)
    }

    fileprivate func isAbout(_ other: CGRect) -> Bool {
        abs(minX - other.minX) < 3 && abs(minY - other.minY) < 3 && abs(maxX - other.maxX) < 3 && abs(maxY - other.maxY) < 3
    }
}
#endif

/// The keys that move a choice along a row, as a radio group's do on the web: any arrow to the next or the one before,
/// Home and End to the ends.
enum OuroChoiceKey {
    case next, previous, first, last

    init?(_ key: KeyEquivalent, rightToLeft: Bool) {
        switch key {
        case .downArrow: self = .next
        case .upArrow: self = .previous
        case .rightArrow: self = rightToLeft ? .previous : .next
        case .leftArrow: self = rightToLeft ? .next : .previous
        case .home: self = .first
        case .end: self = .last
        default: return nil
        }
    }

    /// The choice this key moves to from `current`, or nil when no other is enabled. With none chosen, it starts at an end.
    func target(from current: Int?, count: Int, isDisabled: (Int) -> Bool) -> Int? {
        switch self {
        case .first: return OuroTabsMetrics.edge(count: count, last: false, isDisabled: isDisabled)
        case .last: return OuroTabsMetrics.edge(count: count, last: true, isDisabled: isDisabled)
        case .next, .previous:
            guard let current else { return OuroTabsMetrics.edge(count: count, last: self == .previous, isDisabled: isDisabled) }
            return OuroTabsMetrics.neighbor(of: current, count: count, forward: self == .next, isDisabled: isDisabled)
        }
    }
}
