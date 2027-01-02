import Foundation
import SwiftUI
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

    /// Only in the window `place` gives: with two open, the other one's field can have a half-composed word of its own.
    @MainActor package static func inTheField(of place: @escaping @MainActor @Sendable () -> OuroWindowPlace?) -> OuroHalfWord {
        var word = OuroHalfWord { half(place()) != nil } finish: { finished(place()) }
        #if canImport(UIKit)
        word.selection = {
            guard let input = input(place()), let range = input.selectedTextRange else { return nil }
            return NSRange(location: input.offset(from: input.beginningOfDocument, to: range.start), length: input.offset(from: range.start, to: range.end))
        }
        word.select = { range in
            guard let input = input(place()), let start = input.position(from: input.beginningOfDocument, offset: range.location),
                  let end = input.position(from: start, offset: range.length) else { return }
            input.selectedTextRange = input.textRange(from: start, to: end)
        }
        #else
        word.selection = { input(place())?.selectedRange() }
        word.select = { range in
            guard let input = input(place()), NSMaxRange(range) <= input.string.utf16.count else { return }
            input.setSelectedRange(range)
        }
        #endif
        return word
    }

    @MainActor private static func finished(_ place: OuroWindowPlace?) -> String? {
        guard let input = half(place) else { return nil }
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
    @MainActor private static func input(_ place: OuroWindowPlace?) -> (any UITextInput)? { place?.window?.ouroFirstResponder as? any UITextInput }
    @MainActor private static func half(_ place: OuroWindowPlace?) -> (any UITextInput)? { input(place).flatMap { $0.markedTextRange == nil ? nil : $0 } }
    #else
    @MainActor private static func input(_ place: OuroWindowPlace?) -> NSTextView? { place?.window?.firstResponder as? NSTextView }
    @MainActor private static func half(_ place: OuroWindowPlace?) -> NSTextView? { input(place).flatMap { $0.hasMarkedText() ? $0 : nil } }
    #endif
}

/// The window a view is in, or was last in, so a field on its way out is still found.
@MainActor package final class OuroWindowPlace {
    #if canImport(UIKit)
    fileprivate(set) weak var window: UIWindow?
    #else
    fileprivate(set) weak var window: NSWindow?
    #endif

    package init() {}
}

/// Put it behind a view to keep `place` at that view's window. Show it with no opacity: a still picture (`ImageRenderer`) draws a
/// placeholder for any UIKit or AppKit view.
package struct OuroWindowReader {
    let place: OuroWindowPlace

    package init(_ place: OuroWindowPlace) { self.place = place }
}

#if canImport(UIKit)
extension OuroWindowReader: UIViewRepresentable {
    package final class Reader: UIView {
        var place: OuroWindowPlace?
        override package func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { place?.window = window }
        }
    }

    package func makeUIView(context: Context) -> Reader {
        let view = Reader()
        view.isUserInteractionEnabled = false
        return view
    }
    package func updateUIView(_ view: Reader, context: Context) {
        view.place = place
        if let window = view.window { place.window = window }
    }
}
#else
extension OuroWindowReader: NSViewRepresentable {
    package final class Reader: NSView {
        var place: OuroWindowPlace?
        override package func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { place?.window = window }
        }
        override package func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    package func makeNSView(context: Context) -> Reader { Reader() }
    package func updateNSView(_ view: Reader, context: Context) {
        view.place = place
        if let window = view.window { place.window = window }
    }
}
#endif
