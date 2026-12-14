import Foundation
@testable import OuroA2UI
import Testing

/// Core's Ouro Fluid conformance cases (`standard/hx/fluid/cases`, each pinned in `core-provenance.json`'s `tree`),
/// replayed through ``OuroFluid``, core's own engine in JavaScriptCore, as core's `replayCase`
/// (`scripts/fluid-conformance.mts`) replays them: lower the program, start a run, apply each script entry (a press, a
/// field's write or a live patch) at its time, and render. Each entry must give the case's `expect` as JSON values, and
/// a failure names the first JSON pointer where it differs; a case named `invalid-*` must give its problems.
@Suite struct FluidConformanceTests {
    static let root = Bundle.module.url(forResource: "Fluid", withExtension: nil)!

    static var cases: [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: root.appending(path: "cases").path))?.filter { $0.hasSuffix(".json") }.sorted() ?? []
    }

    static func load(_ url: URL) throws -> A2UIJSON { try A2UIJSON.parse(Data(contentsOf: url)) }

    @Test func everyCaseIsHere() {
        #expect(Self.cases == ["cook-live-rearrange.json", "cook-peek-resume.json", "cook-platform-back.json", "invalid-permissions.json", "invalid-unsupported.json"])
    }

    @Test(arguments: cases) func replaysToExpect(_ name: String) throws {
        let c = try Self.load(Self.root.appending(path: "cases/\(name)"))
        // A case names its catalog in core's standard/hx/a2ui/conformance, vendored beside the cases.
        let catalog = try A2UICatalog(json: Self.load(Self.root.appending(path: c["catalog"]?.string ?? "")))
        let got = try Self.replay(c, catalog: catalog)
        let want = c["expect"] ?? .null
        let differs = Self.firstDifference(got, want)
        let refused = got["problems"] != nil
        ConformanceTests.record("fluid/\(name)", differs == nil && name.hasPrefix("invalid-") == refused)
        #expect(differs == nil, "\(name) first differs from core's expect at \(differs.map { $0.isEmpty ? "the root" : $0 } ?? "")")
        #expect(name.hasPrefix("invalid-") == refused, "\(name): only a case named invalid-* is refused")
        #expect(differs != nil || got.serialized == want.serialized, "\(name) gives core's JSON with its keys in another order")
    }

    /// What a case gives, as core's `replayCase` builds it: the problems of a program that doesn't lower, or an entry
    /// for each script entry.
    static func replay(_ c: A2UIJSON, catalog: A2UICatalog) throws -> A2UIJSON {
        let fluid = try OuroFluid()
        let data = c["data"] ?? .null
        var f: CompiledFluid
        do throws(ComposedTreeProblems) {
            f = try fluid.compile(c["program"] ?? .null, catalog: catalog)
        } catch {
            return .object(["problems": .array(error.problems.map(\.json))])
        }
        var run = try f.startRun()
        var entries: [A2UIJSON] = []
        for entry in c["script"]?.array ?? [] {
            let at = Int(entry["at"]?.number ?? 0)
            var problems: [ComposedTreeProblem]?
            var moved = A2UIObject()
            do throws(ComposedTreeProblems) {
                if let press = entry["press"], press != .null {
                    let move = try f.press(press, data: data, run: run, now: at)
                    run = move.run
                    if let focus = move.focus { moved["focus"] = .string(focus) }
                    if let anchor = move.anchor { moved["anchor"] = .string(anchor) }
                } else if let write = entry["write"], write != .null {
                    run = try f.write(write["value"] ?? .null, at: write["pointer"]?.string ?? "", run: run)
                } else if let patch = entry["patch"] {
                    let next = try fluid.compile(fluid.patch(f.program, with: patch), catalog: catalog)
                    run = try next.carryRun(run)
                    f = next
                }
            } catch {
                problems = error.problems
            }
            var out = A2UIObject()
            if let problems { out["problems"] = .array(problems.map(\.json)) }
            out["run"] = run
            do throws(ComposedTreeProblems) {
                let shown = try f.render(data: data, run: run, now: at)
                out["tree"] = shown.tree.json
                out["surface"] = shown.data["@"] ?? .null
                if let wakeAt = shown.wakeAt { out["wakeAt"] = .number(wakeAt) }
                for (key, value) in moved.pairs { out[key] = value }
            } catch {
                out["renderProblems"] = .array(error.problems.map(\.json))
            }
            entries.append(.object(out))
        }
        return .array(entries)
    }

    /// The JSON pointer where two values first differ as JSON values, an object's keys in any order, or nil when they
    /// are the same. Text compares by UTF-16 code unit, as JavaScript's does.
    static func firstDifference(_ a: A2UIJSON?, _ b: A2UIJSON?, at: String = "") -> String? {
        switch (a, b) {
        case let (.object(x)?, .object(y)?):
            for key in y.keys + x.keys.filter({ y[$0] == nil }) {
                if let d = firstDifference(x[key], y[key], at: "\(at)/\(ComposedTree.pointerSegment(key))") { return d }
            }
            return nil
        case let (.array(x)?, .array(y)?):
            for i in 0..<max(x.count, y.count) {
                if let d = firstDifference(i < x.count ? x[i] : nil, i < y.count ? y[i] : nil, at: "\(at)/\(i)") { return d }
            }
            return nil
        case let (.string(x)?, .string(y)?):
            return x.utf16.elementsEqual(y.utf16) ? nil : at
        default:
            return a == b ? nil : at
        }
    }
}
