public import SwiftUI
#if os(macOS)
import AppKit
#endif

/// One choice in an ``OuroSelect``.
public struct OuroSelectOption<Value: Hashable>: Identifiable {
    public let value: Value
    public let label: String
    public let disabled: Bool
    public var id: Value { value }

    public init(_ label: String, value: Value, disabled: Bool = false) {
        OuroAccessibleName.check(label, as: "OuroSelectOption's label")
        self.value = value
        self.label = label
        self.disabled = disabled
    }
}

/// Metrics every ``OuroSelect`` shares, as data.
public enum OuroSelectMetrics {
    /// What the box says while nothing is chosen and the app gave no placeholder.
    public static let defaultPlaceholder = "Select"
    /// What VoiceOver reads as the value while nothing is chosen.
    public static let emptyValue = "No selection"
    /// The box is a text field's: its height, padding, corner and edge come from ``OuroTextFieldMetrics``.
    public static let minimumHeight = OuroTextFieldMetrics.minimumHeight(.md)

    /// The words the box shows: the chosen option's label, or the placeholder.
    public static func shown<Value: Hashable>(_ selection: Value?, options: [OuroSelectOption<Value>], placeholder: String?) -> String {
        options.first { $0.value == selection }?.label ?? placeholder ?? defaultPlaceholder
    }

    /// What VoiceOver reads as the value: the chosen option's label, or ``emptyValue``.
    public static func value<Value: Hashable>(_ selection: Value?, options: [OuroSelectOption<Value>]) -> String {
        options.first { $0.value == selection }?.label ?? emptyValue
    }

    /// Which option a menu opened by a key starts on, counting only those that can be chosen: the chosen one, or the first.
    /// Nil when none can be chosen.
    static func highlighted<Value: Hashable>(_ selection: Value?, options: [OuroSelectOption<Value>]) -> Int? {
        let open = options.filter { !$0.disabled }
        return open.isEmpty ? nil : open.firstIndex { $0.value == selection } ?? 0
    }
}

/// Ouro HX's select: a labeled list of choices that opens as the system's own menu from a box drawn like
/// ``OuroTextField``'s, web's `Select`.
///
/// ```swift
/// OuroSelect("Course", selection: $course, placeholder: "Choose a course", options: [
///     OuroSelectOption("Starter", value: Course.starter),
///     OuroSelectOption("Main", value: Course.main),
/// ])
/// ```
///
/// The label, description and error are ``OuroField``'s. Choosing plays a selection tick. VoiceOver names the box by
/// its label (with required), reads the chosen option (or "No selection") as its value, then its error and
/// description, as a button that opens a menu. A `Binding<Value>` that is never empty works too; with a
/// `Binding<Value?>`, nothing is chosen until the person chooses. Disable it with `.disabled(_:)`.
public struct OuroSelect<Value: Hashable>: View {
    let label: String
    @Binding var selection: Value?
    let options: [OuroSelectOption<Value>]
    let placeholder: String?
    let description: String?
    let error: String?
    let required: Bool
    let hideLabel: Bool
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    public init(
        _ label: String,
        selection: Binding<Value?>,
        placeholder: String? = nil,
        description: String? = nil,
        error: String? = nil,
        required: Bool = false,
        hideLabel: Bool = false,
        options: [OuroSelectOption<Value>]
    ) {
        OuroAccessibleName.check(label, as: "OuroSelect's label")
        self.label = label
        self._selection = selection
        self.options = options
        self.placeholder = placeholder
        self.description = description
        self.error = error
        self.required = required
        self.hideLabel = hideLabel
    }

    /// A select that always has a choice.
    public init(
        _ label: String,
        selection: Binding<Value>,
        description: String? = nil,
        error: String? = nil,
        required: Bool = false,
        hideLabel: Bool = false,
        options: [OuroSelectOption<Value>]
    ) {
        self.init(
            label,
            selection: Binding<Value?>(get: { selection.wrappedValue }, set: { if let v = $0 { selection.wrappedValue = v } }),
            description: description,
            error: error,
            required: required,
            hideLabel: hideLabel,
            options: options
        )
    }

    private var invalid: Bool { OuroFieldMetrics.isInvalid(error) }

    private func chevron(_ palette: OuroTextFieldPalette) -> some View {
        Image(systemName: "chevron.up.chevron.down")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color(palette.description))
            .accessibilityHidden(true)
    }

    public var body: some View {
        let palette = OuroTextFieldPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        let shape = RoundedRectangle(cornerRadius: theme.radius(OuroTextFieldMetrics.radius), style: .continuous)
        let chosen = options.contains { $0.value == selection }
        VStack(alignment: .leading, spacing: OuroFieldMetrics.spacing) {
            if !hideLabel { OuroFieldLabel(label: label, required: required, palette: palette) }
            if let description, !description.isEmpty {
                Text(description).font(.footnote).foregroundStyle(Color(palette.description))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
            }
            Menu {
                Picker(label, selection: $selection) {
                    ForEach(options) { option in
                        Text(option.label).tag(Optional(option.value)).selectionDisabled(option.disabled)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                HStack(spacing: 8) {
                    Text(OuroSelectMetrics.shown(selection, options: options, placeholder: placeholder))
                        .font(.body)
                        .foregroundStyle(Color(chosen ? palette.text : palette.placeholder))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    #if os(macOS)
                    chevron(palette).hidden()
                    #else
                    chevron(palette)
                    #endif
                }
                .padding(.horizontal, OuroTextFieldMetrics.horizontalPadding)
                .padding(.vertical, 8)
                .frame(minHeight: OuroSelectMetrics.minimumHeight)
                .background(shape.fill(Color(palette.surface)))
                .overlay { shape.strokeBorder(Color(invalid ? palette.invalidEdge : palette.edge), lineWidth: invalid ? OuroTextFieldMetrics.edgeWidth * 2 : OuroTextFieldMetrics.edgeWidth) }
                .contentShape(Rectangle()) // not the outline (#606)
            }
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            #if os(macOS)
            .modifier(OuroSelectKeys(chosen: OuroSelectMetrics.highlighted(selection, options: options)))
            .modifier(OuroSelectPress())
            #endif
            .ouroHaptic(.selected, trigger: selection)
            .accessibilityLabel(Text(OuroFieldMetrics.name(label, required: required)))
            .accessibilityValue(Text(OuroSelectMetrics.value(selection, options: options)))
            .accessibilityHint(OuroFieldMetrics.hint(description: description, error: error).map { Text($0) } ?? Text(""))
            #if os(macOS)
            // A Mac makes a menu's symbol a second menu button to VoiceOver, even when hidden, so it is drawn over the menu.
            .overlay(alignment: .trailing) {
                chevron(palette).padding(.trailing, OuroTextFieldMetrics.horizontalPadding).allowsHitTesting(false)
            }
            #endif
            OuroFieldError(error: error, palette: palette)
        }
        .opacity(isEnabled ? 1 : 0.5)
    }
}

#if os(macOS)
/// Opens a select's menu when assistive technology presses it on a Mac before macOS 27, where a plain-styled `Menu` ignores the
/// press and has no way to open from code: a click on its box does.
private struct OuroSelectPress: ViewModifier {
    @State private var place = Place()

    func body(content: Content) -> some View {
        if #available(macOS 27, *) {
            content
        } else {
            content.background(place).accessibilityAction { place.click() }
        }
    }

    private struct Place: NSViewRepresentable {
        private final class Holder { weak var view: NSView? }
        private let holder = Holder()

        func makeNSView(context: Context) -> NSView {
            let view = NSView()
            holder.view = view
            return view
        }
        func updateNSView(_ view: NSView, context: Context) {}

        /// Scrolls the box into view and clicks it, unless another control lies over it: the click would press that one, so then
        /// nothing happens. It looks for half a second, for a page still scrolling.
        func click(looks: Int = 10) {
            guard looks > 0, let view = holder.view, let window = view.window else { return }
            let middle = CGPoint(x: view.bounds.midX, y: view.bounds.midY), at = view.convert(middle, to: nil)
            guard view.visibleRect.contains(middle), isOnTop(view, at: window.convertPoint(toScreen: at), in: window) else {
                view.scrollToVisible(view.bounds)
                return DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { click(looks: looks - 1) }
            }
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard let event = NSEvent.mouseEvent(
                    with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) else { continue }
                NSApp.postEvent(event, atStart: false)
            }
        }

        /// Whether the menu's button is what lies at `point`, on screen, as the accessibility tree has it. A hit test stops at a scroll
        /// view, so inside one its content is asked, and content that names no control there has nothing over the box.
        private func isOnTop(_ view: NSView, at point: CGPoint, in window: NSWindow) -> Bool {
            let found = window.accessibilityHitTest(point) as? NSObject
            guard let around = found as? NSScrollView, view.isDescendant(of: around) else { return isMenu(found) }
            let inside = view.enclosingScrollView?.documentView?.accessibilityHitTest(point) as? NSObject
            return inside == nil || inside is NSView || isMenu(inside)
        }

        /// SwiftUI's accessibility nodes answer without declaring the protocol, so they are asked by name.
        private func isMenu(_ found: NSObject?) -> Bool {
            guard let found, found.responds(to: NSSelectorFromString("accessibilityRole")), let role = found.value(forKey: "accessibilityRole") as? String else { return false }
            return role == NSAccessibility.Role.menuButton.rawValue || role == NSAccessibility.Role.popUpButton.rawValue
        }
    }
}

/// Opens a select's menu from the keyboard as a Mac's pop-up button does: with Return and the arrows too, and on the chosen option, or the
/// first. SwiftUI's `Menu` ignores Return, and the arrows on macOS 26, opens with nothing highlighted, and has no way to do either from code, so this sends
/// it the keys that do.
struct OuroSelectKeys: ViewModifier {
    /// Where the chosen option is among those that can be chosen, or nil when none can.
    let chosen: Int?

    func body(content: Content) -> some View {
        content.onKeyPress(keys: [.return, .space, .downArrow, .upArrow], phases: .down) { press in
            guard press.modifiers.isDisjoint(with: [.command, .control, .option, .shift]), let chosen, let window = NSApp.currentEvent?.window else { return .ignored }
            // The Space comes back through here and opens the menu.
            if press.key != .space { Self.post(49, " ", to: window); return .handled }
            Self.highlight(chosen, in: window)
            return .ignored
        }
    }

    /// Once a menu opens, moves down to the option, ahead of any key already typed. A menu that doesn't open gets nothing.
    private static func highlight(_ chosen: Int, in window: NSWindow) {
        final class Watch { var token: (any NSObjectProtocol)? }
        nonisolated(unsafe) let watch = Watch()
        let stop = { @Sendable in
            if let token = watch.token { NotificationCenter.default.removeObserver(token) }
            watch.token = nil
        }
        watch.token = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
            stop()
            nonisolated(unsafe) let menu = note.object as? NSMenu
            MainActor.assumeIsolated { if let menu { moveDown(chosen, in: menu, from: window) } }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { stop() }
    }

    /// Sends Down until the menu highlights its first option, then on to the chosen one. macOS 26 drops a key that comes before
    /// the menu is drawn, and can clear the first highlight as it finishes drawing, so this looks again every 30 milliseconds
    /// until a highlight has stayed for half a second, or the menu closes. It counts looks and not time, for a Mac slow to draw.
    /// While nothing is highlighted it holds the keys the person typed: the menu can leave such an Enter unread, and an Enter right
    /// behind the first Down would choose the first option. Any typed after them wait too, so none overtakes another. They go back once
    /// the highlight has stayed and the menu has read every Down, or when the looks run out or the menu closes.
    private static func moveDown(_ chosen: Int, in menu: NSMenu, from window: NSWindow) {
        nonisolated(unsafe) let menu = menu
        var looks = 0, kept = 0
        mover?.invalidate()
        sent = []
        held = []
        let timer = Timer(timeInterval: 0.03, repeats: true) { timer in
            nonisolated(unsafe) let timer = timer
            MainActor.assumeIsolated {
                looks += 1
                guard kept < 16, looks < 50 else {
                    giveBack()
                    return timer.invalidate()
                }
                if menu.highlightedItem != nil {
                    if kept == 0 { for _ in 0..<chosen { post(125, "\u{F701}", to: window, first: true) } }
                    kept += 1
                    if !held.isEmpty, !hold(), kept > 2 { giveBack() }
                } else {
                    kept = 0
                    hold(droppingSent: true)
                    post(125, "\u{F701}", to: window, first: true)
                }
            }
        }
        mover = timer
        RunLoop.main.add(timer, forMode: .eventTracking)
        nonisolated(unsafe) var token: (any NSObjectProtocol)?
        token = NotificationCenter.default.addObserver(forName: NSMenu.didEndTrackingNotification, object: menu, queue: nil) { _ in
            if let token { NotificationCenter.default.removeObserver(token) }
            MainActor.assumeIsolated {
                mover?.invalidate()
                takeBack()
            }
        }
    }

    private static var mover: Timer?
    /// When each key sent to the open menu was made, which tells it from one the person typed.
    private static var sent: [TimeInterval] = []

    private static func isSent(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown || event.type == .keyUp else { return false }
        return sent.contains { abs($0 - event.timestamp) < 1e-6 }
    }

    /// What the person typed and the menu hasn't been given yet, in order.
    private static var held: [NSEvent] = []

    /// Holds the keys the person typed since the last look. Answers whether a Down the select sent still waits to be read.
    @discardableResult static func hold(droppingSent: Bool = false) -> Bool {
        let waiting = takeOut([.keyDown, .keyUp], inMode: .eventTracking)
        held += waiting.persons
        if droppingSent { return false }
        for event in waiting.sent.reversed() { NSApp.postEvent(event, atStart: true) }
        return waiting.sent.contains { $0.type == .keyDown }
    }

    private static func giveBack() {
        for event in held.reversed() { NSApp.postEvent(event, atStart: true) }
        held = []
    }

    /// Takes every waiting event of these types, the person's and the select's own each in the order they came.
    private static func takeOut(_ types: NSEvent.EventTypeMask, inMode mode: RunLoop.Mode) -> (persons: [NSEvent], sent: [NSEvent]) {
        var persons: [NSEvent] = [], own: [NSEvent] = []
        while let event = NSApp.nextEvent(matching: types, until: .distantPast, inMode: mode, dequeue: true) {
            if isSent(event) { own.append(event) } else { persons.append(event) }
        }
        return (persons, own)
    }

    /// Takes back the keys sent to a menu that closed before it read them. The select would open again on one, and whatever has
    /// focus by then would take the others. A closing menu can put them behind what the person did, such as letting go of Enter,
    /// so this looks through every key, click and drag that waits, and puts the person's back in the order they came.
    static func takeBack() {
        held += takeOut([
            .keyDown, .keyUp, .flagsChanged, .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .rightMouseDragged,
            .otherMouseDown, .otherMouseUp, .otherMouseDragged,
        ], inMode: .default).persons
        giveBack()
        sent = []
    }

    static func post(_ code: UInt16, _ characters: String, to window: NSWindow, first: Bool = false) {
        let types: [NSEvent.EventType] = [.keyDown, .keyUp]
        for type in first ? types.reversed() : types {
            guard let event = NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) else { continue }
            if first { sent.append(event.timestamp) }
            NSApp.postEvent(event, atStart: first)
        }
    }
}
#endif
