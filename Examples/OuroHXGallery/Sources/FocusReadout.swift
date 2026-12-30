#if os(macOS)
import AppKit
import SwiftUI

/// With `-focusReadout 1`, an unseen line of text that names what the app says has the keyboard, which is what VoiceOver
/// asks. XCUITest's `hasKeyboardFocus` reads each element's own flag instead, which SwiftUI leaves off for some buttons
/// in front of their Tab stop, the Forms page's selects among them, while the app names them as focused.
///
/// It asks on a timer, never while XCUITest is reading the page: a view that answered with the focus as it was read
/// came back empty on the Forms page.
struct FocusReadout: View {
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "focusReadout") }

    @State private var words = "not asked yet"
    private let clock = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()

    var body: some View {
        Text(verbatim: words)
            .font(.caption2)
            .foregroundStyle(.clear)
            .fixedSize()
            .allowsHitTesting(false)
            .accessibilityIdentifier("gallery.focused")
            .onReceive(clock) { _ in
                let now = Self.focused
                if now != words { words = now }
            }
    }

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
#endif
