import Foundation
@testable import OuroA2UI
import OuroHX
import SwiftUI
import Testing

/// Core's `centered` cases (`screens.cases.json`), measured on what `OuroScreen` draws: the middle of each part and of every
/// line of words, within a point. They run here on a Mac, and on an iPhone in the OuroAppExample project, where the text
/// sizes are an iPhone's.
///
/// A vertical Stack stands in for the page, whose bar and margins aren't what these measure, and a tile for its picture, which
/// this kit doesn't have yet.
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

    /// Where each part with words, each button and each tile is drawn, from the page's left edge.
    private struct Drawn {
        var lines: [String: [CGRect]] = [:]
        /// Each button and each tile.
        var whole: [String: CGRect] = [:]
        var cutShort: [String] = []
        let picture: Picture

        /// A part's lines, or the one box of a button or a tile.
        func boxes(_ id: String) -> [CGRect] { lines[id] ?? whole[id].map { [$0] } ?? [] }
    }

    /// The page as drawn, two pixels to a point.
    private struct Picture {
        static let scale: CGFloat = 2
        let width: Int, height: Int
        private let pixels: [UInt8]

        init(_ image: CGImage) throws {
            (width, height) = (image.width, image.height)
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            let context = try #require(CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                                 space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            self.pixels = pixels
        }

        var inked: Int { stride(from: 3, to: pixels.count, by: 4).count { pixels[$0] > 0 } }

        /// From where to where something is drawn, in the row at `y`.
        func ink(at y: CGFloat) throws -> ClosedRange<CGFloat> {
            let row = Int(y * Self.scale)
            let inked = (0..<width).filter { pixels[(row * width + $0) * 4 + 3] > 0 }
            let first = try #require(inked.first), last = try #require(inked.last)
            return CGFloat(first) / Self.scale...CGFloat(last + 1) / Self.scale
        }

        /// The box around every pixel that has another colour in `other`. Two pictures of one page can differ by 1 of 255.
        func difference(from other: Picture) throws -> CGRect {
            try #require(width == other.width && height == other.height)
            var box = CGRect.null
            for y in 0..<height {
                for x in 0..<width {
                    let at = (y * width + x) * 4
                    if (at..<at + 4).contains(where: { abs(Int(pixels[$0]) - Int(other.pixels[$0])) > 8 }) { box = box.union(CGRect(x: x, y: y, width: 1, height: 1)) }
                }
            }
            return box.isNull ? box : box.applying(CGAffineTransform(scaleX: 1 / Self.scale, y: 1 / Self.scale))
        }

        /// The top left corner of each mark ``Marks`` painted, by its number.
        func marks(_ count: Int) -> [Int: CGPoint] {
            var corners: [Int: (x: Int, y: Int)] = [:]
            for y in 0..<height {
                for x in 0..<width {
                    let at = (y * width + x) * 4
                    guard pixels[at + 3] == 255, pixels[at + 1] > 247 else { continue }
                    let number = (Int(pixels[at]) + 8) / 17 * 16 + (Int(pixels[at + 2]) + 8) / 17
                    guard number < count else { continue }
                    let corner = corners[number] ?? (x, y)
                    corners[number] = (min(corner.x, x), min(corner.y, y))
                }
            }
            return corners.mapValues { CGPoint(x: CGFloat($0.x) / Self.scale, y: CGFloat($0.y) / Self.scale) }
        }
    }

    /// Paints a mark where each piece of words starts, in a colour that is its number, in place of the words. A button is
    /// found by ``button(_:in:as:)`` instead.
    private struct Marks: TextRenderer {
        let seen: Seen

        func draw(layout: Text.Layout, in context: inout GraphicsContext) {
            let number = seen.layouts.count
            seen.layouts.append(layout)
            let colour = Color(.sRGB, red: Double(number / 16 * 17) / 255, green: 1, blue: Double(number % 16 * 17) / 255)
            context.fill(Path(CGRect(x: 0, y: 0, width: 4, height: 4)), with: .color(colour))
        }
    }

    private final class Seen {
        var layouts: [Text.Layout] = []
        var tiles: [String: CGRect] = [:]
    }

    private struct Look {
        var width: CGFloat
        var text = DynamicTypeSize.large
        var direction = LayoutDirection.leftToRight
    }

    /// The page with its words, or with marks in their place.
    private func picture(_ tree: ComposedNode, _ look: Look, marks: Bool, seen: Seen = Seen()) throws -> Picture {
        var problems: [ComposedTreeProblem] = []
        let catalog = try OuroScreenCatalog(parts: .parse(Data(#"{"App.Tile":{"description":"A square.","props":{}}}"#.utf8)))
        let tile = OuroScreenComponent { part in
            Color.red.frame(width: 120, height: 120)
                .background(GeometryReader { place in
                    let _ = seen.tiles[part.node.id] = place.frame(in: .named("page"))
                    Color.clear
                })
        }
        let screen = OuroScreen(tree, catalog: catalog, components: ["App.Tile": tile]) { _ in tree } onProblems: { problems = $0 }
            .frame(width: look.width, alignment: .leading)
        let page = Group { if marks { screen.textRenderer(Marks(seen: seen)) } else { screen } }
            .coordinateSpace(.named("page"))
            .environment(\.dynamicTypeSize, look.text)
            .environment(\.layoutDirection, look.direction)
            .ouroTheme(.pearl)
        let picture = try Picture(Self.drawInWindow(page))
        #expect(problems.isEmpty, "\(problems)")
        return picture
    }

    /// The view as a window draws it. On CI's macOS 26, a screen's button didn't show in `ImageRenderer`'s picture: nothing in it
    /// changed with the button's colour (https://github.com/ourostack/ouro-ui-apple/actions/runs/53309001096).
    private static func drawInWindow(_ view: some View) throws -> CGImage {
        #if os(macOS)
        let host = NSHostingView(rootView: view.environment(\.colorScheme, .light))
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.colorSpace = .sRGB
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        let size = host.bounds.size
        let drawn = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int((size.width * Picture.scale).rounded()), pixelsHigh: Int((size.height * Picture.scale).rounded()),
                                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?
            .retagging(with: .sRGB))
        drawn.size = size
        host.cacheDisplay(in: host.bounds, to: drawn)
        return try #require(drawn.cgImage)
        #else
        let host = UIHostingController(rootView: view.environment(\.colorScheme, .light))
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        let size = host.sizeThatFits(in: CGSize(width: CGFloat.infinity, height: .infinity))
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        host.view.frame = window.bounds
        host.view.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque, format.preferredRange) = (Picture.scale, false, .standard)
        let drawn = UIGraphicsImageRenderer(size: size, format: format).image { _ in host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true) }
        return try #require(drawn.cgImage)
        #endif
    }

    /// Where a button is: what changes on the page when only its fill does. It's drawn solid for this, which puts the same room at both
    /// its sides.
    private func button(_ id: String, in tree: ComposedNode, as look: Look) throws -> CGRect {
        func filled(_ tone: String, _ node: ComposedNode) -> ComposedNode {
            var props = node.props
            if node.id == id { (props["variant"], props["tone"]) = (.string("solid"), .string(tone)) }
            return ComposedNode(id: node.id, component: node.component, props: props, children: node.children.map { filled(tone, $0) })
        }
        let drawn = try picture(filled("primary", tree), look, marks: false)
        let box = try drawn.difference(from: picture(filled("destructive", tree), look, marks: false))
        try #require(!box.isNull, "\(id) isn't drawn: \(drawn.inked) of \(drawn.width) × \(drawn.height) pixels have something on them")
        return box
    }

    private func draw(_ tree: ComposedNode, _ look: Look) throws -> Drawn {
        let seen = Seen()
        var drawn = Drawn(picture: try picture(tree, look, marks: true, seen: seen))
        drawn.whole = seen.tiles
        var buttons: [CGRect] = []
        for part in Self.buttons(tree) {
            let box = try button(part.id, in: tree, as: look)
            buttons.append(box)
            drawn.whole[part.id] = box
            // On a page with room to spare it's as large, so its words are whole.
            var roomy = look
            roomy.width = 2000
            let alone = try button(part.id, in: part, as: roomy)
            if abs(alone.width - box.width) > 1 || abs(alone.height - box.height) > 1 { drawn.cutShort.append(part.id) }
        }
        let worded = Self.worded(tree)
        try #require(seen.layouts.count < 128)
        // Down the page, and along a list's row from its bullet. A button's own words are in its box.
        var texts: [(at: CGPoint, layout: Text.Layout)] = drawn.picture.marks(seen.layouts.count).map { ($0.value, seen.layouts[$0.key]) }
            .filter { text in !buttons.contains { $0.contains(text.0) } }
        texts.sort { one, other in abs(one.at.y - other.at.y) < 4 ? one.at.x < other.at.x : one.at.y < other.at.y }
        try #require(texts.count == worded.count, "\(texts.count) pieces of words for \(worded)")
        for (part, text) in zip(worded, texts) {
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

    private static func buttons(_ node: ComposedNode) -> [ComposedNode] {
        (node.component == "Screen.Button" ? [node] : []) + node.children.flatMap(buttons)
    }

    /// Each piece of words the tree draws, in its order, with the id of its part. A button's aren't here.
    private static func worded(_ node: ComposedNode) -> [(id: String, words: String)] {
        let own: [(id: String, words: String)] = switch node.component {
        case "Heading", "Text": [(node.id, node.text("text"))]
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
        let drawn = try draw(tree, Look(width: width, text: isLargest ? .accessibility5 : .large, direction: fromRight ? .rightToLeft : .leftToRight))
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
            let ink = try drawn.picture.ink(at: line.midY)
            #expect(ink.lowerBound <= 1 && ink.upperBound >= width - 1, "\(card.id) goes from \(ink)")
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
        let without = try draw(part("page", "Stack", [:], [first, last]), Look(width: 320))
        for empty in [part("none", "Screen.Centered"), part("none", "Screen.Centered", [:], [part("inner", "Screen.Centered")])] {
            let with = try draw(part("page", "Stack", [:], [first, empty, last]), Look(width: 320))
            #expect(with.lines == without.lines)
        }
    }

    @Test func aRowWithAnEmptyGroupIsAsTallAsOneWithout() throws {
        func height(_ props: A2UIObject, _ children: [ComposedNode]) throws -> Int {
            var props = props
            props["title"] = .string("Eggs")
            return try picture(part("row", "Screen.Item", props, children), Look(width: 320), marks: false).height
        }
        let empty = part("none", "Screen.Centered"), without = try height([:], [])
        for props in [[:], ["media": .string("none")], ["actions": .array([.string("none")])]] as [A2UIObject] {
            #expect(try height(props, [empty]) == without, "\(props)")
        }
    }

    /// What a Stack in it, or a list, holds starts where it would anywhere else.
    @Test func aListInItStartsWhereItWould() throws {
        let list = part("list", "List", ["items": .array([.string("Eggs")])])
        func lines(_ holder: String) throws -> [CGRect] { try draw(part("page", holder, [:], [list]), Look(width: 320)).boxes("list") }
        let centred = try lines("Screen.Centered")
        #expect(centred.count == 2)
        #expect(try centred == lines("Stack"))
    }
}
