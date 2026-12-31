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
    /// Gives focus in the window to the button that opened this surface, or to the next control that can take it.
    var giveBack: (PlatformWindow?) -> Void = { _ in }
    /// Set until a ring that shuts is drawn shut, so a dialog its press opens still finds it.
    private var ringOrder: Int?

    /// The open ring on top, or the one just shut, which has focus while it is there.
    static var ring: OuroOpenSurface? {
        all.allObjects.filter { $0.ringOrder != nil }.max { ($0.ringOrder ?? 0) < ($1.ringOrder ?? 0) }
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
