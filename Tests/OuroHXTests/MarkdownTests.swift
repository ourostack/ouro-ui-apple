import Foundation
@testable import OuroHX
import SwiftUI
import Testing

/// What a block shows, for comparing: its kind, then its words.
private func shown(_ block: OuroMarkdownBlock) -> String {
    func words(_ text: AttributedString) -> String { String(text.characters) }
    func all(_ blocks: [OuroMarkdownBlock]) -> String { blocks.map(shown).joined(separator: ", ") }
    return switch block {
    case .paragraph(let text): "p(\(words(text)))"
    case .heading(let level, let text): "h\(level)(\(words(text)))"
    case .list(let start, let items): "\(start.map { "from \($0)" } ?? "bullets")[\(items.map(all).joined(separator: " | "))]"
    case .quote(let blocks): "quote[\(all(blocks))]"
    case .code(let code): "code(\(code))"
    case .rule: "rule"
    case .table(_, let rows): "table[\(rows.map { $0.map(words).joined(separator: "/") }.joined(separator: " | "))]"
    }
}

private func read(_ markdown: String) -> [String] { OuroMarkdownBlock.read(markdown).map(shown) }

@Suite struct OuroMarkdownTests {
    @Test func readsEveryBlock() {
        #expect(read("# Done\n\nTwo **Macs**\n\n---\n\n> Quoted\n\n## Next") == ["h1(Done)", "p(Two Macs)", "rule", "quote[p(Quoted)]", "h2(Next)"])
        #expect(read("- one\n- two\n  - under two\n\n3. three\n4. four") == ["bullets[p(one) | p(two), bullets[p(under two)]]", "from 3[p(three) | p(four)]"])
        #expect(read("```sh\nls -la\n  # **not bold**\n```") == ["code(ls -la\n  # **not bold**)"])
        #expect(read("| Mac | Free |\n|---|--:|\n| Studio | 412 GB |\n| Garage | |") == ["table[Mac/Free | Studio/412 GB | Garage/]"])
    }

    @Test func keepsWordsThatAreNotMarkdownAsTheyStand() {
        #expect(read("Is 2 * 3 * 4 = 24? snake_case_name, ~40 GB, $5") == ["p(Is 2 * 3 * 4 = 24? snake_case_name, ~40 GB, $5)"])
        #expect(read("") == [])
        #expect(read("```\nstill arriving") == ["code(still arriving)"])
        let html = read("Hello <b>there</b>\n\n<script>alert(1)</script>").joined()
        #expect(html.contains("<b>there</b>") && html.contains("<script>alert(1)</script>"), "HTML shows as text: \(html)")
    }

    @Test func opensOnlyWebAndMailAddresses() {
        func links(_ markdown: String) -> [String] {
            OuroMarkdownBlock.read(markdown).flatMap { block -> [String] in
                guard case .paragraph(let text) = block else { return [] }
                return text.runs.compactMap { $0.link?.absoluteString }
            }
        }
        #expect(links("[a](https://ouro.bot) [b](mailto:a@ouro.bot)") == ["https://ouro.bot", "mailto:a@ouro.bot"])
        #expect(links("[a](javascript:alert) [b](file:///etc/hosts) [c](tel:911) [d](/api/do)") == [])
        #expect(links("![a chart](https://ouro.bot/chart.png)") == ["https://ouro.bot/chart.png"])
        #expect(read("![a chart](https://ouro.bot/chart.png)") == ["p(a chart)"])
    }

    @Test func readsDeepNesting() {
        #expect(read(String(repeating: "> ", count: 500) + "deep").joined().contains("deep"))
    }

    @Test func everyThemeAndModeReadsAtContrast() {
        for name in OuroThemeName.allCases {
            for scheme in [ColorScheme.light, .dark] {
                for contrast in [ColorSchemeContrast.standard, .increased] {
                    let p = OuroMarkdownPalette(style: OuroHXStyle(theme: OuroTokens.theme(name), scheme: scheme, contrast: contrast))
                    let least: Double = contrast == .increased ? 7 : 5
                    for (label, on) in [(p.body, p.surface), (p.link, p.surface), (p.quote, p.surface), (p.codeLabel, p.codeFill)] {
                        #expect(OuroColor.contrastRatio(label, on) >= least, "\(name) \(scheme) \(contrast)")
                    }
                }
            }
        }
    }

    @Test func aWideTableFadesOnlyWhereItHidesSomething() {
        typealias Fade = OuroFadesWhereMore
        #expect(Fade.more(offset: 0, width: 300, content: 300) == .init(), "it fits")
        #expect(Fade.more(offset: 0, width: 300, content: 420) == .init(right: true), "more to the right")
        #expect(Fade.more(offset: 60, width: 300, content: 420) == .init(left: true, right: true), "more on both sides")
        #expect(Fade.more(offset: 120, width: 300, content: 420) == .init(left: true), "at its end")
        #expect(Fade.more(offset: -20, width: 300, content: 300) == .init(right: true), "pulled past its start, its end is out of sight")
    }
}
