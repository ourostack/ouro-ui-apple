import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// The word an input method is still putting together in the field with the keyboard, such as Japanese not yet turned into
/// kanji. SwiftUI says nothing of it, and a field whose text the app changes meanwhile loses it.
package struct OuroHalfWord: Sendable {
    package var isThere: @MainActor @Sendable () -> Bool
    /// Ends it as it shows now, and returns all of the field's text, or nil when there was none.
    package var finish: @MainActor @Sendable () -> String?

    package init(isThere: @escaping @MainActor @Sendable () -> Bool, finish: @escaping @MainActor @Sendable () -> String?) {
        self.isThere = isThere
        self.finish = finish
    }

    package static let inTheFieldWithTheKeyboard = OuroHalfWord { input() != nil } finish: {
        guard let input = input() else { return nil }
        input.unmarkText()
        #if canImport(UIKit)
        return input.textRange(from: input.beginningOfDocument, to: input.endOfDocument).flatMap { input.text(in: $0) }
        #else
        // Without this the input method goes on with a word the field no longer has.
        input.inputContext?.discardMarkedText()
        return input.string
        #endif
    }

    #if canImport(UIKit)
    @MainActor private static func input() -> (any UITextInput)? {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        return windows.lazy.compactMap { $0.ouroFirstResponder as? any UITextInput }.first { $0.markedTextRange != nil }
    }
    #else
    @MainActor private static func input() -> NSTextView? {
        let windows = NSApplication.shared.windows, key = windows.filter(\.isKeyWindow)
        return (key.isEmpty ? windows : key).lazy.compactMap { $0.firstResponder as? NSTextView }.first { $0.hasMarkedText() }
    }
    #endif
}
