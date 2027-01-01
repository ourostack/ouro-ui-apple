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
    /// Where the person is in the field with the keyboard, and the way back there.
    package var selection: @MainActor @Sendable () -> NSRange? = { nil }
    package var select: @MainActor @Sendable (NSRange) -> Void = { _ in }

    package init(isThere: @escaping @MainActor @Sendable () -> Bool, finish: @escaping @MainActor @Sendable () -> String?) {
        self.isThere = isThere
        self.finish = finish
    }

    package static let inTheFieldWithTheKeyboard: OuroHalfWord = {
        var word = OuroHalfWord { half() != nil } finish: { finished() }
        #if canImport(UIKit)
        word.selection = {
            guard let input = input(), let range = input.selectedTextRange else { return nil }
            return NSRange(location: input.offset(from: input.beginningOfDocument, to: range.start), length: input.offset(from: range.start, to: range.end))
        }
        word.select = { range in
            guard let input = input(), let start = input.position(from: input.beginningOfDocument, offset: range.location),
                  let end = input.position(from: start, offset: range.length) else { return }
            input.selectedTextRange = input.textRange(from: start, to: end)
        }
        #else
        word.selection = { input()?.selectedRange() }
        word.select = { range in
            guard let input = input(), NSMaxRange(range) <= input.string.utf16.count else { return }
            input.setSelectedRange(range)
        }
        #endif
        return word
    }()

    @MainActor private static func finished() -> String? {
        guard let input = half() else { return nil }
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
        return windows.lazy.compactMap { $0.ouroFirstResponder as? any UITextInput }.first
    }
    @MainActor private static func half() -> (any UITextInput)? { input().flatMap { $0.markedTextRange == nil ? nil : $0 } }
    #else
    @MainActor private static func input() -> NSTextView? {
        let windows = NSApplication.shared.windows, key = windows.filter(\.isKeyWindow)
        return (key.isEmpty ? windows : key).lazy.compactMap { $0.firstResponder as? NSTextView }.first
    }
    @MainActor private static func half() -> NSTextView? { input().flatMap { $0.hasMarkedText() ? $0 : nil } }
    #endif
}
