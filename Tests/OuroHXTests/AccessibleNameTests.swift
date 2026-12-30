@testable import OuroHX
import Foundation
import Testing

/// Core's accessible-name rule (claim `name.well-formed`, ouro-ui-core standard/hx/accessible-names.md), as
/// ``OuroAccessibleName`` ports it: every case in core's `accessible-names.cases.json` (vendored in `Specs/`, pinned by
/// hash in core-provenance.json) gives the problems core's own copy gives, in order, and every message reads as core's.
@Suite struct AccessibleNameTests {
    struct Case: Decodable, Sendable, CustomTestStringConvertible {
        let why: String
        let name: String
        let visible: String?
        let problems: [String]
        var testDescription: String { why }
    }

    struct Cases: Decodable { let version: String; let cases: [Case] }

    static let vendored: Cases? = try? JSONDecoder().decode(
        Cases.self, from: Data(contentsOf: ComponentSpecTests.root.appending(path: "accessible-names.cases.json")))

    static var cases: [Case] { vendored?.cases ?? [] }

    @Test func everyCaseIsHere() {
        #expect(Self.vendored?.version.wholeMatch(of: /\d+\.\d+\.\d+/) != nil)
        #expect(Self.cases.count >= 40)
    }

    @Test(arguments: cases)
    func givesCoresProblems(_ c: Case) {
        #expect(OuroAccessibleName.problems(c.name, visible: c.visible).map(\.rawValue) == c.problems)
        #expect((OuroAccessibleName.fault(c.name, visible: c.visible) == nil) == c.problems.isEmpty)
    }

    /// The sentences core's `nameFault` writes, word for word: A2UI's problems carry them, and so does a control's
    /// failed check.
    @Test func faultsReadAsCoresWordForWord() {
        #expect(OuroAccessibleName.fault("Save") == nil)
        #expect(OuroAccessibleName.fault(nil) == "is empty, so a screen reader says only what kind of thing it is. Fix: the words a person sees on it, or a few words saying what it does.")
        #expect(OuroAccessibleName.fault("  ", visible: "Save") == OuroAccessibleName.fault(nil))
        #expect(OuroAccessibleName.fault("×\n") == "breaks the line or holds a tab or another control character. Fix: one line of plain words. It also holds no letter or number, so a screen reader reads out symbols and a person using voice control has nothing to say. Fix: words, such as \"Close\" for ×.")
        #expect(OuroAccessibleName.fault("Lemon orzo, version 9fceb02") == "holds a hex id, \"9fceb02\", which no person can read or say (standard/hx/machine-ids.md). Fix: the thing's name, a title or plain words; keep the id in code.")
        #expect(OuroAccessibleName.fault("Buy", visible: "Add ingredients to list") == "leaves out \"Add ingredients to list\", the words it shows, so voice control can't find it by what a person sees. Fix: include those words in their order, best at the start.")
    }

    @Test func findsTheMachineIdsOuroCheckFinds() {
        #expect(OuroAccessibleName.machineID(in: "Session 3f2504e0-4f89-11d3-9a0c-0305e82c3301") == .init(kind: .guid, id: "3f2504e0-4f89-11d3-9a0c-0305e82c3301"))
        #expect(OuroAccessibleName.machineID(in: "Commit 9FCEB02, then more") == .init(kind: .hex, id: "9FCEB02"))
        #expect(OuroAccessibleName.machineID(in: "Token AbC123xYz987QwE456rTy==") == .init(kind: .token, id: "AbC123xYz987QwE456rTy=="))
        // A colour, a hex word, a number, a version, a path and a slug with a word in it are not ids.
        for text in ["#3b82f6", "deadbeef", "1234567890", "2.1.0", "Docs/Guides/AccessibleNames2026Edition/Part1", "shopping-list-2026-weekly-AbC123xYz987"] {
            #expect(OuroAccessibleName.machineID(in: text) == nil, "\(text)")
        }
        // A hex run running into a word character, or after one, is part of a word.
        #expect(OuroAccessibleName.machineID(in: "x9fceb02") == nil)
        #expect(OuroAccessibleName.machineID(in: "9fceb02g") == nil)
        // A token's run with a third = after it, or a word character after its =, is not a token.
        #expect(OuroAccessibleName.machineID(in: "AbC123xYz987QwE456rTy===") == nil)
        #expect(OuroAccessibleName.machineID(in: "AbC123xYz987QwE456rTy=x") == nil)
    }

    @Test func readsWordsAsVoiceControlHearsThem() {
        #expect(OuroAccessibleName.words("Inbox (12) (old (archived))") == ["inbox"])
        #expect(OuroAccessibleName.words("Don’t save") == ["don", "t", "save"])
        #expect(OuroAccessibleName.words("ΟΔΟΣ") == ["οδοσ"])
        #expect(OuroAccessibleName.words("Straße™") == ["strasse"])
        #expect(OuroAccessibleName.words("保存文件") == ["保", "存", "文", "件"])
        #expect(OuroAccessibleName.words("") == [])
        // Nothing to include is always included, but a longer list never is.
        #expect(OuroAccessibleName.includes([], []))
        #expect(!OuroAccessibleName.includes(["save"], ["save", "changes"]))
    }

    @Test func quotesAsJavaScriptsJSONStringify() {
        #expect(OuroAccessibleName.quoted("a\"b\\c\n\u{1}\u{2028}é") == "\"a\\\"b\\\\c\\n\\u0001\u{2028}é\"")
    }

    /// A debug build stops on a name that breaks the rule, with the rule's message, and goes on with one that keeps it.
    @Test func aDebugBuildStopsOnAMalformedName() async {
        OuroAccessibleName.check("Close", visible: "×", as: "OuroButton's name")
        let stopped = await #expect(processExitsWith: .failure, observing: [\.standardErrorContent]) {
            OuroAccessibleName.check("×", as: "OuroButton's name")
        }
        let said = String(decoding: stopped?.standardErrorContent ?? [], as: UTF8.self)
        #expect(said.contains(#"OuroButton's name "×" holds no letter or number, so a screen reader reads out symbols"#))
    }
}
