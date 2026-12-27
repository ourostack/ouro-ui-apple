import Foundation
import Testing

/// The comparison finds what core's does, in every case core gives its own (`standard/hx/replay.cases.json`).
@Suite struct BehaviourReplayTests {
    struct Vector: Decodable, CustomTestStringConvertible {
        var why: String
        var steps: [BehaviourReplay.Step]
        var observed: [BehaviourReplay.Observation]
        var differences: [BehaviourReplay.Difference]
        var testDescription: String { why }
    }

    static let vectors: [Vector] = {
        struct File: Decodable { var cases: [Vector] }
        let url = ComponentSpecTests.root.appending(path: "replay.cases.json")
        return try! JSONDecoder().decode(File.self, from: Data(contentsOf: url)).cases
    }()

    @Test(arguments: BehaviourReplayTests.vectors) func findsWhatCoresDoes(_ vector: Vector) {
        #expect(BehaviourReplay.differences(vector.steps, vector.observed) == vector.differences)
        #expect(BehaviourReplay.problems(vector.steps, vector.observed).count == vector.differences.count)
    }

    /// The words web's grid shows, as `ouro-replay.mts` writes them for the same observation.
    @Test func theLineSaysTheFirstProblemAndHowManyMore() throws {
        let steps = try JSONDecoder().decode([BehaviourReplay.Step].self, from: Data(#"[{"input":{"origin":"keyboard","key":"Escape"},"then":{"state":{"open":false},"fires":[{"event":"close","reason":"escape"}],"focus":{"role":"button","name":"Edit"},"announce":[]}}]"#.utf8))
        let missed = BehaviourReplay.Observation(state: ["open": .bool(true)], fires: [], focus: .slot("content"), announce: [])
        let problems = BehaviourReplay.problems(steps, [missed])
        #expect(BehaviourReplay.line("dialog", "a", problems) == "behaviour dialog/a: FAIL: After step 1 (Escape on the keyboard), an agent reads open true, where the case wants open false. Fix: make the input change what the component reports to assistive technology as the spec says. (2 more)")
        #expect(problems[1] == "After step 1 (Escape on the keyboard), the app hears nothing, where the case wants close with reason \"escape\". Fix: report exactly these events to the app, in order, with what each carries.")
        #expect(problems[2] == "After step 1 (Escape on the keyboard), focus is on the first stop in slot content, where the case wants the button \"Edit\". Fix: move focus as the spec's accessibility.keyboard says (claims focus.order and focus.returns).")
        #expect(BehaviourReplay.line("dialog", "a", []) == "behaviour dialog/a: pass")
    }
}
