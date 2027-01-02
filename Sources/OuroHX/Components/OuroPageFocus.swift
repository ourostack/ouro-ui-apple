import SwiftUI

/// Finds how far a page has to scroll for what has the focus, a field or a button, to be in view. SwiftUI doesn't say where
/// that is, so this asks the platform.
@MainActor final class OuroPageFocus {
    fileprivate weak var inside: OuroPlatformView?
    var isInFooter = false

    /// How far down to scroll, or up when it is negative. Nil when nothing in the page has the focus, or it is in view.
    func outOfView() -> CGFloat? {
        guard let (focus, clear) = places() else { return nil }
        if focus.minY < clear.minY - 0.5 || focus.height > clear.height { return Self.moved(focus.minY - clear.minY) }
        return focus.maxY > clear.maxY + 0.5 ? focus.maxY - clear.maxY : nil
    }

    private static func moved(_ by: CGFloat) -> CGFloat? { abs(by) > 0.5 ? by : nil }

    #if os(macOS)
    /// What has the focus, and what of the page is clear of its bar, its footer and the window's edges.
    private func places() -> (focus: CGRect, clear: CGRect)? {
        guard let scroll = inside?.enclosingScrollView, let page = scroll.documentView, let first = scroll.window?.firstResponder as? NSView else { return nil }
        // A field is typed in through the window's own editor.
        let focus = (first as? NSText)?.delegate as? NSView ?? first
        guard focus.isDescendant(of: page) else { return nil }
        var clear = scroll.contentView.bounds
        let covered = scroll.contentInsets
        clear = CGRect(x: clear.minX, y: clear.minY + covered.top, width: clear.width, height: clear.height - covered.top - covered.bottom)
        return (focus.convert(focus.bounds, to: page), clear)
    }
    #else
    private func places() -> (focus: CGRect, clear: CGRect)? {
        var above = inside?.superview
        while let view = above, !(view is UIScrollView) { above = view.superview }
        guard let scroll = above as? UIScrollView, let window = scroll.window else { return nil }
        let clear = scroll.bounds.inset(by: scroll.adjustedContentInset)
        if let item = UIFocusSystem.focusSystem(for: window)?.focusedItem, let space = item.parentFocusEnvironment?.focusItemContainer?.coordinateSpace {
            var parent: (any UIFocusEnvironment)? = item
            while let now = parent, now !== scroll { parent = now.parentFocusEnvironment }
            if parent != nil { return (scroll.convert(item.frame, from: space), clear) }
        }
        return Self.first(in: scroll).map { ($0.convert($0.bounds, to: scroll), clear) }
    }

    private static func first(in view: UIView) -> UIView? {
        view.isFirstResponder ? view : view.subviews.lazy.compactMap { first(in: $0) }.first
    }
    #endif
}

#if os(macOS)
typealias OuroPlatformView = NSView

struct OuroPageFocusMark: NSViewRepresentable {
    let focus: OuroPageFocus
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) { focus.inside = view }
}
#else
typealias OuroPlatformView = UIView

struct OuroPageFocusMark: UIViewRepresentable {
    let focus: OuroPageFocus
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ view: UIView, context: Context) { focus.inside = view }
}
#endif
