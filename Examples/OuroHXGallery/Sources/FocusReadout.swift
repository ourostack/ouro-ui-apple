#if os(macOS)
import AppKit
import SwiftUI

/// With `-focusReadout 1`, an unseen element whose value is the name of what the app says has the keyboard, which is what
/// VoiceOver asks. XCUITest's `hasKeyboardFocus` reads each element's own flag instead, which SwiftUI leaves off for some
/// buttons in front of their Tab stop, the Forms page's selects among them, while the app names them as focused.
struct FocusReadout: NSViewRepresentable {
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "focusReadout") }

    func makeNSView(context: Context) -> Reader { Reader() }
    func updateNSView(_ view: Reader, context: Context) {}

    final class Reader: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
        override func accessibilityIdentifier() -> String { "gallery.focused" }
        override func accessibilityValue() -> Any? { MainActor.assumeIsolated { Self.focused } }

        private static var focused: String {
            guard let object = NSApp.accessibilityFocusedUIElement as? NSObject else { return "nothing" }
            for name in ["accessibilityLabel", "accessibilityTitle"] {
                if let words = ask(object, name), !words.isEmpty { return words }
            }
            return "unnamed \(ask(object, "accessibilityRole") ?? "element") \(type(of: object))"
        }

        /// SwiftUI's accessibility nodes answer without declaring the protocol, so they are asked by name.
        private static func ask(_ object: NSObject, _ name: String) -> String? {
            let selector = NSSelectorFromString(name)
            guard object.responds(to: selector) else { return nil }
            return object.perform(selector)?.takeUnretainedValue() as? String
        }
    }
}
#endif
