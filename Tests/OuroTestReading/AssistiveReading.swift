#if os(macOS)
import AppKit

/// Reads a window as VoiceOver does. SwiftUI on a Mac keeps accessibility nodes only while an assistive client asks for them, and
/// that is one setting for the whole app (the gallery's `ActionsRecord`). Tests run side by side, so the setting stays on until the
/// last one reading has ended: a test that switched it off itself left the others an empty page (#1064).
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
