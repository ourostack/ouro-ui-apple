import CoreGraphics
@testable import OuroHXTesting
import SwiftUI
import Testing

/// A view as it draws, equal to another picture when no pixel differs by more than the renderer's own noise
/// (`OuroSnapshot.channelNoise`). Never compare the PNGs' bytes: the same view drawn twice in one process can land a
/// level apart (#285).
@MainActor struct DrawnPicture: @MainActor Equatable {
    let image: CGImage

    init(_ view: some View) throws {
        image = try #require(OuroSnapshot.render(view.padding(16).frame(width: 390, alignment: .top).ouroTheme(.pearl), size: nil))
    }

    #if os(macOS)
    /// The view as a window draws it, for one with a text field: the real field with its text, where `ImageRenderer` can
    /// only draw a placeholder whose height isn't always the field's (#173, #1054). The window is never shown.
    init(inWindow view: some View) throws {
        let host = NSHostingView(rootView: view.padding(16).frame(width: 390, alignment: .top).ouroTheme(.pearl).environment(\.colorScheme, .light))
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        let drawn = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: drawn)
        image = try #require(drawn.cgImage)
    }
    #endif

    static func == (a: Self, b: Self) -> Bool { OuroSnapshot.difference(a.image, b.image) == 0 }
}
