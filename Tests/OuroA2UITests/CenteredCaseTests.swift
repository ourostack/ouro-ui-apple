import Foundation
@testable import OuroA2UI
import OuroHX
import SwiftUI
import Testing

/// Core's `centered` cases (`screens.cases.json`), measured on what `OuroScreen` draws: the middle of each part and of every
/// line of words, within a point. They run here on a Mac, and on an iPhone in the OuroAppExample project, where the text
/// sizes are an iPhone's.
///
/// Two things stand in for parts this kit doesn't have yet: a vertical Stack for the page, and a tile for its picture.
@MainActor @Suite struct CenteredCaseTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let json: A2UIJSON
        var testDescription: String { json["why"]?.string ?? "?" }
        func ids(_ key: String) -> [String] { (json[key]?.array ?? []).compactMap(\.string) }
    }

    nonisolated static let file: A2UIJSON = {
        #if SWIFT_PACKAGE
        let url = Bundle.module.url(forResource: "Screen", withExtension: nil)!.appending(path: "screens.cases.json")
        #else
        let url = Bundle(for: Anchor.self).url(forResource: "screens.cases", withExtension: "json")!
        #endif
        return try! A2UIJSON.parse(Data(contentsOf: url), maxDepth: 1024)
    }()
    private final class Anchor {}
    nonisolated static let cases = (file["centered"]?.array ?? []).map(Case.init)

    /// Where each part with words, and each tile, is drawn, from the page's left edge.
    private struct Drawn {
        var lines: [String: [CGRect]] = [:]
        var tiles: [String: CGRect] = [:]
        var cutShort: [String] = []
        let image: CGImage

        /// A part's lines, or the one box of a tile.
        func boxes(_ id: String) -> [CGRect] { lines[id] ?? tiles[id].map { [$0] } ?? [] }

        /// The first and last column with something drawn in them, in the row at `y`.
        func ink(at y: CGFloat) throws -> ClosedRange<Int> {
            var row = [UInt8](repeating: 0, count: image.width * 4)
            let context = try #require(CGContext(data: &row, width: image.width, height: 1, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                                 space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: y.rounded() - CGFloat(image.height) + 1, width: CGFloat(image.width), height: CGFloat(image.height)))
            let inked = (0..<image.width).filter { row[$0 * 4 + 3] > 0 }
            let first = try #require(inked.first), last = try #require(inked.last)
            return first...last
        }
    }

    private final class Seen {
        var texts: [(at: CGPoint, layout: Text.Layout)] = []
        var tiles: [String: CGRect] = [:]
    }

    private func draw(_ tree: ComposedNode, width: CGFloat, text: DynamicTypeSize = .large, direction: LayoutDirection = .leftToRight) throws -> Drawn {
        let seen = Seen()
        var problems: [ComposedTreeProblem] = []
        let catalog = try OuroScreenCatalog(parts: .parse(Data(#"{"App.Tile":{"description":"A square.","props":{}}}"#.utf8)))
        let tile = OuroScreenComponent { part in
            Color.red.frame(width: 120, height: 120)
                .background(GeometryReader { place in
                    let _ = seen.tiles[part.node.id] = place.frame(in: .named("page"))
                    Color.clear
                })
        }
        let page = OuroScreen(tree, catalog: catalog, components: ["App.Tile": tile]) { _ in tree } onProblems: { problems = $0 }
            .frame(width: width, alignment: .leading)
            .overlayPreferenceValue(Text.LayoutKey.self) { texts in
                GeometryReader { place in
                    let _ = seen.texts = texts.map { (place[$0.origin], $0.layout) }
                    Color.clear
                }
            }
            .coordinateSpace(.named("page"))
            .environment(\.dynamicTypeSize, text)
            .environment(\.layoutDirection, direction)
            .ouroTheme(.pearl)
        var drawn = Drawn(image: try #require(ImageRenderer(content: page).cgImage))
        #expect(problems.isEmpty, "\(problems)")
        drawn.tiles = seen.tiles
        let worded = Self.worded(tree)
        try #require(seen.texts.count == worded.count, "\(seen.texts.count) pieces of words for \(worded)")
        for (part, text) in zip(worded, seen.texts) {
            let first = try #require(text.layout.joined().flatMap(\.characterIndices).min())
            drawn.lines[part.id, default: []] += text.layout.map { Self.box($0, of: part.words, from: first).offsetBy(dx: text.at.x, dy: text.at.y) }
            if text.layout.isTruncated { drawn.cutShort.append(part.id) }
        }
        return drawn
    }

    /// Where a line's words are, without the space it wraps at, which SwiftUI counts in the line but doesn't centre.
    private static func box(_ line: Text.Layout.Line, of words: String, from first: Text.Layout.CharacterIndex) -> CGRect {
        let characters = Array(words.utf16)
        return line.reduce(CGRect.null) { box, run in
            zip(run, run.characterIndices).reduce(box) { box, glyph in
                characters[first.distance(to: glyph.1)] == 32 ? box : box.union(glyph.0.typographicBounds.rect)
            }
        }
    }

    /// Each piece of words the tree draws, in its order, with the id of its part.
    private static func worded(_ node: ComposedNode) -> [(id: String, words: String)] {
        let own: [(id: String, words: String)] = switch node.component {
        case "Heading", "Text": [(node.id, node.text("text"))]
        case "Screen.Button": [(node.id, node.text("label"))]
        case "List": (node.props["items"]?.array ?? []).compactMap(\.string).flatMap { [(node.id, "•"), (node.id, $0)] }
        default: []
        }
        return own + node.children.flatMap(worded)
    }

    private static func standIn(_ node: ComposedNode) -> ComposedNode {
        let children = node.children.map(standIn)
        return switch node.component {
        case "Screen.Page": ComposedNode(id: node.id, component: "Stack", props: [:], children: children)
        case "Screen.Picture", "App.Tile": ComposedNode(id: node.id, component: "App.Tile", props: [:])
        default: ComposedNode(id: node.id, component: node.component, props: node.props, children: children)
        }
    }

    private static func find(_ id: String, in node: ComposedNode) -> ComposedNode? {
        node.id == id ? node : node.children.lazy.compactMap { find(id, in: $0) }.first
    }

    @Test func theCasesAreThere() { #expect(Self.cases.count >= 6) }

    @Test(arguments: cases) func aCentredPage(_ c: Case) throws {
        let name = try #require(c.json["screen"]?.string), screen = try #require(Self.file["screens"]?[name])
        let tree = Self.standIn(try ComposedNode(json: screen))
        let width = CGFloat(try #require(c.json["width"]?.number)), isLargest = c.json["text"]?.string == "largest", fromRight = c.json["direction"]?.string == "rtl"
        let drawn = try draw(tree, width: width, text: isLargest ? .accessibility5 : .large, direction: fromRight ? .rightToLeft : .leftToRight)
        #expect(drawn.cutShort.isEmpty, "cut short: \(drawn.cutShort)")

        for id in c.ids("centered") {
            let boxes = drawn.boxes(id)
            #expect(!boxes.isEmpty, "\(id) isn't drawn")
            for box in boxes { #expect(abs(box.midX - width / 2) <= 1 && box.minX >= -0.5 && box.maxX <= width + 0.5, "\(id): \(box) in \(width)") }
        }
        for id in c.ids("starts") {
            let part = try #require(Self.find(id, in: tree)), lines = drawn.boxes(part.id)
            let inset = lines.first.map { fromRight ? width - $0.maxX : $0.minX } ?? -1
            // In a card the words start after its padding.
            let isInCard = c.ids("fills").compactMap { Self.find($0, in: tree) }.contains { $0.component == "Card" && Self.find(id, in: $0) != nil }
            #expect(isInCard ? inset > 4 && inset <= 24 : abs(inset) <= 1, "\(id) starts \(inset) in")
            for line in lines { #expect(abs((fromRight ? width - line.maxX : line.minX) - inset) <= 1, "\(id): \(lines)") }
        }
        // A Stack draws nothing, so its words show where it starts.
        for card in c.ids("fills").compactMap({ Self.find($0, in: tree) }) where card.component == "Card" {
            let words = try #require(Self.worded(card).first?.id), line = try #require(drawn.boxes(words).first)
            let ink = try drawn.ink(at: line.midY)
            #expect(ink.lowerBound <= 1 && ink.upperBound >= Int(width) - 2, "\(card.id) goes from \(ink)")
        }
        for id in c.ids("wraps") where !isLargest || Self.scalesText {
            let count = drawn.boxes(id).count
            #expect(count >= 2, "\(id) is on \(count) line")
        }
        #expect(drawn.lines.values.joined().allSatisfy { isLargest || $0.width <= 560 })
    }

    /// A Mac's text has one size.
    private static var scalesText: Bool {
        #if os(macOS)
        false
        #else
        true
        #endif
    }

    private func part(_ id: String, _ component: String, _ props: A2UIObject = [:], _ children: [ComposedNode] = []) -> ComposedNode {
        ComposedNode(id: id, component: component, props: props, children: children)
    }

    @Test func aGroupWithNothingInItLeavesNoGap() throws {
        let first = part("first", "Text", ["text": .string("First")]), last = part("last", "Text", ["text": .string("Last")])
        let without = try draw(part("page", "Stack", [:], [first, last]), width: 320)
        for empty in [part("none", "Screen.Centered"), part("none", "Screen.Centered", [:], [part("inner", "Screen.Centered")])] {
            let with = try draw(part("page", "Stack", [:], [first, empty, last]), width: 320)
            #expect(with.lines == without.lines)
        }
    }

    /// What a Stack in it, or a list, holds starts where it would anywhere else.
    @Test func aListInItStartsWhereItWould() throws {
        let list = part("list", "List", ["items": .array([.string("Eggs")])])
        func lines(_ holder: String) throws -> [CGRect] { try draw(part("page", holder, [:], [list]), width: 320).boxes("list") }
        let centred = try lines("Screen.Centered")
        #expect(centred.count == 2)
        #expect(try centred == lines("Stack"))
    }
}
