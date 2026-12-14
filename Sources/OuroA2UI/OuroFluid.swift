import Foundation
#if canImport(JavaScriptCore)
internal import JavaScriptCore
#endif

// Ouro Fluid on Apple platforms: core's own engine (ouro-ui-core src/fluid.mts with the composed module and its adapters,
// as the one plain script core's release attaches, ouro-fluid.js, vendored in Resources/ouro-fluid.js and pinned in
// core-provenance.json's "assets"), run in JavaScriptCore. Every behaviour is core's; this file only passes JSON in and
// out. Core's guide: docs/guides/fluid.md; its decision: docs/decisions/2026-12-14-ouro-fluid.md.

/// A press of a `ViewButton`, or of the platform's own back (``FluidPress/back``: an edge swipe, a sheet's drag, Escape),
/// which leaves a peek as a `back` step does. Core's `FluidPress`.
public struct FluidPress: Sendable, Equatable {
    /// The press for the platform's own back gesture or key. Core's `FLUID_BACK`.
    public static let back = "$back"

    /// One of the program's events, or ``back``.
    public let on: String
    /// What the button sends with the event, such as the name of the item it picks.
    public let value: String?
    /// The pressed node's id, which takes focus again when the person comes back.
    public let from: String?
    /// The id of the topmost node the person can see, which comes back into view when they come back.
    public let anchor: String?

    public init(on: String, value: String? = nil, from: String? = nil, anchor: String? = nil) {
        (self.on, self.value, self.from, self.anchor) = (on, value, from, anchor)
    }

    /// As core reads it.
    public var json: A2UIJSON {
        var o: A2UIObject = ["on": .string(on)]
        if let value { o["value"] = .string(value) }
        if let from { o["from"] = .string(from) }
        if let anchor { o["anchor"] = .string(anchor) }
        return .object(o)
    }
}

#if canImport(JavaScriptCore)
/// Ouro Fluid: a surface's behaviour as data (typed state, views of blocks over the composed components, and events of
/// steps), lowered to Ouro's composed tree and run by core's own engine in JavaScriptCore. Programs, runs, presses and
/// patches are JSON, and so is everything it gives back; draw a render's tree with ``ComposedSurface``.
///
/// ```swift
/// let fluid = try OuroFluid()
/// let lowered = try fluid.compile(program, catalog: catalog)
/// var run = try lowered.startRun()
/// let shown = try lowered.render(data: data, run: run, now: nowMs)        // draw shown.tree with shown.data
/// run = try lowered.press(FluidPress(on: "next", from: "next"), data: data, run: run, now: nowMs).run
/// ```
///
/// Every function is core's and pure: it takes the time (`now`, whole milliseconds since the epoch) from you. Anything a
/// program, a run, a press, a write or a patch can't do throws ``ComposedTreeProblems`` with core's paths and words;
/// a throw inside the engine itself is one problem at the empty path. Use an engine and what it lowered from one thread
/// or actor at a time.
public final class OuroFluid {
    /// Where a surface's text and flag states sit in the data model a render gives: `/@/<name>`. Core's `FLUID_STATE_ROOT`.
    public static let stateRoot = "/@"

    /// Why the engine couldn't start: its script is missing or JavaScriptCore refused it.
    public struct EngineError: Error, Sendable, CustomStringConvertible {
        public let description: String
    }

    /// What the person sees now. Core's `renderFluid` result.
    public struct Render: Sendable, Equatable {
        /// The tree to draw. Its root has the id `surface` and holds one Stack, whose id is the view's name.
        public let tree: ComposedNode
        /// The data model the tree's fields read and write: the app's data, and the surface's text and flag states at
        /// ``OuroFluid/stateRoot``.
        public let data: A2UIJSON
        /// When the tree next changes by itself (a running timer's next second), in milliseconds since the epoch.
        public let wakeAt: Double?
    }

    /// What a press did. Core's `pressFluid` result.
    public struct Move: Sendable, Equatable {
        /// The run after the press.
        public let run: A2UIJSON
        /// When the view changed: the id to move focus to.
        public let focus: String?
        /// When the view changed back: the id to bring into view.
        public let anchor: String?
    }

    /// A read the host runs for the surface: put what the app's `action` gives for `input` at `path`. Core's `fluidReads`.
    public struct Read: Sendable, Equatable {
        public let path: String
        public let action: String
        public let input: A2UIObject
    }

    let context: JSContext
    let engine: JSValue
    let json: JSValue

    /// The vendored engine script, read once.
    static let script: (url: URL, text: String)? = {
        guard let url = Bundle.module.url(forResource: "ouro-fluid", withExtension: "js"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return (url, text)
    }()

    /// Starts an engine in its own JavaScriptCore context, with no network and no code but core's script.
    public init() throws(EngineError) {
        guard let script = Self.script else { throw EngineError(description: "Ouro Fluid's engine script (ouro-fluid.js) is not in OuroA2UI's resources.") }
        guard let context = JSContext() else { throw EngineError(description: "JavaScriptCore gave no context.") }
        context.evaluateScript(script.text, withSourceURL: script.url)
        if let e = context.exception { throw EngineError(description: "JavaScriptCore refused Ouro Fluid's engine: \(e.toString() ?? "").") }
        guard let engine = context.objectForKeyedSubscript("OuroFluid"), engine.isObject,
              let json = context.objectForKeyedSubscript("JSON"), json.isObject else {
            throw EngineError(description: "Ouro Fluid's engine script set no globalThis.OuroFluid.")
        }
        (self.context, self.engine, self.json) = (context, engine, json)
    }

    /// Lowers a program against the app's catalog, with every check core makes when an app builds or live: each block,
    /// state, reference, event, view and action against what the catalog and the program hold. `ViewButton` joins the
    /// catalog. Core's `compileFluid`.
    public func compile(_ program: A2UIJSON, catalog: A2UICatalog) throws(ComposedTreeProblems) -> CompiledFluid {
        let cat = try invoke(engine, "loadCatalog", [value(catalog.json)])
        let out = try invoke(engine, "compileFluid", [cat, value(program)])
        if let problems = out.objectForKeyedSubscript("problems"), !problems.isUndefined {
            let list = try swift(problems, "compileFluid")
            throw Self.problems(list)
        }
        guard let lowered = out.objectForKeyedSubscript("fluid"), lowered.isObject else { throw Self.stopped("compileFluid", nil) }
        return CompiledFluid(engine: self, lowered: lowered, program: program)
    }

    /// A program after a live edit, all or nothing: views, states, events and reads by name and blocks by id, null
    /// removing one. Lower the result with ``compile(_:catalog:)``, then carry the run over with
    /// ``CompiledFluid/carryRun(_:)``. Core's `patchFluid`.
    public func patch(_ program: A2UIJSON, with patch: A2UIJSON) throws(ComposedTreeProblems) -> A2UIJSON {
        try outcome("patchFluid", [value(program), value(patch)])["program"] ?? .null
    }

    /// The composed update (`{ nodes?, data? }`) that turns one render into the next, for a renderer that applies
    /// updates (``ComposedTree/applying(_:catalog:)``) and runs no program. Core's `updateBetween`.
    public func updateBetween(_ previous: Render, _ next: Render) throws(ComposedTreeProblems) -> A2UIJSON {
        try outcome("updateBetween", [value(previous.tree.json), value(previous.data), value(next.tree.json), value(next.data)])["update"] ?? .null
    }

    // MARK: Passing JSON in and out

    /// Calls one of `target`'s functions; a throw inside the engine is a problem at the empty path.
    func invoke(_ target: JSValue, _ name: String, _ args: [Any]) throws(ComposedTreeProblems) -> JSValue {
        context.exception = nil
        let result = target.invokeMethod(name, withArguments: args)
        if let e = context.exception {
            context.exception = nil
            throw Self.stopped(name, e)
        }
        guard let result else { throw Self.stopped(name, nil) }
        return result
    }

    /// A value as JSON parsed inside the engine's context.
    func value(_ v: A2UIJSON) throws(ComposedTreeProblems) -> JSValue {
        try invoke(json, "parse", [v.serialized])
    }

    /// A value the engine gave, through its JSON.
    func swift(_ v: JSValue, _ name: String) throws(ComposedTreeProblems) -> A2UIJSON {
        let text = try invoke(json, "stringify", [v])
        guard text.isString, let s = text.toString(), let parsed = try? A2UIJSON.parse(s) else { throw Self.stopped(name, nil) }
        return parsed
    }

    /// What one of core's functions gives, or its `problems` thrown.
    func outcome(_ name: String, _ args: [Any]) throws(ComposedTreeProblems) -> A2UIJSON {
        let out = try swift(invoke(engine, name, args), name)
        if let problems = out["problems"] { throw Self.problems(problems) }
        return out
    }

    static func problems(_ list: A2UIJSON) -> ComposedTreeProblems {
        ComposedTreeProblems(problems: (list.array ?? []).map {
            ComposedTreeProblem(path: $0["path"]?.string ?? "", message: $0["message"]?.string ?? "", refusal: $0["refusal"])
        })
    }

    static func stopped(_ name: String, _ e: JSValue?) -> ComposedTreeProblems {
        ComposedTreeProblems(problems: [ComposedTreeProblem(path: "", message: "Ouro Fluid's engine stopped in \(name): \(e?.toString() ?? "it gave nothing").")])
    }
}

/// A program lowered and checked against a catalog by ``OuroFluid/compile(_:catalog:)``, held in the engine that lowered
/// it, which runs it. Core's `CompiledFluid`. A run is plain JSON (`{ values, stack }`) that you keep.
public final class CompiledFluid {
    /// The engine that lowered it.
    public let engine: OuroFluid
    /// The program as given, which a live edit patches (``OuroFluid/patch(_:with:)``).
    public let program: A2UIJSON
    let lowered: JSValue

    init(engine: OuroFluid, lowered: JSValue, program: A2UIJSON) {
        (self.engine, self.lowered, self.program) = (engine, lowered, program)
    }

    /// A run at the program's start: every state at its start value, on the start view. Core's `startRun`.
    public func startRun() throws(ComposedTreeProblems) -> A2UIJSON {
        try engine.outcome("startRun", [lowered])
    }

    /// Every problem with a run you kept or were given, before it renders, takes a press or a write: empty when it fits
    /// this program. Mend one with ``carryRun(_:)``. Core's `runProblems`.
    public func runProblems(_ run: A2UIJSON) -> [ComposedTreeProblem] {
        do throws(ComposedTreeProblems) {
            let list = try engine.swift(engine.invoke(engine.engine, "runProblems", [lowered, engine.value(run)]), "runProblems")
            return OuroFluid.problems(list).problems
        } catch {
            return error.problems
        }
    }

    /// What the person sees now: the tree of the view they are on, checked against the catalog, its data model, and when
    /// it next changes by itself. Core's `renderFluid`.
    public func render(data: A2UIJSON, run: A2UIJSON, now: Int) throws(ComposedTreeProblems) -> OuroFluid.Render {
        let out = try engine.outcome("renderFluid", [lowered, engine.value(data), engine.value(run), NSNumber(value: now)])
        let tree = try ComposedNode(json: out["tree"] ?? .null)
        return OuroFluid.Render(tree: tree, data: out["data"] ?? .object(A2UIObject()), wakeAt: out["wakeAt"]?.number)
    }

    /// What a press does, all or nothing: the run after the event's steps, and where focus goes when the view changed.
    /// A press never reaches the app. Core's `pressFluid`.
    public func press(_ press: FluidPress, data: A2UIJSON, run: A2UIJSON, now: Int) throws(ComposedTreeProblems) -> OuroFluid.Move {
        try self.press(press.json, data: data, run: run, now: now)
    }

    /// The press above with the press as JSON, as a host that receives presses gives it.
    public func press(_ press: A2UIJSON, data: A2UIJSON, run: A2UIJSON, now: Int) throws(ComposedTreeProblems) -> OuroFluid.Move {
        let out = try engine.outcome("pressFluid", [lowered, engine.value(data), engine.value(run), engine.value(press), NSNumber(value: now)])
        return OuroFluid.Move(run: out["run"] ?? .null, focus: out["focus"]?.string, anchor: out["anchor"]?.string)
    }

    /// The run after a field wrote `value` at `pointer` in a render's data model. A write under ``OuroFluid/stateRoot``
    /// sets the text or flag state it names; any other write is the app's data and leaves the run as it was. Core's
    /// `writeFluid`.
    public func write(_ value: A2UIJSON, at pointer: String, run: A2UIJSON) throws(ComposedTreeProblems) -> A2UIJSON {
        try engine.outcome("writeFluid", [lowered, engine.value(run), pointer, engine.value(value)])["run"] ?? .null
    }

    /// A run carried to this lowering of its program, as a live patch gives: each value whose state keeps its name and
    /// type stays, and the person stays on each view still there. It takes any JSON and gives a run ``runProblems(_:)``
    /// accepts, so it also mends a run kept from elsewhere. Core's `carryRun`.
    public func carryRun(_ run: A2UIJSON) throws(ComposedTreeProblems) -> A2UIJSON {
        try engine.outcome("carryRun", [lowered, engine.value(run)])
    }

    /// The reads the host runs for the surface as it stands, each through the app's own read action. Core's `fluidReads`.
    public func reads(data: A2UIJSON, run: A2UIJSON, now: Int) throws(ComposedTreeProblems) -> [OuroFluid.Read] {
        let out = try engine.outcome("fluidReads", [lowered, engine.value(data), engine.value(run), NSNumber(value: now)])
        return (out["reads"]?.array ?? []).map {
            OuroFluid.Read(path: $0["path"]?.string ?? "", action: $0["action"]?.string ?? "", input: $0["input"]?.object ?? A2UIObject())
        }
    }
}
#endif
