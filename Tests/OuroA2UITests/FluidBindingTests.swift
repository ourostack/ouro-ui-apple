import Foundation
@testable import OuroA2UI
import Testing

/// Core's `runProblems`, `carryRun`, `fluidReads` and `updateBetween` through ``OuroFluid``, the functions core's Fluid
/// cases don't replay. Each expectation is what core's engine (ouro-ui-core v1.15.0's `ouro-fluid.js`) gives.
@Suite struct FluidBindingTests {
    static func catalog() throws -> A2UICatalog {
        try A2UICatalog(json: FluidConformanceTests.load(FluidConformanceTests.root.appending(path: "recipe.catalog.json")))
    }

    /// A program that shows a recipe it reads through the app's read action, by the id a state holds.
    static func reader() throws -> CompiledFluid {
        let program = try A2UIJSON.parse(#"{"fluid":1,"start":"main","state":{"picked":{"text":"rcp_lemon_orzo"}},"views":{"main":[{"heading":"{/recipe/title}"}]},"reads":{"/recipe":{"action":"get_recipe","input":{"recipe":"@picked"}}}}"#)
        return try OuroFluid().compile(program, catalog: catalog())
    }

    /// The paths of the problems `body` throws, or none.
    static func refused(_ body: () throws(ComposedTreeProblems) -> Void) -> [String] {
        do throws(ComposedTreeProblems) {
            try body()
            return []
        } catch {
            return error.problems.map(\.path)
        }
    }

    @Test func aStartedOrMendedRunHasNoProblems() throws {
        let f = try Self.reader()
        let run = try f.startRun()
        #expect(run.serialized == #"{"values":{"picked":"rcp_lemon_orzo"},"stack":[{"view":"main"}]}"#)
        #expect(f.runProblems(run) == [])
        let mended = try f.carryRun(.string("garbage"))
        #expect(mended == run)
        #expect(f.runProblems(mended) == [])
    }

    @Test func aKeptRunIsCheckedBeforeItRuns() throws {
        let f = try Self.reader()
        let kept = try A2UIJSON.parse(#"{"values":{"picked":3,"stray":true},"stack":[{"view":"nope"}]}"#)
        #expect(f.runProblems(kept).map(\.path) == ["/stack/0", "/values/stray", "/values/picked"])
        let empty = try A2UIJSON.parse(#"{"values":{},"stack":[]}"#)
        #expect(Self.refused { () throws(ComposedTreeProblems) in _ = try f.reads(data: .object(A2UIObject()), run: empty, now: 0) } == ["/run/stack", "/run/values/picked"])
    }

    @Test func aReadResolvesItsInputFromTheRun() throws {
        let f = try Self.reader()
        let reads = try f.reads(data: .object(A2UIObject()), run: f.startRun(), now: 0)
        #expect(reads == [OuroFluid.Read(path: "/recipe", action: "get_recipe", input: ["recipe": .string("rcp_lemon_orzo")])])
    }

    @Test func anUpdateSendsOnlyWhatChanged() throws {
        let fluid = try OuroFluid()
        let c = try FluidConformanceTests.load(FluidConformanceTests.root.appending(path: "cases/cook-peek-resume.json"))
        let data = c["data"] ?? .null
        let f = try fluid.compile(c["program"] ?? .null, catalog: Self.catalog())
        let start = try f.startRun()
        let first = try f.render(data: data, run: start, now: 1000)
        let stepped = try f.press(FluidPress(on: "next", from: "next"), data: data, run: start, now: 2000).run
        let second = try f.render(data: data, run: stepped, now: 2000)
        let update = try fluid.updateBetween(first, second)
        #expect(update.object?.keys == ["nodes"])
        #expect(update["nodes"]?.array?.compactMap { $0["id"]?.string } == ["position", "instruction", "timer-row", "controls"])
        let typed = try f.write(.string("lem"), at: "/@/query", run: stepped)
        let third = try f.render(data: data, run: typed, now: 3000)
        #expect(try fluid.updateBetween(second, third).serialized == #"{"data":[{"path":"/@","value":{"query":"lem","picked":null}}]}"#)
        let elsewhere = OuroFluid.Render(tree: ComposedNode(id: "elsewhere", component: second.tree.component, props: second.tree.props, children: second.tree.children),
                                         data: second.data, wakeAt: nil)
        #expect(Self.refused { () throws(ComposedTreeProblems) in _ = try fluid.updateBetween(first, elsewhere) } == ["/nextTree/id"])
    }
}
