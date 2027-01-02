import SwiftUI
#if canImport(UIKit)
import UIKit
package typealias OuroPlatformView = UIView
#elseif canImport(AppKit)
import AppKit
package typealias OuroPlatformView = NSView
#endif

/// Where the parts of an app's own screen are, so that a page of the system's can point at the one a person pressed.
@MainActor package final class OuroScreenPlaces {
    private let views = NSHashTable<OuroScreenPlaceView>.weakObjects()
    private var pressed: String?
    private weak var pressedWindow: AnyObject?

    nonisolated package init() {}

    package func press(_ id: String) {
        pressed = id
        // Two windows can show one screen. The pressed one has the keyboard.
        pressedWindow = all(id).first { $0.window?.isKeyWindow == true }?.window
    }

    /// The part last pressed, as it is now. Nil when it has gone.
    package var pressedView: OuroPlatformView? {
        guard let pressed else { return nil }
        let there = all(pressed).filter { $0.window != nil }
        return there.first { $0.window === pressedWindow } ?? there.first
    }

    private func all(_ id: String) -> [OuroScreenPlaceView] { views.allObjects.filter { $0.id == id } }

    fileprivate func add(_ view: OuroScreenPlaceView) { views.add(view) }
}

extension EnvironmentValues {
    /// Only ``OuroApp`` sets it, so a screen drawn anywhere else has no extra views.
    @Entry package var ouroScreenPlaces: OuroScreenPlaces?
}

/// Puts an empty view behind a part, which says where the part is. Nil: not a part anybody presses.
package struct OuroScreenPlace: ViewModifier {
    let id: String?
    @Environment(\.ouroScreenPlaces) private var places

    package init(id: String?) { self.id = id }

    package func body(content: Content) -> some View {
        content.background {
            if let id, let places { Place(id: id, places: places).allowsHitTesting(false).accessibilityHidden(true) }
        }
    }

    #if canImport(UIKit)
    private struct Place: UIViewRepresentable {
        let id: String
        let places: OuroScreenPlaces

        func makeUIView(context: Context) -> OuroScreenPlaceView {
            let view = OuroScreenPlaceView()
            view.isUserInteractionEnabled = false
            places.add(view)
            return view
        }

        func updateUIView(_ view: OuroScreenPlaceView, context: Context) { view.id = id }
    }
    #else
    private struct Place: NSViewRepresentable {
        let id: String
        let places: OuroScreenPlaces

        func makeNSView(context: Context) -> OuroScreenPlaceView {
            let view = OuroScreenPlaceView()
            places.add(view)
            return view
        }

        func updateNSView(_ view: OuroScreenPlaceView, context: Context) { view.id = id }
    }
    #endif
}

fileprivate final class OuroScreenPlaceView: OuroPlatformView {
    var id = ""
}
