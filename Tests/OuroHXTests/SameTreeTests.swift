import Foundation
import OuroHX
import OuroHXTesting
import Testing

/// Ouro HX's theme rule (ouro-ui-core's `standard/hx/same-tree.md`, the claim `theme.same-tree`): `OuroSameTree`, the
/// Swift port of core's comparison, passes every case in core's `same-tree.cases.json`, vendored in `Specs/` and pinned
/// by hash in `core-provenance.json`, and says each difference in core's words. Ported from core's
/// `test/same-tree.test.mts`. The gallery's `testEveryPageReadsTheSameTreeInEveryTheme` runs it on every page.
@Suite struct SameTreeTests {
    typealias Node = OuroSameTree.Node

    static let cases = "Tests/OuroHXTests/Specs/same-tree.cases.json"
    static let tokens = "Sources/OuroHX/Tokens/OuroTokens.swift"
    static let url = Bundle.module.url(forResource: "Specs", withExtension: nil)!.appending(path: "same-tree.cases.json")

    static func vector() throws -> OuroSameTree.Cases {
        try JSONDecoder().decode(OuroSameTree.Cases.self, from: Data(contentsOf: url))
    }

    @Test func everyCaseGivesItsDifferences() throws {
        let vector = try Self.vector()
        #expect(vector.cases.count >= 20)
        for c in vector.cases {
            #expect(OuroSameTree.treeDifferences(OuroSameTree.caseReadings(c)) == c.differences, Comment(rawValue: c.why))
        }
    }

    @Test func aCasesReadingsAreItsTreeUnderEverySettingButTheMissingAndChangedOnesThenAnyOtherItChanges() {
        let tree = [Node(role: "button", name: "Send", actions: ["press"], focus: 1)]
        let renamed = [Node(role: "button", name: "Post", actions: ["press"], focus: 1)]
        let readings = OuroSameTree.caseReadings(OuroSameTree.Case(
            why: "", tree: tree, changes: ["chart-dark": renamed, "coral-light-contrast": renamed], missing: ["abyss-light"]
        ))
        #expect(Set(readings.keys) == Set(OuroSameTree.settings.filter { $0 != "abyss-light" } + ["coral-light-contrast"]))
        #expect(readings["chart-dark"] == renamed)
        #expect(readings["coral-light-contrast"] == renamed)
        #expect(readings["pearl-light"] == tree)
        #expect(readings["abyss-light"] == nil)
    }

    @Test func theCasesAreAVectorAKitCanPort() throws {
        let vector = try Self.vector()
        #expect(vector.version.wholeMatch(of: /\d+\.\d+\.\d+/) != nil)
        let raw = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: Self.url)) as? [String: Any])
        #expect(Set(raw.keys) == ["version", "settings", "cases"])
        #expect(vector.settings == OuroSameTree.settings)
        for case let c as [String: Any] in raw["cases"] as? [Any] ?? [] {
            #expect(Set(c.keys).isSubset(of: ["why", "tree", "changes", "missing", "differences"]), "\(c["why"] ?? "")")
        }
        for c in vector.cases {
            #expect(c.why.trimmingCharacters(in: .whitespaces).hasSuffix("."), "\(c.why): say why in a sentence")
            for s in c.missing ?? [] {
                #expect(vector.settings.contains(s) && c.changes?[s] == nil, "\(c.why): \(s) is missing and changed, or isn't a setting")
            }
        }
        for field in OuroSameTree.Field.allCases {
            #expect(vector.cases.contains { $0.differences.contains { $0.field == field } }, "no case shows \(field.rawValue)")
        }
        #expect(vector.cases.contains { $0.differences.isEmpty }, "a case where nothing differs")
        #expect(vector.cases.contains { ($0.changes ?? [:]).keys.contains { !vector.settings.contains($0) } }, "a case with a setting beyond the list")
    }

    @Test(.enabled(if: CoreRelease.same(SameTreeTests.cases, SameTreeTests.tokens), "the same-tree cases wait at another core release than the themes"))
    func theThemesAreThisPackages() {
        #expect(OuroSameTree.themes == OuroThemeName.allCases.map(\.rawValue))
    }

    @Test func theSettingsAreEveryThemeInLightAndDarkThenPearlWithIncreasedContrast() {
        #expect(OuroSameTree.settings == OuroSameTree.themes.flatMap { ["\($0)-light", "\($0)-dark"] } + ["pearl-light-contrast", "pearl-dark-contrast"])
        #expect(OuroSameTree.base == OuroSameTree.settings[0])
    }

    @Test func sameTreeProblemsSaysEachSettingsFirstDifferenceHowManyMoreAndTheFix() {
        func save(role: String = "button", name: String = "Save", states: [String]? = nil, actions: [String]? = ["press"], focus: Int? = 1) -> [Node] {
            [Node(role: "group", name: "Draft", children: [Node(role: role, name: name, states: states, actions: actions, focus: focus)])]
        }
        let readings = Dictionary(uniqueKeysWithValues: OuroSameTree.settings.map { ($0, save()) })
        #expect(OuroSameTree.sameTreeProblems(readings) == [])
        let fix = "Fix: find what reads the theme, the colour scheme or the contrast setting and changes this node, and make it change only how the node looks."
        func say(_ setting: String, _ tree: [Node]?) -> [String] {
            var changed = readings
            changed[setting] = tree
            return OuroSameTree.sameTreeProblems(changed)
        }
        #expect(say("abyss-dark", save(name: "Save draft")) == ["Under abyss-dark, the button \"Save\" at 0.0 is named \"Save draft\". \(fix)"])
        #expect(say("abyss-dark", save(role: "link")) == ["Under abyss-dark, the button \"Save\" at 0.0 has the role link. \(fix)"])
        #expect(say("abyss-dark", save(states: ["disabled", "busy"])) == ["Under abyss-dark, the button \"Save\" at 0.0 reports [busy, disabled], where under pearl-light it reports []. \(fix)"])
        #expect(say("abyss-dark", save(actions: [])) == ["Under abyss-dark, the button \"Save\" at 0.0 offers [], where under pearl-light it offers [press]. \(fix)"])
        #expect(say("abyss-dark", save(focus: nil)) == ["Under abyss-dark, the button \"Save\" at 0.0 can't take focus, where under pearl-light it is number 1 in the focus order. \(fix)"])
        #expect(say("abyss-dark", save(focus: 2)) == ["Under abyss-dark, the button \"Save\" at 0.0 is number 2 in the focus order, where under pearl-light it is number 1. \(fix)"])
        #expect(say("abyss-dark", [Node(role: "group", name: "Draft")]) == ["Under abyss-dark, the button \"Save\" at 0.0 is gone. \(fix)"])
        #expect(say("abyss-dark", save() + [Node(role: "status", name: "Saved")]) == ["Under abyss-dark, there is an extra status \"Saved\" at 1, which pearl-light doesn't have. \(fix)"])
        #expect(say("abyss-dark", nil) == ["There is no reading under abyss-dark. Fix: read the case's tree under every setting in SAME_TREE_SETTINGS."])
        #expect(say("coral-light", save(role: "link", name: "Keep")) == ["Under coral-light, the button \"Save\" at 0.0 has the role link. It differs in 1 more place after that. \(fix)"])
        let fromBase = say("pearl-light", save(focus: nil))
        #expect(fromBase.count == OuroSameTree.settings.count - 1, "every other setting differs from Pearl in light's")
        #expect(fromBase.first == "Under pearl-dark, the button \"Save\" at 0.0 is number 1 in the focus order, where under pearl-light it can't take focus. \(fix)")
    }

    @Test func aSettingIsComparedWithPearlInLightsReadingWhateverItsPlaceAmongTheKeys() {
        let tree = [Node(role: "checkbox", name: "Remember me", states: ["checked"], focus: 1)]
        let changed = [Node(role: "checkbox", name: "Remember me", focus: 1)]
        let readings = Dictionary(uniqueKeysWithValues: OuroSameTree.settings.map { ($0, $0 == "brass-dark" ? changed : tree) })
        #expect(OuroSameTree.treeDifferences(readings) == [OuroSameTree.Difference(setting: "brass-dark", path: [0], field: .states)])
    }

    /// Where Swift's strings and JavaScript's part: core's sentences quote a name as `JSON.stringify` does and sort
    /// states and settings by UTF-16 code unit, as `sort()` does, so a kit's sentences are core's, byte for byte.
    @Test func namesAreQuotedAndStatesSortedAsCoresJavaScriptDoes() {
        let base = [Node(role: "button", name: "Say \"hi\"\\\n\t\u{1}é", states: ["\u{FF5E}", "\u{1F600}", "a"], focus: 1)]
        var readings = Dictionary(uniqueKeysWithValues: OuroSameTree.settings.map { ($0, base) })
        readings["chart-light"] = [Node(role: "button", name: "Say \"hi\"\\\n\t\u{1}é", focus: 1)]
        // JSON.stringify escapes the quote, the backslash and the control characters, lowercase, and leaves é as it is;
        // sort() puts U+1F600 (D83D DE00 in UTF-16) before U+FF5E, where Swift's < puts it after.
        #expect(OuroSameTree.sameTreeProblems(readings) == [
            "Under chart-light, the button \"Say \\\"hi\\\"\\\\\\n\\t\\u0001é\" at 0 reports [], where under pearl-light it reports [a, \u{1F600}, \u{FF5E}]. Fix: find what reads the theme, the colour scheme or the contrast setting and changes this node, and make it change only how the node looks.",
        ])
        readings["chart-light"] = base
        readings["\u{FF5E}-extra"] = []
        readings["\u{1F600}-extra"] = []
        #expect(OuroSameTree.treeDifferences(readings).map(\.setting) == ["\u{1F600}-extra", "\u{FF5E}-extra"])
    }

    /// Codable both ways, so a kit or an app can write its readings out as core's JSON and read core's cases in.
    @Test func aReadingRoundTripsAsCoresJSON() throws {
        let tree = [Node(role: "group", name: "Draft", children: [Node(role: "button", name: "Save", states: ["busy"], actions: ["press"], focus: 1)])]
        let data = try JSONEncoder().encode(tree)
        #expect(try JSONDecoder().decode([Node].self, from: data) == tree)
        let core = #"[{"role":"button","name":"Save","actions":["press"],"focus":1}]"#
        #expect(try JSONDecoder().decode([Node].self, from: Data(core.utf8)) == [Node(role: "button", name: "Save", actions: ["press"], focus: 1)])
    }
}
