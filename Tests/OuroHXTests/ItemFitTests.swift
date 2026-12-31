@testable import OuroHX
import SwiftUI
import Testing

/// A row's actions keep their own width: squeezed beside the words, a segmented control truncated its labels
/// ("Sn…", "Cla…", "Ro…" in Gatefold's Fine-Tune on the folded Duo, review panel 2026-11-22). Where the actions
/// and a readable run of words don't fit side by side, the actions go under the words, as at the accessibility sizes.
@Suite @MainActor struct ItemFitTests {
    /// Frames seen by layout, by name, in the row's own space.
    final class Seen { var frames: [String: CGRect] = [:] }

    private func probe(_ name: String, _ seen: Seen) -> some View {
        GeometryReader { g -> Color in
            seen.frames[name] = g.frame(in: .named("row"))
            return Color.clear
        }
    }

    private func lay(width: CGFloat) -> Seen {
        let seen = Seen()
        let row = OuroItem("Line Spacing", systemImage: "arrow.up.and.down.text.horizontal", size: .sm) {
            Text("Snug  Easy  Airy  Slim  Classic  Roomy")
                .lineLimit(1)
                .background(probe("actions", seen))
        }
        .coordinateSpace(.named("row"))
        .frame(width: width)
        .ouroTheme(.pearl)
        _ = ImageRenderer(content: row).cgImage
        return seen
    }

    private var idealActionsWidth: CGFloat {
        let seen = Seen()
        let alone = Text("Snug  Easy  Airy  Slim  Classic  Roomy").lineLimit(1).fixedSize().background(probe("actions", seen))
            .coordinateSpace(.named("row"))
        _ = ImageRenderer(content: alone).cgImage
        return seen.frames["actions"]?.width ?? 0
    }

    @Test func actionsBesideTheWordsKeepTheirWidth() throws {
        let wide = lay(width: 600)
        let actions = try #require(wide.frames["actions"])
        #expect(abs(actions.width - idealActionsWidth) < 0.5, "actions \(actions.width) of \(idealActionsWidth)")
        #expect(actions.midY < 40, "beside the words, on the row's one line: \(actions)")
    }

    @Test func actionsTooWideToSitBesideTheWordsGoUnderThem() throws {
        let ideal = idealActionsWidth
        // Room for the actions and the icon, but not for the words beside them too.
        let narrow = lay(width: ideal + 40 + 16 + 40)
        let actions = try #require(narrow.frames["actions"])
        #expect(abs(actions.width - ideal) < 0.5, "actions \(actions.width) of \(ideal)")
        #expect(actions.minY > 30, "under the words: \(actions)")
    }

    // MARK: Content

    private func box(_ name: String, _ seen: Seen, width: CGFloat? = nil, height: CGFloat = 30) -> some View {
        Color.clear.frame(width: width, height: height).background(probe(name, seen))
    }

    private func layRow(width: CGFloat = 320, size: DynamicTypeSize = .large, description: String? = "6 minutes ago", hasContent: Bool = true, media: OuroItemMediaSize = .icon) -> [String: CGRect] {
        let seen = Seen()
        let row = Group {
            if hasContent {
                OuroItem("Maya", description: description, mediaSize: media) { box("media", seen, width: 40, height: 40) } content: { box("content", seen) } actions: { box("actions", seen, width: 100) }
            } else {
                OuroItem("Maya", description: description, mediaSize: media) { box("media", seen, width: 40, height: 40) } actions: { box("actions", seen, width: 100) }
            }
        }
        .coordinateSpace(.named("row"))
        .frame(width: width)
        .environment(\.dynamicTypeSize, size)
        .ouroTheme(.pearl)
        _ = ImageRenderer(content: row).cgImage
        return seen.frames
    }

    /// The content goes under the words, and the media and the actions stay where they were without it.
    @Test func contentLinesUpWithTheWordsAndMovesNothingElse() throws {
        let with = layRow(), without = layRow(hasContent: false)
        let content = try #require(with["content"]), actions = try #require(with["actions"]), media = try #require(with["media"])
        #expect(content.minX == 56 && abs(content.maxX - (actions.minX - 16)) < 0.5, "the words' own column: \(content)")
        #expect(actions.maxX == 320 && content.minY > actions.maxY, "actions \(actions), content \(content)")
        #expect(actions == without["actions"], "the content moved the actions")
        #expect(media.minY == 15 && media == without["media"], "3 points under the top of the words: \(media)")
        #expect(abs(actions.midY - media.midY) < 2, "both are level with the title and its line: \(actions), \(media)")
    }

    @Test func mediaIsLevelWithATitleOnItsOwn() throws {
        let row = layRow(description: nil, hasContent: false)
        #expect(abs(try #require(row["media"]).midY - (try #require(row["actions"]).midY)) < 0.5, "\(row)")
        #expect(try #require(layRow(description: nil)["media"]).minY == 15, "with content it starts with the words")
        #expect(try #require(layRow(media: .md)["media"]).midY == 12 + 32, "a larger picture starts at the top")
    }

    @Test func actionsTooWideGoUnderTheContentToo() throws {
        let row = layRow(width: 200)
        let content = try #require(row["content"]), actions = try #require(row["actions"])
        #expect(content.minX == 56 && content.maxX == 200)
        #expect(actions.minX == 56 && actions.minY == content.maxY + 8, "actions \(actions), content \(content)")
    }

    @Test func atTheLargestTextContentGetsTheWholeRow() throws {
        let row = layRow(size: .accessibility3)
        let content = try #require(row["content"]), actions = try #require(row["actions"]), media = try #require(row["media"])
        #expect(content.minX == 0 && content.maxX == 320 && content.minY > media.maxY, "content \(content), media \(media)")
        #expect(actions.minX == 0 && actions.minY == content.maxY + 8, "actions \(actions)")
    }

    /// The icon tile stays 40 points, so an emoji in it stops growing before it leaves it.
    @Test(arguments: [DynamicTypeSize.large, .accessibility5]) func anEmojiStaysInItsTile(_ size: DynamicTypeSize) throws {
        let seen = Seen()
        let row = OuroItem("Maya", mediaSize: .icon) { Text("🐸").background(probe("emoji", seen)) } actions: { EmptyView() }
            .coordinateSpace(.named("row")).frame(width: 320).environment(\.dynamicTypeSize, size).ouroTheme(.pearl)
        _ = ImageRenderer(content: row).cgImage
        let emoji = try #require(seen.frames["emoji"])
        #expect(emoji.width <= 40 && emoji.height <= 40, "\(emoji)")
    }
}
