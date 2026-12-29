import SwiftUI

/// What a field paints, for Ouro Feel to read. A field's accessible frame is its line of text alone, so its box, error
/// and description can be under the keyboard with nothing in the tree to say so (#765). Linking OuroFeel sets
/// `OURO_FEEL_PAINTED` on every launch of a UI test; only then is there an element the size of what the focused field
/// paints. It has no name or action, and an app a person opens never has it. Its value is its identifier too, since an
/// app's own `.accessibilityIdentifier` on the field replaces the identifier of everything in it.
struct OuroPaintedBounds: View {
    static let identifier = "ouro.painted.field"
    static let asked = ProcessInfo.processInfo.environment["OURO_FEEL_PAINTED"] == "1"

    var body: some View {
        if Self.asked {
            Color.clear
                .accessibilityElement()
                .accessibilityIdentifier(Self.identifier)
                .accessibilityValue(Self.identifier)
        }
    }
}
