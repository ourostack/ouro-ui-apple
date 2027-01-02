import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// A sheet or a dialog while it is open, so Escape closes the one on top (#822). SwiftUI gives Escape to one of the open
/// surfaces' shortcuts, and that can be one underneath: whichever hears it calls ``escape()``, which closes the surface
/// drawn over the others in the same window, and of those in one layer the one opened last.
@MainActor final class OuroOpenSurface {
    #if canImport(UIKit)
    typealias PlatformView = UIView
    typealias PlatformWindow = UIWindow
    #elseif os(macOS)
    typealias PlatformView = NSView
    typealias PlatformWindow = NSWindow
    #endif

    private static let all = NSHashTable<OuroOpenSurface>.weakObjects()
    private static var opened = 0

    fileprivate weak var view: PlatformView?
    private var order: Int?
    /// Drawn over the whole page, dialogs included, as an open reaction ring is.
    var overPage = false
    /// Closes this surface for a person. Set each time the surface is drawn, so it runs what the app gave last.
    var close: () -> Void = {}
    /// Takes the keyboard's focus and VoiceOver into this surface.
    var enter: () -> Void = {}
    /// The button of an open ring.
    var button: OuroReactionRingButton?
    /// Set until a ring that shuts is drawn shut, so a dialog its press opens still finds it.
    private var ringOrder: Int?

    /// The buttons of the rings that are open, or just shut, in every window: the one on top last.
    static var ringButtons: [OuroReactionRingButton] {
        all.allObjects.filter { $0.ringOrder != nil }.sorted { ($0.ringOrder ?? 0) < ($1.ringOrder ?? 0) }.compactMap(\.button)
    }

    /// Puts it on top, unless it is open already: a view can appear again, as after a full-screen cover, without opening.
    func open() {
        guard order == nil else { return }
        Self.opened += 1
        order = Self.opened
        if overPage { ringOrder = order }
        Self.all.add(self)
    }

    func closed() {
        order = nil
        DispatchQueue.main.async { [self] in if order == nil { ringOrder = nil } }
    }

    /// What still covers the button that opened this surface, now that it shuts in `window`: a surface opened after it, or
    /// one over the whole page.
    func covering(in window: PlatformWindow?) -> OuroOpenSurface? {
        guard let window, let order else { return nil }
        let top = Self.all.allObjects.filter { $0 !== self && $0.order != nil && $0.view?.window === window }
            .max { ($0.layer, $0.order ?? 0) < ($1.layer, $1.order ?? 0) }
        return top.flatMap { ($0.order ?? 0) > order || $0.overPage ? $0 : nil }
    }

    private var layer: Int {
        #if canImport(UIKit)
        // The page, an open ring and each system sheet are the window's own subviews, back to front.
        guard let window = view?.window else { return 0 }
        return window.subviews.firstIndex { view?.isDescendant(of: $0) == true } ?? 0
        #else
        return overPage ? 1 : 0
        #endif
    }

    /// Closes what is on top in this surface's window: this surface, or the one opened over it.
    func escape() {
        // A surface that went with the view around it is in no window.
        let top = view?.window.flatMap { window in
            Self.all.allObjects.filter { $0.order != nil && $0.view?.window === window }.max { ($0.layer, $0.order ?? 0) < ($1.layer, $1.order ?? 0) }
        }
        if let top, top !== self { top.close() } else { close() }
    }

    #if os(macOS)
    /// The field being typed in, and the line in it that holds the insertion point.
    private var typing: (field: NSView, line: CGRect)? {
        guard let window = view?.window, let editor = window.firstResponder as? NSTextView else { return nil }
        let field = editor.delegate as? NSView ?? editor
        return (field, caretLine(in: editor).map { field.convert($0, from: editor) } ?? field.bounds)
    }

    /// The insertion point, from the text's own layout: `firstRect(forCharacterRange:)` is cut to what is in view, so it
    /// says nothing of a line that has to be scrolled to.
    private func caretLine(in editor: NSTextView) -> CGRect? {
        let end = NSMaxRange(editor.selectedRange())
        let origin = editor.textContainerOrigin
        var line: CGRect?
        if let layout = editor.textLayoutManager {
            guard let place = layout.location(layout.documentRange.location, offsetBy: end) else { return nil }
            let caret = NSTextRange(location: place)
            layout.ensureLayout(for: caret)
            layout.enumerateTextSegments(in: caret, type: .selection, options: .upstreamAffinity) { _, rect, _, _ in
                line = rect
                return false
            }
        } else if let layout = editor.layoutManager, let container = editor.textContainer {
            layout.ensureLayout(for: container)
            if end == (editor.string as NSString).length, layout.extraLineFragmentRect.height > 0 {
                line = layout.extraLineFragmentRect
            } else if layout.numberOfGlyphs > 0 {
                let glyph = min(layout.glyphIndexForCharacter(at: end), layout.numberOfGlyphs - 1)
                line = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            }
        }
        guard let line, line.height > 0 else { return nil }
        return line.offsetBy(dx: origin.x, dy: origin.y)
    }

    /// Whether `editor` is where someone is typing in this surface's window.
    func isTyping(in editor: Any?) -> Bool {
        guard let editor = editor as? NSTextView, let window = view?.window else { return false }
        return window.firstResponder === editor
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
