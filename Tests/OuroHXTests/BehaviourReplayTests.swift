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

    static let known = #"{"id":"a","start":{"case":"x","opener":{"role":"button","name":"Edit"},"state":{"open":false},"focus":{"slot":"content"}},"steps":[{"input":{"origin":"keyboard","key":"Shift+Tab"},"then":{"state":{"open":true},"fires":[{"event":"close","value":"v","reason":"r","origin":"o"}],"focus":{"slot":"content"},"announce":["x"]}},{"input":{"origin":"pointer","press":"outside"},"then":{"fires":[],"announce":[]}},{"input":{"origin":"assistive-technology","dismiss":true},"then":{"fires":[],"announce":[]}}]}"#

    @Test func everyCaseCoreGivesNowIsRead() throws {
        #expect(BehaviourReplay.read(Data(Self.known.utf8)).one?.steps.count == 3)
        var read = 0
        for url in try FileManager.default.contentsOfDirectory(at: ComponentSpecTests.root, includingPropertiesForKeys: nil) where url.lastPathComponent.hasSuffix(".spec.json") {
            guard CoreRelease.same("Tests/OuroHXTests/Specs/replay.cases.json", "Tests/OuroHXTests/Specs/\(url.lastPathComponent)") else { continue }
            let spec = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            for one in spec["behaviour"] as? [Any] ?? [] {
                let (replayed, unknown) = BehaviourReplay.read(try JSONSerialization.data(withJSONObject: one, options: .fragmentsAllowed))
                #expect(replayed != nil && unknown == [], "\(url.lastPathComponent)")
                read += 1
            }
        }
        #expect(read > 0 || CoreRelease.vendored.isEmpty || !CoreRelease.same("Tests/OuroHXTests/Specs/replay.cases.json", "Tests/OuroHXTests/Specs/dialog.spec.json"))
    }

    /// Each change puts one thing in the case that a replay would leave out, press wrongly or crash on.
    @Test(arguments: [
        (#""id":"a""#, #""id":"a","platforms":["web"]"#, "case.platforms"),
        (#""id":"a""#, #""id":1"#, "id: "),
        (#""case":"x""#, #""case":"x","width":390"#, "start.width"),
        (#""state":{"open":false}"#, #""state":{"selected":true}"#, "start.state.selected"),
        (#""state":{"open":true}"#, #""state":{"busy":true}"#, "then.state.busy"),
        (#""state":{"open":true}"#, #""state":{"open":2.5}"#, "steps.0.then.state.open: "),
        (#""state":{"open":true}"#, #""state":{"open":null}"#, "then.state.open null"),
        (#""key":"Shift+Tab""#, #""key":"ArrowLeft""#, #"input.key "ArrowLeft""#),
        (#""key":"Shift+Tab""#, #""key":"Control+Tab""#, #"input.key "Control+Tab""#),
        (#""key":"Shift+Tab""#, #""key":"Shift+Tab","times":2"#, "input.times"),
        (#""key":"Shift+Tab""#, #""drag":{"slot":"handle"}"#, "input.drag"),
        (#""origin":"keyboard""#, #""origin":"pointer""#, #"input.origin "pointer""#),
        (#""origin":"keyboard""#, #""origin":"voice""#, #"input.origin "voice""#),
        (#""dismiss":true"#, #""dismiss":false"#, "input.dismiss false"),
        (#""press":"outside""#, #""press":"inside""#, #"input.press "inside""#),
        (#""press":"outside""#, #""press":{"role":"button"}"#, #"input.press {"role":"button"}"#),
        (#""press":"outside""#, #""press":{"slot":"options","nth":2}"#, "input.press.nth"),
        (#""focus":{"slot":"content"},"announce""#, #""focus":{"slot":"content","visible":true},"announce""#, "then.focus.visible"),
        (#""announce":["x"]"#, #""announce":["x"],"scroll":0"#, "then.scroll"),
        (#""announce":["x"]"#, #""announce":[{"words":"x"}]"#, "steps.0.then.announce.0: "),
        (#""announce":["x"]"#, #""announced":["x"]"#, "then.announced"),
        (#""event":"close""#, #""event":"close","after":100"#, "then.fires.after"),
        (#""steps":["#, #""steps":[7,"#, "step 7"),
    ]) func aCaseWithAPartTheReplayDoesntKnowIsNeverReplayed(_ old: String, _ new: String, _ says: String) throws {
        #expect(Self.known.contains(old))
        let changed = Self.known.replacing(old, with: new, maxReplacements: 1)
        let (one, unknown) = BehaviourReplay.read(Data(changed.utf8))
        #expect(one == nil)
        #expect(unknown.contains { $0.hasPrefix(says) }, "\(unknown)")
        let waiting = BehaviourReplay.waitingLine("dialog", "a", unknown.joined(separator: ", "))
        #expect(waiting.hasPrefix("behaviour dialog/a: not run, ") && !waiting.contains("\n"))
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
