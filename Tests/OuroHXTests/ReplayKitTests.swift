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

    @Test(arguments: ReplayKitTests.cases) func doesWhatTheSpecSays(_ one: Case) async {
        let problems = await ReplayStage.problems(spec: one.spec, one.replayed)
        print(BehaviourReplay.line(one.spec, one.replayed.id, problems))
        #expect(problems == [])
    }
}
#endif
