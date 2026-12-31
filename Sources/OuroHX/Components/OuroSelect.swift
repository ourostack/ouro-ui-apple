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
            .modifier(OuroSelectKeys(selection: $selection, options: options))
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

/// Opens a select's menu from the keyboard with a Mac's own pop-up button, so Return, Space and the arrows open it on the chosen
/// option, or the first that can be chosen. SwiftUI's `Menu` ignores Return, and the arrows on macOS 26, and opens with nothing
/// highlighted. Keys sent to it to move the highlight could outlive the menu and open it again, or lose to a quick Return (#873).
private struct OuroSelectKeys<Value: Hashable>: ViewModifier {
    @Binding var selection: Value?
    let options: [OuroSelectOption<Value>]
    @State private var holder = OuroSelectPlace.Holder()
    @State private var picked: Picked?
    @Environment(\.isEnabled) private var isEnabled

    /// One choice made in the menu. Each is its own, so the same option can be chosen again.
    private struct Picked: Equatable {
        let id = UUID()
        let value: Value
    }

    func body(content: Content) -> some View {
        content.background(OuroSelectPlace(holder: holder)).onKeyPress(keys: [.return, .space, .downArrow, .upArrow], phases: .all) { press in
            let plain = press.modifiers.isDisjoint(with: [.command, .control, .option, .shift]), chosen = OuroSelectMetrics.highlighted(selection, options: options)
            // A held key never opens the menu by repeating, and the one that opened it does nothing more until it is let go. SwiftUI's
            // `Menu` would open on a repeated Space, whatever is held with it. Any other repeat is for whoever else wants it.
            if press.phase == .repeat { return holder.opener == press.key || (chosen != nil && (plain || press.key == .space)) ? .handled : .ignored }
            if press.phase == .down || holder.opener == press.key { holder.opener = nil }
            guard press.phase == .down, plain, let chosen, let view = holder.view, view.window != nil else { return .ignored }
            holder.opener = press.key
            open(on: options.indices.filter { !options[$0].disabled }[chosen], over: view)
            return .handled
        }
        // The app may have changed the select while the menu was open, so the choice waits for SwiftUI to take that in and is
        // checked against the select as it is then. One that has gone hears nothing.
        .onChange(of: picked) { _, picked in
            guard let value = picked?.value, isEnabled, value != selection, options.contains(where: { $0.value == value && !$0.disabled }) else { return }
            selection = value
        }
    }

    /// Returns once the menu has closed.
    private func open(on first: Int, over view: NSView) {
        let button = NSPopUpButton(frame: view.bounds, pullsDown: false), heard = OuroSelectPicked()
        button.isTransparent = true
        button.setAccessibilityElement(false)
        button.autoenablesItems = false
        // The option it opens on isn't chosen yet when nothing is, so the checkmark is set here and not by the button.
        (button.cell as? NSPopUpButtonCell)?.altersStateOfSelectedItem = false
        for option in options {
            let item = NSMenuItem(title: option.label, action: nil, keyEquivalent: "")
            item.isEnabled = !option.disabled
            item.state = option.value == selection ? .on : .off
            button.menu?.addItem(item)
        }
        button.selectItem(at: first)
        button.target = heard
        button.action = #selector(OuroSelectPicked.pick)
        view.addSubview(button)
        button.performClick(nil)
        button.removeFromSuperview()
        if let index = heard.index { picked = Picked(value: options[index].value) }
    }
}

/// Hears a choice, which the button's selected item can't tell from Escape when it is the option the menu opened on.
private final class OuroSelectPicked: NSObject {
    var index: Int?
    @MainActor @objc func pick(_ button: NSPopUpButton) { index = button.indexOfSelectedItem }
}

/// The box's view, which the menu opens over.
private struct OuroSelectPlace: NSViewRepresentable {
    final class Holder {
        weak var view: NSView?
        /// The key that last opened the menu, which may still be held.
        var opener: KeyEquivalent?
    }
    let holder: Holder

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        holder.view = view
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}
#endif
