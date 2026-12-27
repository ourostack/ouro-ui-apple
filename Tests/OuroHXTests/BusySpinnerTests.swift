import CoreGraphics
import OuroHX
import OuroHXTesting
import SwiftUI
import Testing

/// A busy button's spinner stands in for its label, so it reads as easily on the button's fill (#557). Measured from
/// `ImageRenderer`'s render, as the Mac draws it; the gallery's `BusyButtonTests` measures an iPhone's screen, glass too.
@Suite @MainActor struct BusySpinnerTests {
    @Test(arguments: OuroThemeName.allCases, OuroSnapshot.Appearance.allCases)
    func theSpinnerReadsAsTheLabelDid(theme: OuroThemeName, appearance: OuroSnapshot.Appearance) async throws {
        for variant in OuroButtonVariant.allCases where variant != .glass {
            for tone in OuroTone.allCases {
                await Task.yield()
                let button = OnPage { OuroButton("Save recipe", tone: tone, variant: variant, loading: true) {} }.ouroTheme(theme)
                let image = try #require(OuroSnapshot.render(button, appearance: appearance))
                let ratio = try Self.contrast(image)
                #expect(ratio >= (appearance == .increasedContrast ? 6.5 : 4.5), "\(theme) \(appearance): the \(variant) \(tone) button's spinner reads at \(ratio):1")
            }
        }
    }

    /// The theme's page behind a button, for the variants with no fill of their own.
    private struct OnPage<Content: View>: View {
        @Environment(\.ouroTheme) private var theme
        @Environment(\.colorScheme) private var scheme
        @Environment(\.colorSchemeContrast) private var contrast
        @ViewBuilder let content: Content
        var body: some View { content.padding(8).background(OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast).colors.background) }
    }

    /// The contrast between the darkest and lightest 2% of the middle 20 points.
    private static func contrast(_ image: CGImage) throws -> Double {
        let side = Int(20 * OuroSnapshot.scale)
        let middle = try #require(image.cropping(to: CGRect(x: (image.width - side) / 2, y: (image.height - side) / 2, width: side, height: side)))
        var px = [UInt8](repeating: 0, count: side * side * 4)
        let context = try #require(CGContext(data: &px, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(middle, in: CGRect(x: 0, y: 0, width: side, height: side))
        let seen = (0..<side * side).map { i in
            OuroColor.luminance(Color.Resolved(colorSpace: .sRGB, red: Float(px[i * 4]) / 255, green: Float(px[i * 4 + 1]) / 255, blue: Float(px[i * 4 + 2]) / 255))
        }.sorted()
        return (seen[seen.count * 98 / 100] + 0.05) / (seen[seen.count * 2 / 100] + 0.05)
    }
}
