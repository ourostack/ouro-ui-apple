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

    static func == (a: Self, b: Self) -> Bool { OuroSnapshot.difference(a.image, b.image) == 0 }
}
