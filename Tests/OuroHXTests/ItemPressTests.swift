@testable import OuroHX
import OuroHXTesting
import SwiftUI
import Testing

/// A pressable row fills under a pointer and while it is held, and its content starts 12 points in, as on web (#732).
@Suite @MainActor struct ItemPressTests {
    private final class Seen { var frames: [String: CGRect] = [:] }

    /// A picture that notes where the row put it.
    private func picture(_ name: String, _ seen: Seen) -> some View {
        GeometryReader { g -> Color in
            seen.frames[name] = g.frame(in: .named("page"))
            return Color.orange
        }
    }

    private func lay(_ view: some View) {
        _ = ImageRenderer(content: view.frame(width: 300).coordinateSpace(.named("page")).ouroTheme(.pearl)).cgImage
    }

    /// The colour of a held row 3 points in from its leading edge, halfway down, where nothing but its fill is drawn.
    private func edge(_ state: OuroItemState, variant: OuroItemVariant = .plain, enabled: Bool = true, pressable: Bool = true) throws -> Color.Resolved {
        let row = OuroItem("Black bean soup", description: "40 minutes", variant: variant, onPress: pressable ? {} : nil)
            .environment(\.ouroItemHeldState, state)
            .disabled(!enabled)
            .frame(width: 300)
            .background(Color(OuroItemPalette(style: style).surface))
            .ouroTheme(.pearl)
            .environment(\.colorScheme, .light)
        let image = try #require(OuroSnapshot.render(row))
        return try #require(OuroSnapshot.pixel(of: image, x: 3 * image.width / 300, y: image.height / 2))
    }

    private var style: OuroHXStyle { OuroHXStyle(theme: OuroTokens.pearl, scheme: .light) }

    private func same(_ a: Color.Resolved, _ b: Color.Resolved) -> Bool {
        abs(a.red - b.red) < 0.012 && abs(a.green - b.green) < 0.012 && abs(a.blue - b.blue) < 0.012
    }

    @Test(arguments: [OuroItemVariant.plain, .outline]) func aPressableRowFillsUnderAPointerAndWhileHeld(_ variant: OuroItemVariant) throws {
        let palette = OuroItemPalette(style: style)
        #expect(!same(palette.surface, palette.hoverFill) && !same(palette.hoverFill, palette.pressedFill), "the three can't be told apart here")
        #expect(same(try edge(.rest, variant: variant), palette.surface))
        #expect(same(try edge(.hover, variant: variant), palette.hoverFill))
        #expect(same(try edge(.pressed, variant: variant), palette.pressedFill))
    }

    @Test func aRowNobodyCanPressNeverFills() throws {
        let page = OuroItemPalette(style: style).surface
        #expect(same(try edge(.pressed, enabled: false), page), "a row that is off")
        #expect(same(try edge(.pressed, pressable: false), page), "a row with nothing to press")
    }

    private struct FillReader: View {
        @Environment(\.ouroRowFill) private var fill
        let read: (Color.Resolved?) -> Void
        var body: some View {
            let _ = read(fill)
            Color.clear.frame(width: 1, height: 1)
        }
    }

    /// A row nobody presses draws no fill, so what is in it still sits on the fill of the held row around it.
    @Test func whatIsInARowInAHeldRowSitsOnTheHeldRowsFill() throws {
        var seen: [Color.Resolved?] = []
        lay(OuroItem("Maya", onPress: {}) { EmptyView() } content: {
            OuroItem("Lemon orzo") { FillReader { seen.append($0) } }
        } actions: { EmptyView() }
            .environment(\.ouroItemHeldState, .pressed).environment(\.colorScheme, .light))
        let fill = try #require(seen.last ?? nil)
        #expect(same(fill, OuroItemPalette(style: style).pressedFill))
    }

    @Test func aPressableRowsContentStarts12PointsIn() throws {
        let seen = Seen()
        lay(VStack {
            OuroItem("Miso soup", onPress: {}) { picture("pressable", seen) } actions: { EmptyView() }
            OuroItem("Miso soup") { picture("still", seen) } actions: { EmptyView() }
            OuroItem("Miso soup", variant: .outline, onPress: {}) { picture("outline", seen) } actions: { EmptyView() }
        })
        #expect(try #require(seen.frames["pressable"]).minX == 12)
        #expect(try #require(seen.frames["still"]).minX == 0)
        #expect(try #require(seen.frames["outline"]).minX == 16)
    }

    /// One pressable row moves the group's other rows in with it, so their words share an edge; a group with none stays put.
    @Test func aGroupsRowsLineUp() throws {
        let seen = Seen()
        lay(VStack {
            OuroItemGroup("Recipes") {
                OuroItem("Miso soup", onPress: {}) { picture("pressable", seen) } actions: { EmptyView() }
                OuroItem("Lemon orzo") { picture("beside it", seen) } actions: { EmptyView() }
            }
            OuroItemGroup("Steps") {
                OuroItem("Toast the orzo") { picture("alone", seen) } actions: { EmptyView() }
            }
        })
        #expect(try #require(seen.frames["pressable"]).minX == 12)
        #expect(try #require(seen.frames["beside it"]).minX == 12)
        #expect(try #require(seen.frames["alone"]).minX == 0)
    }
}
