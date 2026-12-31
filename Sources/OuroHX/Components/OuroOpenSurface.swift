import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// A sheet or a dialog while it is open, so Escape closes the one on top (#822). SwiftUI gives Escape to one of the open
/// surfaces' shortcuts, and that can be one underneath: whichever hears it calls ``escape()``, which closes the surface
/// opened last in the same window.
@MainActor final class OuroOpenSurface {
    #if canImport(UIKit)
    typealias PlatformView = UIView
    #elseif os(macOS)
    typealias PlatformView = NSView
    #endif

    private static let all = NSHashTable<OuroOpenSurface>.weakObjects()
    private static var opened = 0

    fileprivate weak var view: PlatformView?
    private var order: Int?
    /// Closes this surface for a person. Set each time the surface is drawn, so it runs what the app gave last.
    var close: () -> Void = {}

    /// Puts it on top, unless it is open already: a view can appear again, as after a full-screen cover, without opening.
    func open() {
        guard order == nil else { return }
        Self.opened += 1
        order = Self.opened
        Self.all.add(self)
    }

    func closed() { order = nil }

    /// Closes what is on top in this surface's window: this surface, or the one opened over it.
    func escape() {
        // A surface that went with the view around it is in no window.
        let top = view?.window.flatMap { window in
            Self.all.allObjects.filter { $0.order != nil && $0.view?.window === window }.max { ($0.order ?? 0) < ($1.order ?? 0) }
        }
        if let top, top !== self { top.close() } else { close() }
    }

    #if os(macOS)
    /// The field being typed in, and the line in it that holds the insertion point.
    private var typing: (field: NSView, line: CGRect)? {
        guard let window = view?.window, let editor = window.firstResponder as? NSTextView else { return nil }
        let field = editor.delegate as? NSView ?? editor
        let caret = editor.firstRect(forCharacterRange: NSRange(location: NSMaxRange(editor.selectedRange()), length: 0), actualRange: nil)
        return (field, caret.height > 0 ? field.convert(window.convertFromScreen(caret), from: nil) : field.bounds)
    }

    /// Whether the line being typed is in view.
    func showsFocusedField() -> Bool {
        typing.map { (field, line) in
            let seen = field.visibleRect
            return seen.height > 0 && seen.minY <= line.midY && line.midY <= seen.maxY
        } ?? false
    }

    /// Scrolls just enough to bring the field being typed in back into view, or the line being typed when the field is
    /// taller than its room.
    func showFocusedField() {
        guard let (field, line) = typing else { return }
        let fits = field.bounds.height + 16 <= field.enclosingScrollView?.contentView.bounds.height ?? .infinity
        field.scrollToVisible((fits ? field.bounds : line).insetBy(dx: 0, dy: -8))
    }
    #endif
}

#if canImport(UIKit)
private struct OuroSurfaceWindow: UIViewRepresentable {
    let surface: OuroOpenSurface

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        surface.view = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { surface.view = view }
}
#elseif os(macOS)
private struct OuroSurfaceWindow: NSViewRepresentable {
    let surface: OuroOpenSurface

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        surface.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { surface.view = view }
}
#endif

extension View {
    /// Finds the window `surface` is open in, from this view inside it.
    func ouroWindow(of surface: OuroOpenSurface) -> some View {
        background { OuroSurfaceWindow(surface: surface).frame(width: 1, height: 1).allowsHitTesting(false).accessibilityHidden(true) }
    }
}
