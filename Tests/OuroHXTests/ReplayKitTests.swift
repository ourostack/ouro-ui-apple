#if os(macOS)
import Foundation
import Testing

/// Every behaviour case core gives a component, done on this kit's own in a Mac window with real input, one printed line per
/// case. Core's cross-kit grid (ourostack/ouro-ui#6207) reads the lines from CI's log.
///
/// It runs alone, with `OURO_REPLAY=1`: it swaps how the whole app sees its windows and focus, and its menus show on screen. It
/// needs keyboard navigation on (System Settings, Keyboard), which CI's throwaway Mac turns on; without it no button takes
/// focus, and the cases say so.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["OURO_REPLAY"] == "1"))
@MainActor struct ReplayKitTests {
    struct Case: CustomTestStringConvertible, Sendable {
        var spec: String
        var id: String
        /// Core's JSON for it, read when it runs, so one case this replay can't do never stops the others.
        var json: Data
        nonisolated var testDescription: String { "\(spec)/\(id)" }
    }

    nonisolated static let cases: [Case] = {
        // Every spec with cases, so one core adds fails here until the stage has its page.
        let files = try! FileManager.default.contentsOfDirectory(at: ComponentSpecTests.root, includingPropertiesForKeys: nil)
        return files.filter { $0.lastPathComponent.hasSuffix(".spec.json") }.sorted { $0.path < $1.path }.flatMap { url in
            let spec = try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
            return (spec["behaviour"].map { $0 as! [Any] } ?? []).enumerated().map { index, one in
                Case(spec: url.lastPathComponent.replacing(".spec.json", with: ""), id: (one as? [String: Any])?["id"] as? String ?? "case-\(index + 1)",
                     json: try! JSONSerialization.data(withJSONObject: one, options: .fragmentsAllowed))
            }
        }
    }()

    /// A case with something this replay can't do waits, with a line that says so, while its spec is at another core release than
    /// the replay's own cases (`replay.cases.json`): the comparison here is only as new as those. At one release it fails.
    @Test(arguments: ReplayKitTests.cases) func doesWhatTheSpecSays(_ one: Case) async {
        let (replayed, unknown) = BehaviourReplay.read(one.json)
        guard let replayed else {
            let words = "this replay doesn't know \(unknown.joined(separator: ", "))"
            if let apart = CoreRelease.apart(["Tests/OuroHXTests/Specs/replay.cases.json", "Tests/OuroHXTests/Specs/\(one.spec).spec.json"]) {
                return print(BehaviourReplay.waitingLine(one.spec, one.id, "\(words): \(apart)"))
            }
            let problems = ["\(words). Fix: teach BehaviourReplay and ReplayStage."]
            print(BehaviourReplay.line(one.spec, one.id, problems))
            #expect(problems == [])
            return
        }
        let problems = await ReplayStage.problems(spec: one.spec, replayed)
        print(BehaviourReplay.line(one.spec, one.id, problems))
        #expect(problems == [])
    }

    /// What this kit's own select and dialog must do that no core case says. They print no line, so the grid never counts them.
    @Test(.enabled(if: ReplayWindow.keyboardNavigation), arguments: [
        // With an option that can't be chosen before it, the menu still opens on the chosen one, and arrows pass the closed one by.
        #"{"id":"a-closed-option-is-skipped","start":{"case":"first-closed","focus":{"role":"button","name":"Course"}},"steps":[{"input":{"origin":"keyboard","key":"Space"},"then":{"state":{"expanded":true},"fires":[],"focus":{"slot":"options","name":"Dessert"},"announce":[]}},{"input":{"origin":"keyboard","key":"ArrowUp"},"then":{"state":{"expanded":true},"fires":[],"focus":{"slot":"options","name":"Main"},"announce":[]}},{"input":{"origin":"keyboard","key":"Enter"},"then":{"state":{"expanded":false,"value":"Main"},"fires":[{"event":"change","value":"main"}],"announce":[]}}]}"#,
        // An assistive press opens a select that is scrolled out of sight, and never presses what covers one.
        #"{"id":"a-press-reaches-it-off-screen","start":{"case":"scrolled-away"},"steps":[{"input":{"origin":"assistive-technology","press":{"role":"button","name":"Course"}},"then":{"state":{"expanded":true},"fires":[],"announce":[]}}]}"#,
        #"{"id":"a-press-never-hits-what-covers-it","start":{"case":"covered"},"steps":[{"input":{"origin":"assistive-technology","press":{"role":"button","name":"Course"}},"then":{"fires":[],"announce":[]}}]}"#,
        #"{"id":"a-press-never-hits-a-bar-over-the-page","start":{"case":"under-a-bar"},"steps":[{"input":{"origin":"assistive-technology","press":{"role":"button","name":"Course"}},"then":{"fires":[],"announce":[]}}]}"#,
    ]) func selectDoes(_ json: String) async throws { try await expect("select", json) }

    /// Someone who knows the list presses Space and Enter in one go. The select is still moving to the chosen option then, and
    /// must not press a key of its own once the menu has closed (#831).
    @Test(.enabled(if: ReplayWindow.keyboardNavigation), arguments: [0, 60, 150, 300, 450, 600])
    func enterClosesTheMenuForGood(_ wait: Int) async {
        #expect(await ReplayStage.choosesAtOnce(after: .milliseconds(wait)) == [])
    }

    /// Core's button case adds an assistive press of its own, as core's action button does, and no core case has a checkbox.
    @Test(arguments: [
        ("button", #"{"id":"a-plain-button-takes-the-press","start":{"case":"plain"},"steps":[{"input":{"origin":"assistive-technology","press":{"role":"button","name":"Save"}},"then":{"fires":[{"event":"press"}],"announce":[]}}]}"#),
        ("checkbox", #"{"id":"a-checkbox-takes-the-press","start":{"case":"milk"},"steps":[{"input":{"origin":"assistive-technology","press":{"role":"checkbox","name":"Milk"}},"then":{"state":{"checked":true},"fires":[{"event":"change","value":true}],"announce":[]}}]}"#),
    ]) func takesAnAssistivePress(_ spec: String, _ json: String) async throws { try await expect(spec, json) }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation)) func tabNeverReachesAFieldBehindTheDialog() async throws {
        try await expect("dialog", #"{"id":"fields-behind","start":{"case":"fields-behind","focus":{"role":"button","name":"Edit"}},"steps":[{"input":{"origin":"keyboard","key":"Enter"},"then":{"state":{"open":true},"fires":[],"focus":{"slot":"content"},"announce":["Edit recipe"]}},{"input":{"origin":"keyboard","key":"Tab"},"then":{"fires":[],"focus":{"slot":"footer"},"announce":[]}},{"input":{"origin":"keyboard","key":"Tab"},"then":{"fires":[],"focus":{"role":"button","name":"Close"},"announce":[]}},{"input":{"origin":"keyboard","key":"Tab"},"then":{"fires":[],"focus":{"slot":"content"},"announce":[]}},{"input":{"origin":"keyboard","key":"Shift+Tab"},"then":{"fires":[],"focus":{"role":"button","name":"Close"},"announce":[]}},{"input":{"origin":"keyboard","key":"Shift+Tab"},"then":{"fires":[],"focus":{"slot":"footer"},"announce":[]}},{"input":{"origin":"keyboard","key":"Shift+Tab"},"then":{"fires":[],"focus":{"slot":"content"},"announce":[]}}]}"#)
    }

    /// With keyboard navigation off, as a Mac comes, only text fields take focus. CI runs this one by itself with it off.
    @Test(.enabled(if: !ReplayWindow.keyboardNavigation)) func tabStaysInsideWithKeyboardNavigationOff() async throws {
        try await expect("dialog", #"{"id":"fields-behind","start":{"case":"fields-behind"},"steps":[{"input":{"origin":"pointer","press":{"role":"button","name":"Edit"}},"then":{"state":{"open":true},"fires":[],"focus":{"slot":"content"},"announce":["Edit recipe"]}},{"input":{"origin":"keyboard","key":"Tab"},"then":{"fires":[],"focus":{"slot":"content"},"announce":[]}},{"input":{"origin":"keyboard","key":"Shift+Tab"},"then":{"fires":[],"focus":{"slot":"content"},"announce":[]}}]}"#)
    }

    private func expect(_ spec: String, _ json: String) async throws {
        let one = try JSONDecoder().decode(BehaviourReplay.Case.self, from: Data(json.utf8))
        let problems = await ReplayStage.problems(spec: spec, one)
        #expect(problems == [], "\(one.id)")
    }
}
#endif
