#if os(macOS)
import AppKit
#endif

/// How a person's press reached a composed button: a pointer (a click or a tap), the keyboard (a key on the focused
/// button, or its shortcut) or assistive technology (an activate through the accessibility API, such as VoiceOver's).
/// Core's `PRESS_ORIGINS` in `src/composed.mts`, in its order, and the generated `OuroPressOrigin`'s cases.
///
/// An origin is a hint for the app's record of the call, not proof that a person acted: a program can post events or
/// drive the accessibility API. Every origin sends the same action and input (``PersonPress``); only the record differs.
public enum A2UIPressOrigin: String, Sendable, CaseIterable {
    case pointer, keyboard
    case assistiveTechnology = "assistive-technology"

    /// The origin of a button's action as it runs: on macOS the keyboard when a key press ran it, else a pointer, read
    /// from `NSApp.currentEvent`, "the last event object that the app retrieved from the event queue" (AppKit). Other
    /// platforms don't say what pressed a SwiftUI button, so there it is a pointer, as in core's generated Swift (a
    /// hardware keyboard's press records pointer: Apple's deviation in `button.spec.json`). A button's accessibility
    /// action records assistive technology itself.
    @MainActor static func ofButtonAction() -> A2UIPressOrigin {
        #if os(macOS)
        return NSApp?.currentEvent?.type == .keyDown ? .keyboard : .pointer
        #else
        return .pointer
        #endif
    }
}
