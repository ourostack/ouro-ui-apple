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

    /// Words that wrap stay inside what is drawn behind them, in the theme whose controls are capsules (#496). The words
    /// and the chip are drawn apart, since a letter over the edge would otherwise count as part of the chip.
    @Test(arguments: OuroButtonVariant.allCases.filter { $0 != .glass }, OuroButtonShape.allCases)
    func wrappedWordsStayInsideTheCorners(variant: OuroButtonVariant, shape: OuroButtonShape) throws {
        for size in OuroButtonSize.allCases {
            func drawn(words: Double) throws -> NSBitmapImageRep {
                let button = Button {} label: { Text("HHHHHHHHHH pppppppppp HHHHHHHHHH yyyyyyyyyy HHHHHHHHHH pppppppppp HHHHHHHHHH yyyyyyyyyy").opacity(words) }
                    .buttonStyle(.ouro(variant, size: size, shape: shape)).disabled(true)
                    .frame(width: 112 + 2 * size.horizontalPadding(for: variant)).fixedSize(horizontal: false, vertical: true)
                    .padding(20).background(Color.white).ouroTheme(.cookbook).environment(\.colorScheme, .light)
                let renderer = ImageRenderer(content: button)
                renderer.scale = 2
                return NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
            }
            func apart(_ a: NSColor?, _ b: NSColor?) -> Double {
                guard let a, let b else { return 0 }
                return max(abs(a.redComponent - b.redComponent), abs(a.greenComponent - b.greenComponent), abs(a.blueComponent - b.blueComponent))
            }
            let chip = try drawn(words: 0), both = try drawn(words: 1)
            // Tall enough that half the height would cut the words at every size: over 99 points on a large button.
            #expect(chip.pixelsHigh > 2 * (40 + 99), "\(variant) \(shape) \(size): the words did not wrap")
            let page = chip.colorAt(x: 0, y: 0)
            var inked = 0, outside = 0
            for y in 0..<both.pixelsHigh {
                for x in 0..<both.pixelsWide where apart(both.colorAt(x: x, y: y), chip.colorAt(x: x, y: y)) > 0.2 {
                    inked += 1
                    if apart(chip.colorAt(x: x, y: y), page) < 0.01 { outside += 1 }
                }
            }
            #expect(inked > 500, "\(variant) \(shape) \(size): no words were drawn")
            #expect(outside == 0, "\(variant) \(shape) \(size): \(outside) points of the words are outside the button")
        }
    }

    /// One line keeps its capsule at any height a line can have; only wrapped words make the corners smaller.
    @Test func oneLineKeepsItsCapsule() {
        let room = WordsRoom(beside: 8, oneLine: 90)
        #expect(room.corner(45, height: 90) == 45)
        #expect(room.corner(100, height: 200) == OuroButtonMetrics.cornerClear(beside: 8, above: 7))
        #expect(room.corner(18, height: 200) == 18, "a theme's own smaller corner stays")
        // Why a pill stops at 44: the room a medium button gives its words.
        #expect(abs(OuroButtonMetrics.cornerClear(beside: 20, above: 7) - 44) < 1)
    }
}
#endif
