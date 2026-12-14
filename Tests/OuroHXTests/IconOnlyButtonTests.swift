import CoreGraphics
@testable import OuroHX
import OuroHXTesting
import SwiftUI
import Testing

/// An icon-only button, one built with `OuroButton(name:…)`, is laid out as web's is (#320, [button.tsx's
/// `iconOnlyClass`](https://github.com/ourostack/ouro-ui/blob/f348f042225d49dedf2fd15ac771394476c5c4e0/registry/ouro/components/ouro/button/button.tsx#L360-L366)):
/// no padding at its sides, and at least as wide as it is tall, so an icon sits in a square and a capsule draws a
/// circle. Measured from `ImageRenderer`'s render with the pointer's metrics, the Mac's; the gallery's UI tests measure
/// the touch screen's (`ButtonShapeShotsTests`).
@Suite @MainActor struct IconOnlyButtonTests {
    /// The size `view` is laid out at, and the box its drawn pixels fill, in points.
    ///
    /// It lets other main-actor work run first. These tests render a few hundred times, and on CI's macOS 26 runner
    /// they held the main actor long enough for a journey in ReinsTests to pass its 2-second timeout mid-poll (run
    /// 49348397911).
    static func measure(_ view: some View, scheme: ColorScheme = .light) async throws -> (layout: CGSize, drawn: CGRect) {
        await Task.yield()
        let image = try #require(OuroSnapshot.render(view, appearance: scheme == .dark ? .dark : .light))
        let scale = OuroSnapshot.scale
        let (w, h) = (image.width, image.height)
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = try #require(CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        // Opaque past half: a squircle's antialiased edge counts as drawn where it is more there than not.
        var (minX, minY, maxX, maxY) = (w, h, -1, -1)
        for y in 0..<h {
            for x in 0..<w where px[(y * w + x) * 4 + 3] > 127 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        let drawn = maxX < 0 ? .zero : CGRect(x: CGFloat(minX) / scale, y: CGFloat(minY) / scale,
                                              width: CGFloat(maxX - minX + 1) / scale, height: CGFloat(maxY - minY + 1) / scale)
        return (CGSize(width: CGFloat(w) / scale, height: CGFloat(h) / scale), drawn)
    }

    /// A stand-in for a symbol: a fixed box, so a width is exact and not a font's.
    static func glyph(_ width: CGFloat, _ height: CGFloat) -> some View { Rectangle().frame(width: width, height: height) }

    /// Every size and shape, in every theme: an icon's button is as wide as it is tall, the size's height, and what is
    /// drawn (a fill or an outline) is that square. Plain draws no shape and ImageRenderer draws no glass, so those two
    /// are measured by their layout alone.
    @Test(arguments: OuroButtonSize.allCases, OuroButtonShape.allCases)
    func anIconSitsInASquare(size: OuroButtonSize, shape: OuroButtonShape) async throws {
        let height = size.visualHeight(on: .pointer, target: 44)
        for theme in OuroThemeName.allCases {
            for variant in OuroButtonVariant.allCases {
                let button = OuroButton(name: "Close", variant: variant, size: size, shape: shape, action: {}) { Image(systemName: "xmark") }
                    .ouroTheme(theme)
                let (layout, drawn) = try await Self.measure(button)
                let what = "\(theme) \(variant) \(size) \(shape)"
                #expect(layout == CGSize(width: height, height: height), "\(what): laid out at \(layout)")
                if variant == .solid || variant == .soft || variant == .outline {
                    #expect(abs(drawn.width - height) <= 0.5 && abs(drawn.height - height) <= 0.5, "\(what): drawn at \(drawn.size)")
                }
            }
        }
    }

    /// No padding at the sides: a label as wide as the button is tall fills it edge to edge, and one wider keeps its
    /// own width rather than growing by a text button's padding (web: "a child wider than the height keeps its width").
    @Test(arguments: OuroButtonSize.allCases)
    func aLabelWiderThanTheHeightKeepsItsWidth(size: OuroButtonSize) async throws {
        let height = size.visualHeight(on: .pointer, target: 44)
        for width in [height, height + 1, 120] {
            let (layout, drawn) = try await Self.measure(OuroButton(name: "Recipe", variant: .soft, size: size, action: {}) { Self.glyph(width, 10) })
            #expect(layout == CGSize(width: width, height: height), "\(size), a \(width)-point label: laid out at \(layout)")
            #expect(abs(drawn.width - width) <= 0.5, "\(size), a \(width)-point label: drawn \(drawn.width) wide")
        }
    }

    /// At every text size: a label taller than the button, as a symbol grows at the accessibility sizes, makes the
    /// button taller, and its width keeps pace, so it is still at least as wide as it is tall.
    @Test func aTallerLabelKeepsItSquare() async throws {
        for shape in OuroButtonShape.allCases {
            let (layout, drawn) = try await Self.measure(OuroButton(name: "Close", shape: shape, action: {}) { Self.glyph(20, 60) })
            // The label's 60 points and 7 above and below.
            #expect(layout == CGSize(width: 74, height: 74), "\(shape): laid out at \(layout)")
            #expect(abs(drawn.width - 74) <= 0.5 && abs(drawn.height - 74) <= 0.5, "\(shape): drawn at \(drawn.size)")
        }
    }

    /// Full width still spans what it is offered.
    @Test func aFullWidthIconButtonSpansItsRow() async throws {
        let (_, drawn) = try await Self.measure(OuroButton(name: "Close", fullWidth: true, action: {}) { Self.glyph(10, 10) }.frame(width: 200))
        #expect(abs(drawn.width - 200) <= 0.5, "drawn \(drawn.width) wide")
    }

    /// Only `name:` makes a button icon-only: a button with words, and any `Button` styled `.ouro()`, keeps the
    /// padding at its sides.
    @Test func aButtonWithWordsKeepsItsPadding() async throws {
        for size in OuroButtonSize.allCases {
            for variant in OuroButtonVariant.allCases {
                let styled = Button {} label: { Self.glyph(10, 10) }.buttonStyle(.ouro(variant, size: size))
                let (layout, _) = try await Self.measure(styled)
                let padded = 10 + 2 * size.horizontalPadding(for: variant)
                // The pointer's 24-point floor still holds a plain button with a narrow label.
                #expect(layout.width == max(padded, OuroButtonSize.minimumTarget(on: .pointer)), "\(variant) \(size): \(layout.width) wide")
            }
        }
    }
}
