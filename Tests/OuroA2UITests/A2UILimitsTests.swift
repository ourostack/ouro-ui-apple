import Foundation
@testable import OuroA2UI
import Testing

/// The bounds every kit shares, so no stream, tree or update can exhaust the stack or memory (ouro-ui-core#100, #204
/// and #205): a surface resolves at most ``A2UI/maxDepth`` components deep, to ``A2UI/maxNodes`` nodes and
/// ``A2UI/maxSize`` of data, and the validators refuse a value nested more than ``ComposedTree/maxNesting`` lists and
/// objects deep, which the reader reads past. Core's cases hold one stream past each limit (``ConformanceTests``,
/// ``ComposedUpdateTests``); these hold each limit's edge.
@Suite struct A2UILimitsTests {
    static var catalog: A2UICatalog { get throws { try A2UICatalog(json: ConformanceTests.load("catalog.json")) } }
    static var app: A2UICatalog { get throws { try A2UICatalog(json: ConformanceTests.load("recipe.catalog.json")) } }

    static let tooDeep = "This value is more than 256 lists and objects deep; nest less."
    static let tooDeepPointer = "This pointer goes more than 256 lists and objects deep; nest less."

    /// Runs `body` on a thread with a 512 KiB stack, a secondary thread's default on Apple platforms (Apple's Threading
    /// Programming Guide, "Thread Costs"), so a walk that recursed once per level of a deep value would overflow it.
    static func onSmallStack<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { done in
            let thread = Thread { done.resume(returning: body()) }
            thread.stackSize = 512 * 1024
            thread.start()
        }
    }

    /// `depth` lists, each holding the next, the innermost holding `inner`.
    static func lists(_ depth: Int, holding inner: A2UIJSON = .number(1)) -> A2UIJSON {
        (0..<depth).reduce(inner) { v, _ in .array([v]) }
    }

    /// `depth` objects, each holding the next at `a`, the innermost holding `inner`.
    static func objects(_ depth: Int, holding inner: A2UIJSON = .number(1)) -> A2UIJSON {
        (0..<depth).reduce(inner) { v, _ in .object(["a": v]) }
    }

    /// `segment` written `count` times, such as a pointer of `count` segments.
    static func repeated(_ segment: String, _ count: Int) -> String { String(repeating: segment, count: count) }

    static func message(_ key: String, _ body: A2UIObject) -> A2UIJSON { .object(["version": .string("1.0"), key: .object(body)]) }

    /// A stream that creates surface s with `components` and `data`, then sends `then`.
    static func stream(_ components: [A2UIJSON], data: A2UIObject = [:], then: [A2UIJSON] = []) throws -> A2UIJSON {
        let create = message("createSurface", ["surfaceId": .string("s"), "catalogId": .string(try catalog.catalogID),
                                               "dataModel": .object(data), "components": .array(components)])
        return .array([create] + then)
    }

    static func component(_ id: String, _ component: String, _ props: A2UIObject = [:]) -> A2UIJSON {
        var o: A2UIObject = ["id": .string(id), "component": .string(component)]
        for (k, v) in props.pairs { o[k] = v }
        return .object(o)
    }

    /// `count` Cards, root, c1, c2 and on, each holding the next.
    static func chain(_ count: Int) -> [A2UIJSON] {
        (0..<count).map { i in component(i == 0 ? "root" : "c\(i)", "Card", ["children": .array(i + 1 < count ? [.string("c\(i + 1)")] : [])]) }
    }

    /// `count` composed Cards, n0 to n(count - 1), each holding the next as its one child.
    static func composedChain(_ count: Int) -> A2UIJSON {
        (0..<count).reversed().reduce(nil as A2UIJSON?) { inner, i in
            .object(["id": .string("n\(i)"), "component": .string("Card"), "props": .object([:]), "children": .array(inner.map { [$0] } ?? [])])
        }!
    }

    static func problems(_ messages: A2UIJSON) throws -> [String] { A2UI.validate(messages, catalog: try catalog).map(\.description) }

    static func problem(path: String, _ message: String) -> String { A2UIProblem(path: path, message: message).description }

    static func problem(surface: String, path: String, _ message: String) -> String {
        A2UIProblem(surfaceId: surface, path: path, message: message).description
    }

    // MARK: The reader

    @Test func theReaderReadsAsDeepAsMaxReadDepthAndRefusesDeeper() throws {
        #expect(A2UIJSON.maxReadDepth == 2 * ComposedTree.maxNesting)
        func read(_ text: String) -> String {
            do { return try A2UIJSON.parse(text).serialized } catch let e as A2UIJSONError { return "\(e.offset): \(e.reason)" } catch { return "\(error)" }
        }
        for (open, close) in [("[", "]"), (#"{"a":"#, "}")] {
            let deepest = Self.repeated(open, 512) + "1" + Self.repeated(close, 512)
            #expect(read(deepest) == deepest)
            #expect(read(Self.repeated(open, 513) + "1" + Self.repeated(close, 513)) == "\(open.utf8.count * 512): more than 512 lists and objects deep")
        }
        // An empty list or object is one level too.
        #expect(read(Self.repeated("[", 511) + "{}" + Self.repeated("]", 511)) == Self.repeated("[", 511) + "{}" + Self.repeated("]", 511))
        #expect(read(Self.repeated("[", 512) + "[]" + Self.repeated("]", 512)) == "512: more than 512 lists and objects deep")
    }

    /// The reader's other refusals, each at the byte where it stops, and a key written twice keeping its first place
    /// and its last value, as JavaScript's `JSON.parse` does.
    @Test(arguments: [
        ("", "0: unexpected end"),
        ("[1,2", "4: unexpected end"),
        (#"{"a" 1}"#, "5: expected :"),
        ("[1 2]", "3: expected , or ]"),
        (#"{"a":1 "b":2}"#, "7: expected , or }"),
        ("{1:2}", "1: expected a key"),
        (#"{"a":1,}"#, "7: expected a key"),
        ("[1,]", "3: expected a value"),
        ("[-]", "2: expected a value"),
        ("[tru]", "1: expected true"),
        (#"["\u12"]"#, #"4: bad \u escape"#),
        (#""abc"#, "4: unterminated string"),
        ("[] x", "3: text after the value"),
        (#" [ {"a" : [ [ ] , { } ] , "b":{"c":[1,{"d":null}]},"e":"x\n"} , [[[true]]] , -0.5 , "é" ] "#,
         #"[{"a":[[],{}],"b":{"c":[1,{"d":null}]},"e":"x\n"},[[[true]]],-0.5,"é"]"#),
        (#"{"a":1,"b":2,"a":3}"#, #"{"a":3,"b":2}"#),
    ])
    func theReaderReadsAndRefusesAsItDid(_ text: String, _ expected: String) {
        let got: String
        do { got = try A2UIJSON.parse(text).serialized } catch let e as A2UIJSONError { got = "\(e.offset): \(e.reason)" } catch { got = "\(error)" }
        #expect(got == expected)
    }

    @Test func aValueAsDeepAsTheReaderReadsIsReadWrittenComparedAndFreedOnASmallStack() async {
        for (open, close) in [("[", "]"), (#"{"a":"#, "}")] {
            let text = Self.repeated(open, 512) + "1" + Self.repeated(close, 512)
            let ok = await Self.onSmallStack {
                guard let a = try? A2UIJSON.parse(text), let b = try? A2UIJSON.parse(text),
                      let c = try? A2UIJSON.parse(text.replacingOccurrences(of: "1", with: "2")) else { return false }
                return a == b && a != c && a.serialized == text
            }
            #expect(ok, "\(open)")
        }
    }

    /// Equality is what it was: member for member in order, with Array's shortcut for a list that shares its storage.
    @Test func equalityKeepsOrderAndArraysShortcut() {
        let ab: A2UIJSON = .object(["a": .number(1), "b": .array([.null, .bool(true)])])
        #expect(ab == .object(["a": .number(1), "b": .array([.null, .bool(true)])]))
        #expect(ab != .object(["b": .array([.null, .bool(true)]), "a": .number(1)]))
        #expect(ab != .object(["a": .number(1), "b": .array([.null, .bool(false)])]))
        // Two lists, each with its own storage, compare their items, and NaN is unequal to itself.
        let nan = { A2UIJSON.array(Array(repeating: .number(.nan), count: 1)) }
        #expect(nan() != nan())
        let shared = nan()
        #expect(shared == shared)
    }

    // MARK: Nesting

    @Test func everyValidatorRefusesAValueAsDeepAsTheReaderReadsWithOneProblemOnASmallStack() async throws {
        let catalog = try Self.catalog
        let deep = Self.repeated("/0", 256)
        let got = await Self.onSmallStack { () -> [String] in
            let value = Self.lists(512)
            var out = A2UI.validate(value, catalog: catalog).map(\.description)
            out += ComposedTree.validate(value, catalog: catalog).map(\.description)
            out += ComposedTree.treeUpdateProblems(.object(["data": Self.lists(511)]), catalog: catalog).map(\.description)
            do throws(ComposedTreeProblems) { _ = try ComposedNode(json: value) } catch { out += error.problems.map(\.description) }
            let tree: A2UIJSON = .object(["id": .string("root"), "component": .string("Card"), "props": .object([:]), "children": .array([])])
            let ouro: A2UIJSON = .object(["version": .string("1"), "catalogId": .string(catalog.catalogID), "tree": tree, "data": Self.objects(512)])
            do throws(ComposedTreeProblems) { _ = try ComposedTree(ouro: ouro, catalog: catalog) } catch { out += error.problems.map(\.description) }
            do throws(ComposedTreeProblems) {
                _ = try ComposedTree(tree: tree, data: Self.objects(512), catalog: catalog)
            } catch { out += error.problems.map(\.description) }
            return out
        }
        let tree = { (path: String) in ComposedTreeProblem(path: path, message: Self.tooDeep).description }
        #expect(got == [
            Self.problem(path: deep, Self.tooDeep),
            tree(deep),
            tree("/data" + Self.repeated("/0", 255)),
            tree(deep),
            tree("/data" + Self.repeated("/a", 256)),
            tree("/data" + Self.repeated("/a", 256)),
        ])
    }

    @Test func aStreamNests256DeepAndNoDeeper() async throws {
        let catalog = try Self.catalog
        // The messages, a message, createSurface, its components and a component are five levels; @metadata is the rest.
        func text(metadata: A2UIJSON) throws -> A2UIJSON { try Self.stream([Self.component("root", "Text", ["text": .string("x"), "@metadata": metadata])]) }
        let at256 = try text(metadata: Self.lists(251))
        #expect(await Self.onSmallStack { A2UI.validate(at256, catalog: catalog).map(\.description) } == [])
        #expect(try Self.problems(text(metadata: Self.lists(252))) == [Self.problem(path: "/0/createSurface/components/0/@metadata" + Self.repeated("/0", 251), Self.tooDeep)])
        // A key's / and ~ are escaped in the path, as in any JSON pointer.
        #expect(try Self.problems(text(metadata: .object(["a/b~c": Self.lists(251)]))) == [Self.problem(path: "/0/createSurface/components/0/@metadata/a~1b~0c" + Self.repeated("/0", 250), Self.tooDeep)])
    }

    @Test func anUpdateDataModelWritesNoDeeperThan256() throws {
        func update(_ pointer: String, _ value: A2UIJSON) throws -> A2UIJSON {
            try Self.stream([Self.component("root", "Text", ["text": .string("Lemon orzo")])],
                            then: [Self.message("updateDataModel", ["surfaceId": .string("s"), "path": .string(pointer), "value": value])])
        }
        #expect(try Self.problems(update(Self.repeated("/a", 256), .number(1))) == [])
        #expect(try Self.problems(update(Self.repeated("/a", 257), .number(1))) == [Self.problem(surface: "s", path: "/1/updateDataModel/path", Self.tooDeepPointer)])
        // The value counts one level more for each segment of its pointer: 250 segments, then 6 lists, is 256.
        #expect(try Self.problems(update(Self.repeated("/a", 250), Self.lists(6))) == [])
        #expect(try Self.problems(update(Self.repeated("/a", 250), Self.lists(7))) == [Self.problem(surface: "s", path: "/1/updateDataModel/value" + Self.repeated("/0", 6), Self.tooDeep)])
    }

    @Test func aTreeNests256DeepAndNoDeeper() async throws {
        let catalog = try Self.catalog
        // Each node is an object whose props and children are one level more: 128 nodes nest 256 deep.
        let at256 = Self.composedChain(128)
        let read = await Self.onSmallStack { () -> String? in
            guard ComposedTree.validate(at256, catalog: catalog).isEmpty, let tree = try? ComposedTree(tree: at256, catalog: catalog),
                  let again = try? A2UINode(json: at256), tree.root == again else { return nil }
            return tree.root.json.serialized
        }
        #expect(read == at256.serialized)
        #expect(ComposedTree.validate(Self.composedChain(129), catalog: catalog) == [ComposedTreeProblem(path: Self.repeated("/children/0", 128), message: Self.tooDeep)])
    }

    @Test func anUpdateAppliesToATreeAsDeepAsTheLimitOnASmallStack() async throws {
        let catalog = try Self.catalog
        let tree = try ComposedTree(tree: Self.composedChain(128), catalog: catalog)
        // The innermost node becomes a Text, and a value lands 200 objects into the data model.
        let leaf: A2UIJSON = .object(["id": .string("n127"), "component": .string("Text"), "props": .object(["text": .string("end")]), "children": .array([])])
        let write: A2UIJSON = .object(["path": .string(Self.repeated("/a", 200)), "value": .number(1)])
        let update: A2UIJSON = .object(["nodes": .array([leaf]), "data": .array([write])])
        let applied = await Self.onSmallStack { () -> String? in
            guard let next = try? tree.applying(update, catalog: catalog) else { return nil }
            var node = next.root
            var depth = 1
            while let child = node.children.first {
                node = child
                depth += 1
            }
            return "\(depth) \(node.component) \(A2UI.get(next.data, Self.repeated("/a", 200)).map(\.serialized) ?? "nil")"
        }
        #expect(applied == "128 Text 1")
    }

    @Test func aFieldsPointerAndATreeUpdatesWritesGoNoDeeperThan256() throws {
        let app = try Self.app
        let c = try ConformanceTests.load("updates/invalid-update-too-nested-pointer.json")
        func field(_ pointer: String) throws -> A2UIJSON {
            var node = try #require(c["update"]?["nodes"]?.array?.first?.object)
            var props = try #require(node["props"]?.object)
            props["value"] = .string(pointer)
            node["props"] = .object(props)
            return .object(node)
        }
        #expect(try ComposedTree.validate(field(Self.repeated("/a", 256)), catalog: app) == [])
        #expect(try ComposedTree.validate(field(Self.repeated("/a", 257)), catalog: app) == [ComposedTreeProblem(path: "/props/value", message: Self.tooDeepPointer)])
        func data(_ pointer: String, _ value: A2UIJSON) -> [ComposedTreeProblem] {
            ComposedTree.treeUpdateProblems(.object(["data": .array([.object(["path": .string(pointer), "value": value])])]), catalog: app)
        }
        #expect(data(Self.repeated("/a", 256), .number(6)) == [])
        #expect(data(Self.repeated("/a", 250), Self.lists(6)) == [])
        #expect(data(Self.repeated("/a", 250), Self.lists(7)) == [ComposedTreeProblem(path: "/data/0/value" + Self.repeated("/0", 6), message: Self.tooDeep)])
        // The update itself is three levels (the update, data and an entry) above the value.
        #expect(data("/x", Self.lists(253)) == [])
        #expect(data("/x", Self.lists(254)) == [ComposedTreeProblem(path: "/data/0/value" + Self.repeated("/0", 253), message: Self.tooDeep)])
    }

    // MARK: Components deep, nodes and data

    @Test func aSurfaceIs24ComponentsDeepAndNoDeeper() async throws {
        let catalog = try Self.catalog
        #expect(A2UI.maxDepth == 24)
        #expect(try Self.problems(Self.stream(Self.chain(24))) == [])
        // A chain far longer than the limit is refused at the first component past it, without walking the rest.
        let long = try Self.stream(Self.chain(1000))
        let got = await Self.onSmallStack { A2UI.validate(long, catalog: catalog).map(\.description) }
        #expect(got == [Self.problem(surface: "s", path: "/0/createSurface/components/24", "The tree is more than 24 components deep at c24; nest less.")])
    }

    /// The tree a surface resolves to, without the validator: nil past a limit, which ``A2UI/resolveWithinLimits`` names.
    @Test func resolvingASurfacePastALimitGivesNoTree() throws {
        let catalog = try Self.catalog
        func surface(_ components: [A2UIJSON], data: A2UIObject = [:]) throws -> A2UISurfaceState {
            var surfaces = Ordered<A2UISurfaceState>()
            A2UI.apply(try Self.stream(components, data: data).array ?? [], to: &surfaces)
            return try #require(surfaces["s"])
        }
        #expect(try A2UI.resolve(surface(Self.chain(24)), catalog: catalog) != nil)
        #expect(try A2UI.resolve(surface(Self.chain(25)), catalog: catalog) == nil)
        #expect(throws: A2UIPastLimit.tooDeep(id: "c24")) { try A2UI.resolveWithinLimits(surface(Self.chain(25)), catalog: catalog, label: nil) }
        let wide = try surface([Self.component("root", "Stack", ["children": .object(["componentId": .string("row"), "path": .string("/rows")])]),
                                Self.component("row", "Text", ["text": .string("x")])],
                               data: ["rows": .array(Array(repeating: .number(0), count: 5000))])
        #expect(A2UI.resolve(wide, catalog: catalog) == nil)
        #expect(throws: A2UIPastLimit.tooBig(rest: "resolves to more than 5000 components; show fewer, or fewer list items.")) {
            try A2UI.resolveWithinLimits(wide, catalog: catalog, label: nil)
        }
    }

    @Test func aSurfaceResolvesTo5000NodesAndNoMore() throws {
        #expect(A2UI.maxNodes == 5000)
        // A template resolves its component once for each item of its list: root and 4,999 rows are 5,000 nodes.
        func rows(_ count: Int) throws -> A2UIJSON {
            try Self.stream([Self.component("root", "Stack", ["children": .object(["componentId": .string("row"), "path": .string("/rows")])]),
                             Self.component("row", "Text", ["text": .string("x")])],
                            data: ["rows": .array(Array(repeating: .number(0), count: count))])
        }
        #expect(try Self.problems(rows(4999)) == [])
        #expect(try Self.problems(rows(5000)) == [Self.problem(surface: "s", path: "", "Surface s resolves to more than 5000 components; show fewer, or fewer list items.")])
    }

    @Test func aSurfaceCopies1000000CharactersOfDataAndNoMore() throws {
        #expect(A2UI.maxSize == 1_000_000)
        // A text bound to the data costs one, and one more per UTF-16 code unit: 😀 is two, so 499,999 of them and an x
        // are 1,000,000 with the one, and 500,000 of them one more. Counting characters or UTF-8 bytes would differ.
        func text(_ t: String) throws -> A2UIJSON {
            try Self.stream([Self.component("root", "Text", ["text": .object(["@path": .string("/t")])])], data: ["t": .string(t)])
        }
        #expect(try Self.problems(text(Self.repeated("😀", 499_999) + "x")) == [])
        #expect(try Self.problems(text(Self.repeated("😀", 500_000))) == [Self.problem(surface: "s", path: "", "Surface s resolves to more than 1000000 characters of data; show less of it, or fewer list items.")])
    }

    /// A resolved surface past a limit is reported once for each surface, in the order the stream leaves them.
    @Test func eachSurfacePastALimitHasItsOwnProblem() throws {
        let catalog = try Self.catalog
        func create(_ id: String, _ components: [A2UIJSON]) -> A2UIJSON {
            Self.message("createSurface", ["surfaceId": .string(id), "catalogId": .string(catalog.catalogID), "components": .array(components)])
        }
        // root holds c1 and d, and d holds c1 again: the walk meets c1's chain once, but it resolves under d one deeper.
        var shared = Self.chain(24)
        shared[0] = Self.component("root", "Card", ["children": .array([.string("c1"), .string("d")])])
        shared.append(Self.component("d", "Card", ["children": .array([.string("c1")])]))
        let fine = create("fine", Self.chain(3))
        let got = A2UI.validate(.array([create("a", shared), fine, create("b", shared)]), catalog: catalog).map(\.description)
        let at = { (i: Int) in "/\(i)/createSurface/components/23" }
        #expect(got == [Self.problem(surface: "a", path: at(0), "The tree is more than 24 components deep at c23; nest less."),
                        Self.problem(surface: "b", path: at(2), "The tree is more than 24 components deep at c23; nest less.")])
    }
}
