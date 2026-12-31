public import SwiftUI

/// The resolved colours of a reply's Markdown as seen, on the page. Its links and the words in a quote read at 5:1 on the
/// page and code at 5:1 on its own fill (7:1 under increased contrast), core claim `contrast.text`; the lines beside a
/// quote and across a table only decorate. Code's fill is a tint of the words' colour, so it suits a page that isn't the
/// theme's own.
public struct OuroMarkdownPalette: Sendable {
    public var body: Color.Resolved
    public var link: Color.Resolved
    public var quote: Color.Resolved
    public var codeFill: Color.Resolved
    public var codeLabel: Color.Resolved
    public var surface: Color.Resolved
    static let codeTint = 0.08
    static let lineTint = 0.2

    public init(style: OuroHXStyle) {
        let c = style.colors
        surface = OuroInk.r(c.background)
        body = OuroInk.readable(OuroInk.r(c.foreground), on: surface, style)
        link = OuroInk.readable(OuroInk.r(c.primary), on: surface, style)
        quote = OuroInk.readable(OuroInk.r(c.mutedForeground), on: surface, style)
        codeFill = OuroInk.tint(body, over: surface, Self.codeTint)
        codeLabel = OuroInk.readable(OuroInk.r(c.foreground), on: codeFill, style)
    }
}

/// One block of an agent's Markdown, as web's `MarkdownBlock`.
enum OuroMarkdownBlock: Equatable {
    case paragraph(AttributedString)
    case heading(Int, AttributedString)
    /// Each item's blocks, numbered from `start`, or with bullets when it is nil.
    case list(start: Int?, [[OuroMarkdownBlock]])
    case quote([OuroMarkdownBlock])
    case code(String)
    case rule
    /// The header, then each row, every one as wide as `columns`.
    case table(columns: [PresentationIntent.TableColumn.Alignment], [[AttributedString]])

    private struct Leaf { var path: [PresentationIntent.IntentType], text: AttributedString }
    /// Blocks nested deeper than this stay on their last level.
    private static let deepest = 32

    /// Reads Markdown with Foundation's own parser: CommonMark with GitHub's tables. HTML stays text, and text it can't
    /// read is one paragraph as it stands.
    static func read(_ markdown: String) -> [Self] {
        guard let text = try? AttributedString(markdown: markdown, options: .init(allowsExtendedAttributes: false, interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)) else {
            return [.paragraph(AttributedString(markdown))]
        }
        return blocks(text.runs.map { Leaf(path: Array(($0.presentationIntent?.components ?? []).reversed().prefix(deepest)), text: safe(AttributedString(text[$0.range]))) }, at: 0)
    }

    /// A link opens only a web or mail address, as on web; an image is its words, linked to it, and is never fetched.
    private static func safe(_ text: AttributedString) -> AttributedString {
        var text = text
        let to = text.runs.first.flatMap { $0.link ?? $0.imageURL }
        text.imageURL = nil
        text.presentationIntent = nil
        text.link = to.flatMap { ["http", "https", "mailto"].contains($0.scheme?.lowercased()) ? $0 : nil }
        return text
    }

    /// Leaves side by side under the same block at this depth, in order.
    private static func grouped(_ leaves: [Leaf], at depth: Int) -> [[Leaf]] {
        leaves.reduce(into: []) { groups, leaf in
            if let last = groups.last?.last, let was = last.path.dropFirst(depth).first, was.identity == leaf.path.dropFirst(depth).first?.identity {
                groups[groups.count - 1].append(leaf)
            } else {
                groups.append([leaf])
            }
        }
    }

    private static func joined(_ leaves: [Leaf]) -> AttributedString { leaves.reduce(into: AttributedString()) { $0 += $1.text } }

    private static func blocks(_ leaves: [Leaf], at depth: Int) -> [Self] {
        grouped(leaves, at: depth).map { group in
            guard let block = group[0].path.dropFirst(depth).first else { return .paragraph(joined(group)) }
            switch block.kind {
            case .header(let level): return .heading(level, joined(group))
            case .orderedList, .unorderedList:
                let items = grouped(group, at: depth + 1)
                var start: Int?
                if case .orderedList = block.kind {
                    start = 1
                    if case .listItem(let first)? = group[0].path.dropFirst(depth + 1).first?.kind { start = first }
                }
                return .list(start: start, items.map { blocks($0, at: depth + 2) })
            case .blockQuote: return .quote(blocks(group, at: depth + 1))
            case .codeBlock: return .code(String(joined(group).characters).trimmingCharacters(in: .newlines))
            case .thematicBreak: return .rule
            case .table(let columns):
                return .table(columns: columns.map(\.alignment), grouped(group, at: depth + 1).map { row in
                    var cells = columns.map { _ in AttributedString() } // an empty cell has no text to read
                    for leaf in row {
                        if case .tableCell(let column)? = leaf.path.dropFirst(depth + 2).first?.kind, cells.indices.contains(column) { cells[column] += leaf.text }
                    }
                    return cells
                })
            default: return .paragraph(joined(group))
            }
        }
    }
}

/// Ouro HX's Markdown: an agent's reply, written in Markdown, web's `Markdown`.
///
/// ```swift
/// OuroMessage(role: .assistant, name: "Ouro") { OuroMarkdown(reply.text) }
/// ```
///
/// Headings, paragraphs, lists, quotes, tables, rules and fenced code with a Copy button, and bold, italic, strikethrough,
/// inline code and links inside them. It takes the size of the text around it. HTML shows as text, a link opens only an
/// `http:`, `https:` or `mailto:` address, and an image is its words as a link, so a reply never fetches or runs anything.
/// Long lines of code wrap, and a table too wide for the message scrolls sideways in place, and
/// fades at the edge that hides more of it. Use `Text` for the app's own words and for what the
/// person typed, which should show as they typed it.
public struct OuroMarkdown: View {
    private let blocks: [OuroMarkdownBlock]
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    public init(_ markdown: String) { blocks = OuroMarkdownBlock.read(markdown) }

    public var body: some View {
        OuroMarkdownBlocks(blocks: blocks, palette: OuroMarkdownPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast)))
    }
}

private struct OuroMarkdownBlocks: View {
    let blocks: [OuroMarkdownBlock]
    let palette: OuroMarkdownPalette
    var spacing: CGFloat = 12
    @Environment(\.ouroTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { draw($1) }
        }
    }

    // Lists and quotes hold blocks themselves, so a type would name itself.
    private func draw(_ block: OuroMarkdownBlock) -> AnyView {
        switch block {
        case .paragraph(let text): AnyView(words(text))
        case .heading(let level, let text):
            AnyView(words(text).font(level == 1 ? .title3 : nil).fontWeight(.semibold).padding(.top, 4).accessibilityAddTraits(.isHeader))
        case .list(let start, let items):
            AnyView(Grid(alignment: .topLeading, horizontalSpacing: 8, verticalSpacing: 6) {
                ForEach(Array(items.enumerated()), id: \.offset) { offset, item in
                    GridRow {
                        Text(verbatim: start.map { "\($0 + offset)." } ?? "•").monospacedDigit().gridColumnAlignment(.trailing)
                        OuroMarkdownBlocks(blocks: item, palette: palette, spacing: 6)
                    }
                    .accessibilityElement(children: .combine)
                }
            })
        case .quote(let blocks):
            AnyView(OuroMarkdownBlocks(blocks: blocks, palette: palette)
                .foregroundStyle(Color(palette.quote))
                .padding(.leading, 14)
                .overlay(alignment: .leading) { Color(palette.body).opacity(OuroMarkdownPalette.lineTint).frame(width: 2) })
        case .code(let code): AnyView(OuroMarkdownCode(code: code, palette: palette))
        case .rule: AnyView(Color(palette.body).opacity(OuroMarkdownPalette.lineTint).frame(height: 1).accessibilityHidden(true))
        case .table(let columns, let rows):
            // One view at every text size: swapping in a second one for a wide table loses VoiceOver's place in it.
            AnyView(ScrollView(.horizontal) { table(columns, rows) }.scrollBounceBehavior(.basedOnSize, axes: .horizontal).scrollIndicators(.hidden).modifier(OuroFadesWhereMore()))
        }
    }

    private func words(_ text: AttributedString) -> some View {
        var text = text
        for run in text.runs {
            if run.link != nil {
                text[run.range].foregroundColor = Color(palette.link)
                text[run.range].underlineStyle = .single
            } else if run.inlinePresentationIntent?.contains(.code) == true {
                text[run.range].foregroundColor = Color(palette.codeLabel)
                text[run.range].backgroundColor = Color(palette.body).opacity(OuroMarkdownPalette.codeTint)
            }
        }
        return OuroLinkedText(text).tint(Color(palette.link)).fixedSize(horizontal: false, vertical: true)
    }

    private func table(_ columns: [PresentationIntent.TableColumn.Alignment], _ rows: [[AttributedString]]) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 8) {
            ForEach(Array(rows.enumerated()), id: \.offset) { offset, row in
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { column, cell in
                        OuroMarkdownCell { words(cell).fontWeight(offset == 0 ? .semibold : nil) }
                            .gridColumnAlignment(columns[column] == .right ? .trailing : columns[column] == .center ? .center : .leading)
                    }
                }
                if offset < rows.count - 1 { Color(palette.body).opacity(OuroMarkdownPalette.lineTint).frame(height: 1).gridCellUnsizedAxes(.horizontal).accessibilityHidden(true) }
            }
        }
    }
}

/// Words with links in them. On a Mac each link is a stop for Tab, in reading order, and Return opens it.
private struct OuroLinkedText: View {
    let text: AttributedString
    init(_ text: AttributedString) { self.text = text }

    #if os(macOS)
    @Environment(\.openURL) private var openURL

    private struct Mark: TextAttribute { let link: Int }

    /// The words in pieces, each link one piece however its own words are styled.
    private var pieces: [(range: Range<AttributedString.Index>, link: URL?)] { text.runs[\.link].map { ($0.1, $0.0) } }

    var body: some View {
        let pieces = pieces
        if pieces.contains(where: { $0.link != nil }) {
            pieces.enumerated().reduce(Text(verbatim: "")) { words, piece in
                let next = Text(AttributedString(text[piece.element.range]))
                return Text("\(words)\(piece.element.link == nil ? next : next.customAttribute(Mark(link: piece.offset)))")
            }
            .backgroundPreferenceValue(Text.LayoutKey.self) { layouts in
                GeometryReader { space in
                    let lines = Self.lines(layouts, in: space)
                    ForEach(pieces.indices.filter { lines[$0] != nil }, id: \.self) { index in
                        if let url = pieces[index].link, let lines = lines[index] {
                            let whole = lines.dropFirst().reduce(lines[0]) { $0.union($1) }
                            OuroLinkRing(lines: lines.map { $0.offsetBy(dx: -whole.minX, dy: -whole.minY) })
                                .frame(width: whole.width, height: whole.height)
                                .ouroKeyStop(.none, keys: [.return]) { openURL(url) }
                                .position(x: whole.midX, y: whole.midY)
                        }
                    }
                }
            }
        } else {
            Text(text)
        }
    }

    /// Where each link's words are, line by line.
    private static func lines(_ layouts: Text.LayoutKey.Value, in space: GeometryProxy) -> [Int: [CGRect]] {
        var found: [Int: [CGRect]] = [:]
        for text in layouts {
            let origin = space[text.origin]
            for line in text.layout {
                var here: [Int: CGRect] = [:]
                for run in line {
                    guard let link = run[Mark.self]?.link else { continue }
                    let words = run.typographicBounds.rect.offsetBy(dx: origin.x, dy: origin.y)
                    here[link] = here[link]?.union(words) ?? words
                }
                for (link, words) in here { found[link, default: []].append(words) }
            }
        }
        return found
    }
    #else
    var body: some View { Text(text) }
    #endif
}

#if os(macOS)
/// The ring around a link that has the keyboard, one for each line it is on.
private struct OuroLinkRing: View {
    let lines: [CGRect]
    @Environment(\.ouroStopFocused) private var focused

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if ouroShowsRing(focused: focused) {
                ForEach(lines.indices, id: \.self) { index in
                    OuroKeyStop.Ring(ring: .around(2))
                        .frame(width: lines[index].width, height: lines[index].height)
                        .offset(x: lines[index].minX, y: lines[index].minY)
                }
            }
        }
    }
}
#endif

/// Fades the edge a sideways scroll has more behind. Cut off in the middle of a word, it looked broken (Housesitter, 2026-12-25).
struct OuroFadesWhereMore: ViewModifier {
    struct More: Equatable { var left = false, right = false }
    @State private var more = More()

    /// Whether anything is out of sight on each side. Half a point is rounding, not words.
    static func more(offset: CGFloat, width: CGFloat, content: CGFloat) -> More { More(left: offset > 0.5, right: content - width - offset > 0.5) }

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: More.self) { Self.more(offset: $0.contentOffset.x, width: $0.containerSize.width, content: $0.contentSize.width) } action: { _, now in more = now }
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(more.left ? 0 : 1), .black], startPoint: .leading, endPoint: .trailing).frame(width: 32)
                    Color.black
                    LinearGradient(colors: [.black, .black.opacity(more.right ? 0 : 1)], startPoint: .leading, endPoint: .trailing).frame(width: 32)
                }
                .environment(\.layoutDirection, .leftToRight) // the sides are the screen's, whichever way the words run
            }
    }
}

/// A table's cell is as wide as its words, up to a comfortable line, and then wraps. A frame can't: it measures the unwrapped line's height.
private struct OuroMarkdownCell: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first.map { $0.sizeThatFits(ProposedViewSize(width: min($0.sizeThatFits(.unspecified).width, 220), height: nil)) } ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}

/// Fenced code, in its own box. A long line wraps, so a phone shows all of it, and Copy gives it back as written.
private struct OuroMarkdownCode: View {
    let code: String
    let palette: OuroMarkdownPalette
    @State private var copies = 0
    @State private var copied = false
    @Environment(\.ouroTheme) private var theme

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Text(verbatim: code)
                .font(.system(.callout, design: .monospaced))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
                .padding(.leading, 12)
            Button(action: copy) {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.footnote.weight(.semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .styled(.ouroPress)
            .ouroKeyStop(.control, copy)
            .accessibilityLabel(Text(copied ? "Copied" : "Copy code"))
        }
        .foregroundStyle(Color(palette.codeLabel))
        .background(Color(palette.body).opacity(OuroMarkdownPalette.codeTint), in: RoundedRectangle(cornerRadius: theme.radius(.md), style: .continuous))
        .task(id: copies) {
            copied = copies > 0
            guard copied, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            copied = false
        }
    }

    private func copy() {
        #if canImport(UIKit)
        UIPasteboard.general.string = code
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
        #endif
        copies += 1
        OuroAnnounce.post("Copied", priority: .default)
    }
}
