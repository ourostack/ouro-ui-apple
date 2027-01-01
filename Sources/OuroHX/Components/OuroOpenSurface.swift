import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// A sheet or a dialog while it is open, so Escape closes the one on top (#822). SwiftUI gives Escape to one of the open
/// surfaces' shortcuts, and that can be one underneath: whichever hears it calls ``escape()``, which closes the surface
/// opened last in the same window. A dialog also gives its shortcut up while it is ``covered``.
@MainActor @Observable final class OuroOpenSurface {
    #if canImport(UIKit)
    typealias PlatformView = UIView
    #elseif os(macOS)
    typealias PlatformView = NSView
    #endif

    @ObservationIgnored private static let all = NSHashTable<OuroOpenSurface>.weakObjects()
    @ObservationIgnored private static var opened = 0

    @ObservationIgnored fileprivate weak var view: PlatformView?
    @ObservationIgnored private var order: Int?
    /// Whether another surface is open over this one, in the same window. On iOS, of two dialogs that both hold the Escape
    /// shortcut, the one left open stops answering it once the other has gone.
    private(set) var covered = false
    /// Closes this surface for a person. Set each time the surface is drawn, so it runs what the app gave last.
    @ObservationIgnored var close: () -> Void = {}

    /// Puts it on top, unless it is open already: a view can appear again, as after a full-screen cover, without opening.
    func open() {
        guard order == nil else { return }
        Self.opened += 1
        order = Self.opened
        Self.all.add(self)
        Self.cover()
    }

    func closed() {
        order = nil
        Self.cover()
    }

    /// Finds again which surfaces are covered: as one opens or closes, and as one comes into a window or leaves it.
    fileprivate static func cover() {
        let open = all.allObjects.filter { $0.order != nil && $0.view?.window != nil }
        for surface in all.allObjects {
            let covered = surface.order.map { order in
                open.contains { ($0.order ?? 0) > order && $0.view?.window === surface.view?.window }
            } ?? false
            if surface.covered != covered { surface.covered = covered }
        }
    }

    /// Closes what is on top in this surface's window: this surface, or the one opened over it.
    func escape() {
        // A surface that went with the view around it is in no window.
        let top = view?.window.flatMap { window in
            Self.all.allObjects.filter { $0.order != nil && $0.view?.window === window }.max { ($0.order ?? 0) < ($1.order ?? 0) }
        }
        if let top, top !== self { top.close() } else { close() }
    }
}

#if canImport(UIKit)
private final class OuroSurfaceView: UIView {
    override func didMoveToWindow() {
        super.didMoveToWindow()
        OuroOpenSurface.cover()
    }
}

private struct OuroSurfaceWindow: UIViewRepresentable {
    let surface: OuroOpenSurface

    func makeUIView(context: Context) -> UIView {
        let view = OuroSurfaceView()
        view.isUserInteractionEnabled = false
        surface.view = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { surface.view = view }
}
#elseif os(macOS)
private final class OuroSurfaceView: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        OuroOpenSurface.cover()
    }
}

private struct OuroSurfaceWindow: NSViewRepresentable {
    let surface: OuroOpenSurface

    func makeNSView(context: Context) -> NSView {
        let view = OuroSurfaceView()
        surface.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { surface.view = view }
}
#endif

extension EnvironmentValues {
    /// Whether another sheet or dialog is open over the dialog this view is in, which then takes Escape.
    @Entry var ouroDialogCovered = false
}

extension View {
    /// Finds the window `surface` is open in, from this view inside it.
    func ouroWindow(of surface: OuroOpenSurface) -> some View {
        background { OuroSurfaceWindow(surface: surface).frame(width: 1, height: 1).allowsHitTesting(false).accessibilityHidden(true) }
    }
}
