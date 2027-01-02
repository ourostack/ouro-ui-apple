#if os(macOS)
import AppKit

/// Reads a window as VoiceOver does. SwiftUI on a Mac builds a page's accessibility nodes when the page is read while an assistive
/// client is asking (the gallery's `ActionsRecord`), and that is one setting for the whole app. Nodes already built stay when it goes
/// off. Tests run side by side, so it stays on until the last one reading has ended: a test that switched it off itself left the page
/// of another, which hadn't read it yet, empty (#1064).
@MainActor package enum AssistiveReading {
    private static var readers = 0

    package static func begin() {
        readers += 1
        if readers == 1 { ask(true) }
    }

    package static func end() {
        precondition(readers > 0, "a reading ended that never began")
        readers -= 1
        if readers == 0 { ask(false) }
    }

    /// By selector: the setter is deprecated.
    private static func ask(_ on: Bool) {
        _ = NSApplication.shared.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: on, with: "AXEnhancedUserInterface")
    }
}
#endif
