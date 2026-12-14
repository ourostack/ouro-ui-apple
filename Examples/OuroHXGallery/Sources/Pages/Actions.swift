import OuroHX
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

final class ActionsGalleryPage: GalleryComponentPage {
    override class var page: String { "actions" }
    override class var title: String { "Actions" }
    override class var aliases: [String] { ["action", "press"] }
    @MainActor override class var content: AnyView { AnyView(ActionsPage()) }
}

/// Core's generated button for one action, the person's door (`Sources/Actions/OuroActions.swift`, core's shopping
/// fixture): a pointer, the keyboard and assistive technology each press it, and every press makes the same call. The
/// page lists each call as `OuroActions.called` heard it, beside the input the handler got, for `ActionPressTests`.
struct ActionsPage: View {
    @State private var record = ActionsRecord.shared
    @Environment(\.ouroColors) private var colors

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Click or tap it, press Command-K, or activate it with VoiceOver. Every press adds the same item, and each call's record says how the press arrived.")
                .font(.body)
                .foregroundStyle(colors.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
            AddShoppingListItemButton(ActionsRecord.input)
                .buttonStyle(.ouro(fullWidth: true))
                // Its shortcut, the keyboard's press. Not Return: on the iPhone simulator (iOS 27.2) XCUITest sent Return,
                // plain and with Command, and no call came, where Command-K made one. On a Mac, Space presses it too once
                // it has keyboard focus.
                .keyboardShortcut("k", modifiers: .command)
                .accessibilityIdentifier(ActionsRecord.button)
            Text("Calls").font(.headline).accessibilityAddTraits(.isHeader)
            if record.calls.isEmpty {
                Text("No calls yet.").foregroundStyle(colors.mutedForeground)
            }
            ForEach(Array(record.calls.enumerated()), id: \.offset) { i, call in
                Text(verbatim: call)
                    .font(.callout.monospaced())
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("actions.call.\(i + 1)")
            }
        }
    }
}

/// The page's handler and record: each call `OuroActions.called` hears, as "<action> <input as JSON>, <door>,
/// <origin>", the input being what the handler got. Launched for `ActionPressTests`, the gallery also activates the
/// button through its own accessibility tree when the test posts ``activate``, as VoiceOver's activate does.
@MainActor @Observable final class ActionsRecord {
    static let shared = ActionsRecord()
    static let input = AddShoppingListItemInput(name: "Oat milk", quantity: 1, unit: "carton")
    /// The button's accessibility identifier.
    static let button = "actions.add"
    /// The Darwin notification that activates the button through the accessibility tree.
    static let activate = "bot.ouro.hx.gallery.actions.activate"

    private(set) var calls: [String] = []
    @ObservationIgnored private var handled: [AddShoppingListItemInput] = []

    private init() {
        AddShoppingListItemAction.perform = { input in
            ActionsRecord.shared.handled.append(input)
            return AddShoppingListItemOutput(id: "item-\(ActionsRecord.shared.handled.count)", name: input.name)
        }
        OuroActions.called = { call, error in ActionsRecord.shared.heard(call, error: error) }
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque(),
                                        actionsActivatePosted, Self.activate as CFString, nil, .deliverImmediately)
    }

    private func heard(_ call: OuroActionCall, error: (any Error)?) {
        let door = switch call.door {
        case .person: "person"
        case .agent: "agent"
        }
        let input = handled.last.flatMap { try? Self.json.encode($0) }.flatMap { String(data: $0, encoding: .utf8) } ?? "?"
        calls.append("\(call.action) \(input), \(door), \(call.origin?.rawValue ?? "no origin")\(error == nil ? "" : ", failed")")
    }

    private static let json: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()

    /// Finds the button in the app's own accessibility tree and activates it there: `accessibilityActivate()` on iOS
    /// and `accessibilityPerformPress()` (AXPress) on macOS, what VoiceOver's activate calls. Records a failure as a call
    /// when it can't, so the test reads why.
    func activateThroughTheAccessibilityTree() async {
        #if os(macOS)
        // SwiftUI on a Mac builds its accessibility nodes only once an assistive client asks (as `OuroDeviceHub` found).
        // In a local run (macOS 27), twenty walks over five seconds found no button until the app set
        // AXEnhancedUserInterface on itself, and then the first walk found it. By selector: the setter is deprecated.
        NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface")
        #endif
        for _ in 0..<20 {
            if let element = Self.roots.lazy.compactMap({ Self.element(Self.button, in: $0) }).first {
                if !Self.activate(element) { calls.append("\(Self.button) refused to activate") }
                return
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        calls.append("no element \(Self.button) in the accessibility tree")
    }

    /// The element whose accessibility identifier is `id`, searching `root`'s accessibility children depth first.
    static func element(_ id: String, in root: NSObject, depth: Int = 0) -> NSObject? {
        if identifier(of: root) == id { return root }
        guard depth < 64 else { return nil }
        for child in children(of: root) {
            if let found = element(id, in: child, depth: depth + 1) { return found }
        }
        return nil
    }

    #if canImport(UIKit)
    static var roots: [NSObject] {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
    }

    static func identifier(of o: NSObject) -> String? {
        (o as? any UIAccessibilityIdentification)?.accessibilityIdentifier ?? answer(o, "accessibilityIdentifier") as? String
    }

    static func children(of o: NSObject) -> [NSObject] {
        var found = (o.accessibilityElements ?? []).compactMap { $0 as? NSObject }
        if found.isEmpty {
            let count = o.accessibilityElementCount()
            if count != NSNotFound, count > 0 { found = (0..<count).compactMap { o.accessibilityElement(at: $0) as? NSObject } }
        }
        if let view = o as? UIView { found += view.subviews }
        if let window = o as? UIWindow, let root = window.rootViewController?.view, !found.contains(root) { found.append(root) }
        return found
    }

    static func activate(_ element: NSObject) -> Bool { element.accessibilityActivate() }
    #else
    static var roots: [NSObject] { NSApp.windows }

    // SwiftUI's nodes on macOS (`SwiftUI.AccessibilityNode`) answer NSAccessibility's methods without declaring the
    // protocol, so `as? any NSAccessibilityProtocol` misses them: ask every object by selector, as AppKit does.
    static func identifier(of o: NSObject) -> String? { answer(o, "accessibilityIdentifier") as? String }

    static func children(of o: NSObject) -> [NSObject] {
        var found = ((answer(o, "accessibilityChildren") as? [Any]) ?? []).compactMap { $0 as? NSObject }
        if let window = o as? NSWindow, let content = window.contentView, !found.contains(content) { found.append(content) }
        return found
    }

    static func activate(_ element: NSObject) -> Bool {
        let press = NSSelectorFromString("accessibilityPerformPress")
        guard element.responds(to: press) else { return false }
        typealias Press = @convention(c) (NSObject, Selector) -> ObjCBool
        return unsafeBitCast(element.method(for: press), to: Press.self)(element, press).boolValue
    }
    #endif

    /// What an object answers to `selector`, when it answers to it at all.
    static func answer(_ o: NSObject, _ selector: String) -> Any? {
        let sel = NSSelectorFromString(selector)
        guard o.responds(to: sel) else { return nil }
        return o.perform(sel)?.takeUnretainedValue()
    }
}

/// ``ActionsRecord/activate`` arrived. Not main-actor code: Darwin notifications may arrive on any thread, so the
/// callback starts a main-actor task.
private let actionsActivatePosted: CFNotificationCallback = { _, _, _, _, _ in
    Task { @MainActor in await ActionsRecord.shared.activateThroughTheAccessibilityTree() }
}
