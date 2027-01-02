public import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

extension View {
    /// Keeps the whole window light or dark, for an app with an appearance setting of its own. Nil follows the system.
    ///
    /// ```swift
    /// WindowGroup { HomeScreen().ouroTheme(.pearl).ouroColorScheme(settings.scheme) }
    /// ```
    ///
    /// Put it once in a window, at its root. On iPhone and iPad use it instead of SwiftUI's `preferredColorScheme`: sheets and
    /// covers that are already open change with it, and a page with a colour of its own (``OuroPage``) keeps a clock that reads on
    /// that colour. Under `preferredColorScheme` the clock is always white in dark and black in light, whatever the page asks for.
    public func ouroColorScheme(_ scheme: ColorScheme?) -> some View {
        #if os(iOS)
        background { OuroWindowScheme(scheme: scheme).accessibilityHidden(true) }
        #else
        preferredColorScheme(scheme)
        #endif
    }
}

#if os(iOS)
/// Sets the style on the window. SwiftUI's own modifier sets it on a hosting controller, which then answers for the status bar
/// itself and no longer asks the navigation controller in it.
private struct OuroWindowScheme: UIViewRepresentable {
    let scheme: ColorScheme?

    final class Setter: UIView {
        var style = UIUserInterfaceStyle.unspecified { didSet { if style != oldValue { window?.overrideUserInterfaceStyle = style } } }

        override func willMove(toWindow next: UIWindow?) {
            super.willMove(toWindow: next)
            if let window, window !== next { window.overrideUserInterfaceStyle = .unspecified }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            window?.overrideUserInterfaceStyle = style
        }
    }

    func makeUIView(context: Context) -> Setter {
        let view = Setter()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: Setter, context: Context) {
        view.style = switch scheme {
        case .light: .light
        case .dark: .dark
        default: .unspecified
        }
    }
}
#endif
