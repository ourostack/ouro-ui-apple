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
        var replayed: BehaviourReplay.Case
        nonisolated var testDescription: String { "\(spec)/\(replayed.id)" }
    }

    nonisolated static let cases: [Case] = {
        struct Spec: Decodable { var behaviour: [BehaviourReplay.Case]? }
        // Every spec with cases, so one core adds fails here until the stage has its page.
        let files = try! FileManager.default.contentsOfDirectory(at: ComponentSpecTests.root, includingPropertiesForKeys: nil)
        return files.filter { $0.lastPathComponent.hasSuffix(".spec.json") }.sorted { $0.path < $1.path }.flatMap { url in
            let spec = try! JSONDecoder().decode(Spec.self, from: Data(contentsOf: url))
            return (spec.behaviour ?? []).map { Case(spec: url.lastPathComponent.replacing(".spec.json", with: ""), replayed: $0) }
        }
    }()

    @Test func repeats() async {
        let one = ReplayKitTests.cases.first { $0.spec == "select" && $0.replayed.id == "keys-choose-an-option" }!
        let end = ContinuousClock.now + .seconds(1200)
        var rounds = 0, bad = 0
        while ContinuousClock.now < end, bad < 20 {
            rounds += 1
            let key = ["Space", "Enter", "ArrowDown", "ArrowUp"][rounds % 4], wait = [0, 15, 30, 100, 200][rounds % 5]
            let problems = rounds % 3 == 0 ? await ReplayStage.problems(spec: one.spec, one.replayed) : await ReplayStage.choosesAtOnce(opening: key, chosen: rounds % 2 == 0, after: .milliseconds(wait))
            if !problems.isEmpty { bad += 1; print("REPEAT BAD \(rounds % 3 == 0 ? "case" : "\(key) \(wait)") \(problems)") }
        }
        print("TOTAL \(rounds) rounds, \(bad) bad")
    }

    @Test(arguments: ReplayKitTests.cases) func doesWhatTheSpecSays(_ one: Case) async {
        let problems = await ReplayStage.problems(spec: one.spec, one.replayed)
        print(BehaviourReplay.line(one.spec, one.replayed.id, problems))
        #expect(problems == [])
    }

    /// What this kit's own select and dialog must do that no core case says. They print no line, so the grid never counts them.
    @Test(.enabled(if: ReplayWindow.keyboardNavigation), arguments: [
        // With an option that can't be chosen before it, the menu still opens on the chosen one, and arrows pass the closed one by.
        #"{"id":"a-closed-option-is-skipped","start":{"case":"first-closed","focus":{"role":"button","name":"Course"}},"steps":[{"input":{"origin":"keyboard","key":"Space"},"then":{"state":{"expanded":true},"fires":[],"focus":{"slot":"options","name":"Dessert"},"announce":[]}},{"input":{"origin":"keyboard","key":"ArrowUp"},"then":{"state":{"expanded":true},"fires":[],"focus":{"slot":"options","name":"Main"},"announce":[]}},{"input":{"origin":"keyboard","key":"Enter"},"then":{"state":{"expanded":false,"value":"Main"},"fires":[{"event":"change","value":"main"}],"announce":[]}}]}"#,
        // An assistive press opens a select that is scrolled out of sight, and never presses what covers one.
        #"{"id":"an-arrow-moves-from-the-chosen-option","start":{"case":"far-down","focus":{"role":"button","name":"Course"}},"steps":[{"input":{"origin":"keyboard","key":"Space"},"then":{"state":{"expanded":true},"fires":[],"announce":[],"focus":{"slot":"options","name":"Cheese"}}},{"input":{"origin":"keyboard","key":"ArrowUp"},"then":{"state":{"expanded":true},"fires":[],"announce":[],"focus":{"slot":"options","name":"Fruit"}}},{"input":{"origin":"keyboard","key":"Enter"},"then":{"state":{"expanded":false,"value":"Fruit"},"fires":[{"event":"change","value":"Fruit"}],"announce":[]}}]}"#,
        #"{"id":"a-long-list-opens-on-the-chosen-option","start":{"case":"long","focus":{"role":"button","name":"Course"}},"steps":[{"input":{"origin":"keyboard","key":"Enter"},"then":{"state":{"expanded":true},"fires":[],"announce":[],"focus":{"slot":"options","name":"Option 350"}}},{"input":{"origin":"keyboard","key":"Escape"},"then":{"state":{"expanded":false,"value":"Option 350"},"fires":[],"announce":[]}},{"input":{"origin":"keyboard","key":"ArrowDown"},"then":{"state":{"expanded":true},"fires":[],"announce":[],"focus":{"slot":"options","name":"Option 350"}}},{"input":{"origin":"keyboard","key":"Enter"},"then":{"state":{"expanded":false,"value":"Option 350"},"fires":[],"announce":[]}}]}"#,
        #"{"id":"a-press-reaches-it-off-screen","start":{"case":"scrolled-away"},"steps":[{"input":{"origin":"assistive-technology","press":{"role":"button","name":"Course"}},"then":{"state":{"expanded":true},"fires":[],"announce":[]}}]}"#,
        #"{"id":"a-press-never-hits-what-covers-it","start":{"case":"covered"},"steps":[{"input":{"origin":"assistive-technology","press":{"role":"button","name":"Course"}},"then":{"fires":[],"announce":[]}}]}"#,
        #"{"id":"a-press-never-hits-a-bar-over-the-page","start":{"case":"under-a-bar"},"steps":[{"input":{"origin":"assistive-technology","press":{"role":"button","name":"Course"}},"then":{"fires":[],"announce":[]}}]}"#,
    ]) func selectDoes(_ json: String) async throws { try await expect("select", json) }

    /// Someone who knows the list presses a key and Enter in one go, before the menu has drawn (#831, #873).
    @Test(.enabled(if: ReplayWindow.keyboardNavigation), arguments: ["Space", "Enter", "ArrowDown", "ArrowUp"], [0, 30, 150, 450])
    func enterClosesTheMenuForGood(_ key: String, _ wait: Int) async {
        // Read first, since #expect prints only the call when the answer is awaited inside it.
        for chosen in [true, false] {
            let problems = await ReplayStage.choosesAtOnce(opening: key, chosen: chosen, after: .milliseconds(wait))
            #expect(problems == [])
        }
    }

    /// The test above fails when nothing is chosen in the menu, even with the option it opened on chosen already.
    @Test(.enabled(if: ReplayWindow.keyboardNavigation))
    func aMenuThatChoosesNothingIsCaught() async {
        let problems = await ReplayStage.choosesAtOnce(opening: "Space", closing: "Escape", after: .milliseconds(450))
        #expect(problems.first == "Escape didn't choose Cheese in the menu.")
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation), arguments: ["Space", "Enter", "ArrowDown", "ArrowUp"], ReplayStage.Meanwhile.allCases)
    func aHeldKeyOpensTheMenuOnce(_ key: String, _ meanwhile: ReplayStage.Meanwhile) async {
        let problems = await ReplayStage.opensOncePerPress(key, meanwhile)
        #expect(problems == [])
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation), arguments: ["Enter", "ArrowDown", nil])
    func aHeldChoiceIsMadeOnce(_ opening: String?) async {
        let problems = await ReplayStage.aHeldChoiceIsMadeOnce(opening: opening)
        #expect(problems == [])
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation), arguments: ["ArrowDown", "ArrowUp"], [false, true])
    func aHeldArrowWithNothingToChooseIsPassedOn(_ key: String, _ noOptions: Bool) async {
        let problems = await ReplayStage.passesOnAHeldArrow(key, noOptions: noOptions)
        #expect(problems == [])
    }

    @Test(.enabled(if: ReplayWindow.keyboardNavigation), arguments: ReplayStage.Change.allCases, [false, true])
    func onlyWhatIsStillThereIsChosen(_ change: ReplayStage.Change, _ pause: Bool) async {
        let problems = await ReplayStage.choosesWhatIsStillThere(change, pause: pause)
        #expect(problems == [])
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
