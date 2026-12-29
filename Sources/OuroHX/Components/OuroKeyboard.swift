import SwiftUI
#if os(macOS)
import AppKit

/// Whether a person last used a key or the pointer, so a focus ring shows after a key and a click hides it, as web's
/// `:focus-visible` does. A key held with Command or Control is a shortcut, which says nothing about how they move.
@MainActor @Observable final class OuroLastInput {
    static let shared = OuroLastInput()
    private(set) var isKey = false
    private var monitor: Any?

    private init() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]) { event in
            let isKey = event.type == .keyDown
            if isKey, !event.modifierFlags.isDisjoint(with: [.command, .control]) { return event }
            MainActor.assumeIsolated { OuroLastInput.shared.note(isKey: isKey) }
            return event
        }
    }

    func note(isKey: Bool) {
        if self.isKey != isKey { self.isKey = isKey }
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

/// Hides the system's own focus ring on a Mac while the pointer was the last input.
struct OuroSystemRing: ViewModifier {
    @Environment(\.isFocusEffectEnabled) private var isEnabled

    func body(content: Content) -> some View {
        #if os(macOS)
        content.focusEffectDisabled(!isEnabled || !OuroLastInput.shared.isKey)
        #else
        content
        #endif
    }
}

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
