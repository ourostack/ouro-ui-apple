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
    /// The same, when Escape does it, for a surface that tells its app which of the two it was.
    var closeByEscape: (() -> Void)?

    /// Puts it on top, unless it is open already: a view can appear again, as after a full-screen cover, without opening.
    func open() {
        guard order == nil else { return }
        Self.opened += 1
        order = Self.opened
        #if os(macOS)
        OuroEscapeKey.follow()
        #endif
        Self.all.add(self)
    }

    func closed() { order = nil }

    /// Closes what is on top in this surface's window: this surface, or the one opened over it.
    func escape() {
        // A surface that went with the view around it is in no window.
        let top = view?.window.flatMap { window in
            Self.all.allObjects.filter { $0.order != nil && $0.view?.window === window }.max { ($0.order ?? 0) < ($1.order ?? 0) }
        }
        let closing = top ?? self
        #if os(macOS)
        OuroEscapeKey.answer()
        #endif
        (closing.closeByEscape ?? closing.close)()
    }
}

#if os(macOS)
/// Escape, or Command-period, as the key the app is answering now, however late it gets to it.
@MainActor enum OuroEscapeKey {
    /// AppKit keeps the last event as the current one, so an old Escape would answer for code that runs later. The app has
    /// dealt with an event once its run loop has nothing left to do and waits for the next.
    private final class Dealt: @unchecked Sendable {
        var until: TimeInterval = 0
        init() {
            let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 0) { [unowned self] _, _ in
                MainActor.assumeIsolated { if let event = NSApp?.currentEvent { self.until = max(self.until, event.timestamp) } }
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        }
    }
    private static let dealt = Dealt()

    static var isPressed: Bool {
        guard let event = NSApp?.currentEvent, event.type == .keyDown, event.timestamp > dealt.until else { return false }
        return event.keyCode == 53 || (event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers == ".")
    }

    /// A surface closes for this Escape, so nothing its app then closes is closed by it too.
    static func answer() {
        if isPressed, let event = NSApp?.currentEvent { dealt.until = event.timestamp }
    }

    /// Starts to keep track, before the first key it is asked about.
    static func follow() { _ = dealt }
}
#endif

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
