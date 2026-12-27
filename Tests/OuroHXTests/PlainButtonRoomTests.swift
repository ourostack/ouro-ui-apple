#if os(macOS)
import AppKit
import SwiftUI
import Testing
@testable import OuroHX

/// A plain button is only words until it is pressed or disabled; then something is drawn behind them.
@MainActor @Suite struct PlainButtonRoomTests {
    private func button(fullWidth: Bool, disabled: Bool) -> some View {
        Button("Back step") {}.buttonStyle(.ouro(.plain, tone: .secondary, fullWidth: fullWidth)).disabled(disabled).fixedSize()
    }

    /// The first and last columns that differ from the page, in points: of the pill, and of the words inside it.
    private func drawn(_ view: some View) throws -> (width: Int, inked: ClosedRange<Int>) {
        let renderer = ImageRenderer(content: view.padding(.horizontal, 40).background(Color.white).environment(\.colorScheme, .light))
        let image = try #require(renderer.cgImage)
        let map = NSBitmapImageRep(cgImage: image)
        let page = try #require(map.colorAt(x: 0, y: map.pixelsHigh / 2))
        let columns = (0..<map.pixelsWide).filter { x in
            (0..<map.pixelsHigh).contains { y in
                guard let color = map.colorAt(x: x, y: y) else { return false }
                return abs(color.redComponent - page.redComponent) > 0.02
            }
        }
        return (map.pixelsWide - 80, try #require(columns.first) - 40...(try #require(columns.last)) - 40)
    }

    @Test(arguments: [false, true]) func aDisabledPlainButtonsPillLeavesItsWordsRoom(fullWidth: Bool) throws {
        let words = try drawn(button(fullWidth: fullWidth, disabled: false)).inked
        let pill = try drawn(button(fullWidth: fullWidth, disabled: true)).inked
        #expect(words.lowerBound - pill.lowerBound >= 8, "the pill starts at \(pill.lowerBound), the words at \(words.lowerBound)")
        #expect(pill.upperBound - words.upperBound >= 8, "the pill ends at \(pill.upperBound), the words at \(words.upperBound)")
    }

    /// Nothing moves as it is disabled, and in a line of its own its words stay on the margin.
    @Test func itsWordsStayWhereTheyAre() throws {
        for fullWidth in [false, true] {
            #expect(try drawn(button(fullWidth: fullWidth, disabled: false)).width == drawn(button(fullWidth: fullWidth, disabled: true)).width)
        }
        #expect(try drawn(button(fullWidth: false, disabled: false)).inked.lowerBound <= 2)
    }
}
#endif
