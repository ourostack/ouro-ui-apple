@testable import OuroHX
import OuroHXTesting
import SwiftUI
import Testing

/// A row in a colour of the app's own, by core's `standard/hx/fills.md` (#913). `#4eac63` reads better under black and
/// `#51554d` under white, in light and dark alike.
@Suite @MainActor struct ItemFillTests {
    nonisolated static let green = "#4eac63", dark = "#51554d"

    private func style(_ scheme: ColorScheme = .light, _ contrast: ColorSchemeContrast = .standard, on fill: String? = nil) throws -> OuroHXStyle {
        let pair = try fill.map { try #require(OuroFillColors($0, moreContrast: contrast == .increased)).pair(on: OuroTokens.pearl) }
        return OuroHXStyle(theme: OuroTokens.pearl, scheme: scheme, contrast: contrast, onFill: pair)
    }

    private func color(_ hex: String) -> Color.Resolved { OuroInk.r(OuroFillColors.color(hex)) }

    private func same(_ a: Color.Resolved?, _ b: Color.Resolved, _ by: Float = 0.012) -> Bool {
        guard let a else { return false }
        return abs(a.red - b.red) < by && abs(a.green - b.green) < by && abs(a.blue - b.blue) < by
    }

    // MARK: Colours

    @Test(arguments: [(green, "#000000"), (dark, "#ffffff")], [ColorScheme.light, .dark])
    func aRowIsItsFillAndOneColourOfWords(_ row: (fill: String, words: String), _ scheme: ColorScheme) throws {
        let p = OuroItemPalette(style: try style(scheme), fill: row.fill)
        let fill = color(row.fill), words = color(row.words)
        #expect(p.surface == fill && p.iconFill == words && p.icon == fill)
        #expect([p.title, p.description, p.line, p.hoverTitle, p.hoverDescription, p.pressedTitle, p.pressedDescription].allSatisfy { $0 == words })
        let shades = try #require(OuroFillColors(row.fill))
        #expect(p.hoverFill == color(shades.hover) && p.pressedFill == color(shades.pressed))
    }

    @Test func moreContrastMovesTheFill() throws {
        let p = OuroItemPalette(style: try style(.light, .increased), fill: "#808080")
        #expect(p.surface == color(try #require(OuroFillColors("#808080", moreContrast: true)).fill))
        #expect(p.surface != color("#808080"))
        #expect(OuroColor.contrastRatio(p.title, p.surface) >= 7)
    }

    @Test(arguments: ["green", "#4eac6", "4eac63", ""]) func aColourThatIsNoneDrawsTheThemesRow(_ fill: String) throws {
        let theirs = OuroItemPalette(style: try style(), fill: fill), ours = OuroItemPalette(style: try style())
        #expect(theirs.surface == ours.surface && theirs.title == ours.title && theirs.iconFill == ours.iconFill)
    }

    /// Whatever the tone: a surface is the words' colour with the fill's on it, and what isn't one is drawn in the words'.
    @Test(arguments: [green, dark], OuroTone.allCases) func whatIsOnAFillUsesItsTwoColours(_ fill: String, _ tone: OuroTone) throws {
        let look = try style(.dark, on: fill), pair = try #require(look.onFill)
        for variant in OuroButtonVariant.allCases {
            let p = OuroButtonPalette(tone: tone, variant: variant, style: look, isEnabled: false)
            let isSurface = variant != .outline && variant != .plain
            #expect(p.fill == (isSurface ? pair.words : nil) && p.label == (isSurface ? pair.surface : pair.words), "button \(variant)")
            #expect(p.border == (variant == .outline ? pair.words : nil), "button \(variant)")
        }
        for variant in OuroBadgeVariant.allCases {
            let p = OuroBadgePalette(tone: tone, variant: variant, style: look)
            #expect(p.label == (variant == .outline ? pair.words : pair.surface), "badge \(variant)")
            #expect(variant == .outline ? p.border == pair.words : p.fill == pair.words, "badge \(variant)")
        }
        let banner = OuroBannerPalette(tone: tone, style: look)
        #expect(banner.surface == pair.words && banner.title == pair.surface && banner.description == pair.surface && banner.icon == pair.surface)
        #expect(OuroLoadingPalette(style: look).fill(tone, style: look) == pair.words)
        #expect(OuroSeparatorPalette(tone: tone, style: look).line == pair.words)
    }

    @Test func aCardSwapsAndAPlainOneDoesNot() throws {
        let look = try style(on: Self.dark), pair = try #require(look.onFill)
        let outline = OuroCardPalette(variant: .outline, style: look), plain = OuroCardPalette(variant: .plain, style: look)
        #expect(outline.fill == pair.words && outline.title == pair.surface && outline.description == pair.surface)
        #expect(plain.fill == nil && plain.title == pair.words)
    }

    // MARK: What is in the row sees

    private struct Seen: View {
        @Environment(\.ouroOnFill) private var onFill
        @Environment(\.ouroTheme) private var theme
        let read: (OuroOnFill?, OuroTheme) -> Void
        var body: some View {
            let _ = read(onFill, theme)
            Color.clear.frame(width: 1, height: 1)
        }
    }

    private final class Log {
        var pairs: [String: OuroOnFill?] = [:], themes: [String: OuroTheme] = [:]
        @MainActor func at(_ name: String) -> some View { Seen { self.pairs[name] = .some($0); self.themes[name] = $1 } }
    }

    private func lay(_ view: some View) {
        _ = ImageRenderer(content: view.frame(width: 300).coordinateSpace(.named("page")).ouroTheme(.pearl).environment(\.colorScheme, .light)).cgImage
    }

    @Test func eachSurfaceSwapsTheTwo() throws {
        let log = Log()
        lay(OuroItem("Leo", fill: Self.dark, mediaSize: .icon) { log.at("tile") } content: {
            log.at("row")
            OuroCard { log.at("card"); OuroCard(variant: .plain) { log.at("plain in card") }; OuroCard { log.at("card in card") } }
            OuroItem("Maya", fill: Self.green) { log.at("row in row") }
        } actions: { log.at("actions") })
        let fill = color(Self.dark), white = color("#ffffff")
        for name in ["row", "actions", "card in card"] { #expect(log.pairs[name]??.surface == fill && log.pairs[name]??.words == white, "\(name)") }
        for name in ["tile", "card", "plain in card"] { #expect(log.pairs[name]??.surface == white && log.pairs[name]??.words == fill, "\(name)") }
        #expect(log.pairs["row in row"]??.surface == color(Self.green))
    }

    @Test func whatOpensOverThePageHasItsTheme() throws {
        let log = Log()
        lay(OuroItem("Leo", fill: Self.dark) { log.at("row"); log.at("over").ouroOverPage() })
        let page = OuroTokens.pearl.light
        #expect(try #require(log.themes["over"]).light.primary.resolve(in: .init()) == page.primary.resolve(in: .init()))
        #expect(try #require(log.themes["row"]).light.primary.resolve(in: .init()) == color("#ffffff"))
        #expect(try #require(log.pairs["over"]) == nil)
    }

    // MARK: Where the fill goes

    /// The colours `points` (x, y from the top leading corner) of `view` have in a 300 point column of Pearl.
    private func pixels(_ view: some View, _ points: [(CGFloat, CGFloat)]) throws -> [Color.Resolved?] {
        let image = try #require(OuroSnapshot.render(view.frame(width: 300).background(.white).ouroTheme(.pearl).environment(\.colorScheme, .light)))
        let scale = CGFloat(image.width) / 300
        return points.map { OuroSnapshot.pixel(of: image, x: Int($0.0 * scale), y: Int(($0.1 < 0 ? CGFloat(image.height) / scale + $0.1 : $0.1) * scale)) }
    }

    @Test func aPlainRowFillsItsWholeWidthAndAnOutlineOneItsBox() throws {
        let corners: [(CGFloat, CGFloat)] = [(0.5, 0.5), (299, 0.5), (0.5, -1), (150, 1)]
        #expect(try pixels(OuroItem("Maya", fill: Self.green), corners).allSatisfy { same($0, color(Self.green)) })
        let outline = try pixels(OuroItem("Maya", fill: Self.green, variant: .outline), corners)
        #expect(same(outline[0], color("#ffffff")) && same(outline[3], color(Self.green)), "an outlined row has rounded corners and no border")
    }

    @Test(arguments: [OuroItemVariant.plain, .outline]) func theRowTakesItsOwnShades(_ variant: OuroItemVariant) throws {
        let shades = try #require(OuroFillColors(Self.green))
        for (state, want) in [(OuroItemState.rest, shades.fill), (.hover, shades.hover), (.pressed, shades.pressed)] {
            let row = OuroItem("Maya", fill: Self.green, variant: variant, onPress: {}).environment(\.ouroItemHeldState, state)
            #expect(same(try pixels(row, [(8, 22)])[0], color(want)), "\(state)")
        }
    }

    private final class Frames { var of: [String: CGRect] = [:] }

    private func mark(_ name: String, _ frames: Frames) -> some View {
        GeometryReader { g -> Color in
            frames.of[name] = g.frame(in: .named("page"))
            return Color.orange
        }
    }

    @Test(arguments: OuroItemGroupVariant.allCases) func aFilledRowReachesBothSidesOfAGroupAndStarts16In(_ variant: OuroItemGroupVariant) throws {
        let frames = Frames()
        let group = OuroItemGroup(variant: variant) {
            OuroItem("Leo", fill: Self.dark, mediaSize: .sm, onPress: {}) { mark("filled", frames) } actions: { EmptyView() }
            OuroItem("Maya", fill: Self.green) { mark("alone", frames) } actions: { EmptyView() }
            OuroItem("Sam") { mark("still", frames) } actions: { EmptyView() }
        }
        lay(group)
        #expect(frames.of["filled"]?.minX == 16 && frames.of["alone"]?.minX == 16)
        #expect(frames.of["still"]?.minX == (variant == .outline ? 16 : 0), "a filled row that is pressed doesn't move the others in")
        let edges = try pixels(group, [(1.5, 32), (298, 32), (0.5, 0.5)])
        #expect(same(edges[0], color(Self.dark)) && same(edges[1], color(Self.dark)))
        #expect(same(edges[2], color(Self.dark)) == (variant != .outline), "an outlined group cuts the row to its corners")
    }

    /// A divided group draws no line above or below a filled row, and still does between two others.
    @Test func aDividedGroupLeavesOutTheLinesBesideAFilledRow() throws {
        func height(_ fill: String?) throws -> CGFloat {
            let group = OuroItemGroup { OuroItem("Leo"); OuroItem("Maya", fill: fill); OuroItem("Sam") }
            let image = try #require(OuroSnapshot.render(group.frame(width: 300).ouroTheme(.pearl)))
            return CGFloat(image.height) * 300 / CGFloat(image.width)
        }
        #expect(abs(try height(nil) - height(Self.green) - 2 * OuroButtonMetrics.outlineWidth(contrast: .standard)) < 0.6)
    }
}
