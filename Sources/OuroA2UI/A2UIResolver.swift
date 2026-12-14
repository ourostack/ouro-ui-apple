import Foundation

/// `^\d+$`: a JSON pointer token that indexes an array.
func isIndex(_ s: String) -> Bool { !s.isEmpty && s.unicodeScalars.allSatisfy { $0 >= "0" && $0 <= "9" } }

/// What an app's resolver is asked to name: one prepared input of a button that confirms.
public struct A2UILabelContext: Sendable {
    public let action: String
    public let field: String
    /// The prepared value, as text: the id.
    public let value: String
    /// Every prepared input of the button.
    public let input: A2UIObject
}

/// The app's own word for an id, from its own data, such as a recipe's title for `rcp_lemon_orzo`; nil leaves the field
/// to the agent's `shownAs` name, then to the id itself. Asked for each id field a confirm sheet shows (one whose
/// catalog input has `shownAs`), and it wins over what the agent prepared, since the agent's text is the one thing the
/// person can't check. Every other row shows exactly what will be sent.
public typealias A2UILabelResolver = @Sendable (A2UILabelContext) -> String?

/// A resolved node: the component, its props with every binding resolved and defaults filled, and its children. Its
/// ``json`` is core's reference tree, which the conformance cases check.
public struct A2UINode: Sendable, Equatable {
    /// The component id it came from (a template's id for each of its instances); the action message a button sends
    /// names it as `sourceComponentId`.
    public let id: String
    public let component: String
    public let props: A2UIObject
    public let children: [A2UINode]

    /// A node of the composed tree. Check a tree your own code built with ``ComposedTree/validate(_:catalog:path:)``
    /// (or build it with ``ComposedTree/init(tree:data:catalog:)``) before you draw it.
    public init(id: String, component: String, props: A2UIObject, children: [A2UINode] = []) {
        self.id = id
        self.component = component
        self.props = props
        self.children = children
    }

    public var json: A2UIJSON {
        // The nodes being written, innermost last, each with its children written so far: the walk keeps its own stack,
        // so a tree as deep as ComposedTree.maxNesting lets it go is written on any thread's stack.
        var open: [(node: A2UINode, written: [A2UIJSON])] = [(self, [])]
        while true {
            let (node, written) = open[open.count - 1]
            if written.count < node.children.count {
                open.append((node.children[written.count], []))
                continue
            }
            open.removeLast()
            let json = A2UIJSON.object(["id": .string(node.id), "component": .string(node.component), "props": .object(node.props), "children": .array(written)])
            if open.isEmpty { return json }
            open[open.count - 1].written.append(json)
        }
    }

    public func text(_ key: String) -> String { props[key]?.string ?? "" }
}

/// One surface's state: its catalog, its components by id and its data model.
public struct A2UISurfaceState: Sendable {
    public var catalogID: String
    var components = Ordered<A2UIObject>()
    public var data: A2UIJSON
}

// The three limits every kit shares, with the same words, so every kit refuses the same streams (ouro-ui-core#100,
// ouro-ui-core#204). A stream nested past ComposedTree.maxNesting is refused before any of them is counted.
extension A2UI {
    /// How many components deep a surface's tree may go. A stream names children by id, so no JSON nesting limit bounds
    /// the tree's depth. ``validate(_:catalog:)`` counts it on its walk from root, where it first meets each component,
    /// and again in the tree each surface resolves to, where a child two components share sits under each of them and
    /// can go deeper. Past it a stream is refused, so neither a long chain nor a shared child can exhaust the stack.
    /// Core's `MAX_DEPTH`.
    public static let maxDepth = 24

    /// How many nodes one surface may resolve to. A child that components share, or a template over a list, resolves
    /// once for each place it appears; a surface past it is refused, so no stream can exhaust memory or hang the screen.
    /// Core's `MAX_NODES`.
    public static let maxNodes = 5000

    /// How much one surface may copy out of its data model and its messages. Each value a node shows or sends costs
    /// one, a text one more per UTF-16 code unit, a list one more per item, and an object one more per key and per code
    /// unit of the key; each item and each key's value then costs its own. A value bound to the data is copied into
    /// every node that shows it, so a template over a long list multiplies it; a surface past it is refused, so no
    /// stream can exhaust memory. Core's `MAX_SIZE`.
    public static let maxSize = 1_000_000

    /// The problem at the first component past ``maxDepth``, in the words the kits share.
    static func deepAt(_ id: String) -> String { "The tree is more than \(maxDepth) components deep at \(id); nest less." }
}

/// Why a surface doesn't resolve: it goes past ``A2UI/maxDepth``, ``A2UI/maxNodes`` or ``A2UI/maxSize``. Core's
/// `TooDeep` and `TooBig`.
enum A2UIPastLimit: Error, Equatable {
    /// More components deep than ``A2UI/maxDepth``; `id` is the first component past it.
    case tooDeep(id: String)
    /// More nodes or more data than a surface may resolve to; `rest` follows "Surface <id>" in the problem.
    case tooBig(rest: String)
}

extension A2UI {
    /// Reads a JSON pointer (RFC 6901). A missing value is nil.
    public static func get(_ data: A2UIJSON, _ pointer: String) -> A2UIJSON? {
        if pointer.isEmpty || pointer == "/" { return data }
        var cur: A2UIJSON? = data
        for raw in tokens(pointer) {
            switch cur {
            case .array(let a)?:
                cur = isIndex(raw) ? Int(raw).flatMap { $0 < a.count ? a[$0] : nil } : nil
            case .object(let o)?: cur = o[raw]
            default: return nil
            }
            if cur == nil { return nil }
        }
        return cur
    }

    /// Writes a JSON pointer, creating objects on the way; null deletes.
    public static func set(_ data: A2UIJSON, _ pointer: String, _ value: A2UIJSON) -> A2UIJSON {
        if pointer.isEmpty || pointer == "/" { return value == .null ? .object(A2UIObject()) : value }
        // A pointer that names an object's prototype writes nothing, as core's setPointer (ouro-ui-core#91).
        if !isSafePointer(pointer) { return data }
        let root: A2UIJSON = (data.isObject || data.array != nil) ? data : .object(A2UIObject())
        return write(root, tokens(pointer), value)
    }

    /// Whether no segment of a pointer, absolute or relative, is `__proto__`, `constructor` or `prototype`, which in
    /// JavaScript would reach an object's prototype instead of the data. Every kit refuses them, so every kit refuses the
    /// same trees and streams (ouro-ui-core#91). Core's `isSafePointer`.
    public static func isSafePointer(_ pointer: String) -> Bool {
        !tokens(pointer).contains { $0 == "__proto__" || $0 == "constructor" || $0 == "prototype" }
    }

    /// Whether a pointer stays in the data: absolute, and safe. Core's `isDataPointer`.
    public static func isDataPointer(_ pointer: String) -> Bool { startsAtRoot(pointer) && isSafePointer(pointer) }

    /// JavaScript's `startsWith("/")`: the first scalar is "/", whatever combining mark follows it.
    static func startsAtRoot(_ pointer: String) -> Bool { pointer.unicodeScalars.first == "/" }

    /// A pointer's segments, unescaped. Core's `segments`.
    static func segments(_ pointer: String) -> [String] { tokens(pointer) }

    private static func tokens(_ pointer: String) -> [String] {
        // By Unicode scalar, as JavaScript splits by code unit: a String splits by Character, and a combining mark
        // after "/" would join it and hide the segment boundary.
        var body = pointer.unicodeScalars[...]
        if body.first == "/" { body = body.dropFirst() }
        return body.split(separator: "/", omittingEmptySubsequences: false).map {
            String(String.UnicodeScalarView($0))
                .replacingOccurrences(of: "~1", with: "/", options: .literal)
                .replacingOccurrences(of: "~0", with: "~", options: .literal)
        }
    }

    /// Writes `value` at `keys` under `root`, a list or an object: down the keys, keeping each list and object passed,
    /// then back up, putting each changed one in its place. The walk keeps its own stack, so a pointer as long as
    /// ComposedTree.maxNesting lets it go is written on any thread's stack.
    private static func write(_ root: A2UIJSON, _ keys: [String], _ value: A2UIJSON) -> A2UIJSON {
        enum Passed {
            case list([A2UIJSON], Int)
            case object(A2UIObject, String)
        }
        var passed: [Passed] = []
        var node = root
        var written: A2UIJSON?
        for (n, k) in keys.enumerated() {
            let last = n == keys.count - 1
            if case .array(var a) = node, isIndex(k), let i = Int(k) {
                if last, value == .null {
                    if i < a.count { a.remove(at: i) }
                    written = .array(a)
                    break
                }
                while a.count <= i { a.append(.null) }
                if last {
                    a[i] = value
                    written = .array(a)
                    break
                }
                passed.append(.list(a, i))
                node = a[i]
            } else if case .object(var o) = node {
                if last {
                    o[k] = value == .null ? nil : value
                    written = .object(o)
                    break
                }
                passed.append(.object(o, k))
                node = o[k] ?? .null
            } else {
                // A list under a key that isn't an index: it stays as it is, and so does everything above it.
                written = node
                break
            }
            if !node.isObject, node.array == nil { node = .object(A2UIObject()) }
        }
        var result = written ?? node
        while let step = passed.popLast() {
            switch step {
            case .list(var a, let i):
                a[i] = result
                result = .array(a)
            case .object(var o, let k):
                o[k] = result
                result = .object(o)
            }
        }
        return result
    }

    /// A2UI's type conversion to a string: numbers and booleans as written, null and missing as "", others as JSON.
    public static func text(_ v: A2UIJSON?) -> String {
        switch v {
        case nil, .null?: ""
        case .string(let s)?: s
        case .number(let n)?: A2UIJSON.numberText(n)
        case .bool(let b)?: b ? "true" : "false"
        case let other?: other.serialized
        }
    }

    /// Applies a stream to surfaces. Validate first: a stream the validator rejects applies only in part.
    static func apply(_ messages: [A2UIJSON], to surfaces: inout Ordered<A2UISurfaceState>) {
        for m in messages {
            if let b = m["createSurface"]?.object {
                var s = A2UISurfaceState(catalogID: text(b["catalogId"]), data: b["dataModel"] ?? .object(A2UIObject()))
                for c in b["components"]?.array ?? [] { if let o = c.object { s.components[text(o["id"])] = o } }
                surfaces[text(b["surfaceId"])] = s
            } else if let b = m["updateComponents"]?.object, var s = surfaces[text(b["surfaceId"])] {
                for c in b["components"]?.array ?? [] { if let o = c.object { s.components[text(o["id"])] = o } }
                surfaces[text(b["surfaceId"])] = s
            } else if let b = m["updateDataModel"]?.object, var s = surfaces[text(b["surfaceId"])] {
                s.data = set(s.data, b["path"]?.string ?? "/", b["value"] ?? .null)
                surfaces[text(b["surfaceId"])] = s
            } else if let b = m["deleteSurface"]?.object {
                surfaces[text(b["surfaceId"])] = nil
            }
        }
    }

    private static func scoped(_ scope: String, _ p: String) -> String {
        startsAtRoot(p) ? p : p.isEmpty ? scope : "\(scope)/\(p)"
    }

    private static func value(_ data: A2UIJSON, _ scope: String, _ v: A2UIJSON?) -> A2UIJSON? {
        if isBinding(v), let p = v?["@path"]?.string { return get(data, scoped(scope, p)) }
        return v
    }

    /// One surface as every renderer must show it; nil when it has no root yet, or when it resolves past ``maxDepth``,
    /// ``maxNodes`` or ``maxSize``, which ``validate(_:catalog:)`` refuses. `label` is the app's own word for an id (see
    /// ``A2UILabelContext``); it wins over the name the agent prepared.
    public static func resolve(_ surface: A2UISurfaceState, catalog cat: A2UICatalog, label: A2UILabelResolver? = nil) -> A2UINode? {
        try? resolveWithinLimits(surface, catalog: cat, label: label)
    }

    /// One surface as every renderer must show it, nil when it has no root yet, or the limit it goes past. Core's
    /// `resolveSurface`: it recurses once per level of the tree, counting the depth (root is 1, and the first node past
    /// ``maxDepth`` is refused before it resolves), the nodes and the data each node copies, so even a stream nobody
    /// validated can't exhaust the stack or memory.
    static func resolveWithinLimits(_ surface: A2UISurfaceState, catalog cat: A2UICatalog, label: A2UILabelResolver?) throws(A2UIPastLimit) -> A2UINode? {
        guard let root = surface.components["root"] else { return nil }
        let data = surface.data
        var nodes = 0
        var left = maxSize
        func spend(_ cost: Int) throws(A2UIPastLimit) {
            left -= cost
            if left < 0 { throw .tooBig(rest: "resolves to more than \(maxSize) characters of data; show less of it, or fewer list items.") }
        }
        // A value the tree copies, charged before it is copied; the walk stops as soon as the budget runs out.
        func take(_ v: A2UIJSON?) throws(A2UIPastLimit) -> A2UIJSON? {
            var todo: [A2UIJSON?] = [v]
            while let x = todo.popLast() {
                try spend(1)
                switch x {
                case .string(let s)?: try spend(s.utf16.count)
                case .array(let a)?:
                    try spend(a.count)
                    for y in a { todo.append(y) }
                case .object(let o)?:
                    for (k, y) in o.pairs {
                        try spend(k.utf16.count + 1)
                        todo.append(y)
                    }
                default: break
                }
            }
            return v
        }
        func node(_ comp: A2UIObject, _ scope: String, _ depth: Int) throws(A2UIPastLimit) -> A2UINode {
            if depth > maxDepth { throw .tooDeep(id: text(comp["id"])) }
            nodes += 1
            if nodes > maxNodes { throw .tooBig(rest: "resolves to more than \(maxNodes) components; show fewer, or fewer list items.") }
            let name = text(comp["component"])
            let spec = cat.component(name)!
            var props = A2UIObject()
            var children: [A2UINode] = []
            for p in spec.props {
                let raw = comp[p.name]
                if p.isPath {
                    props[p.name] = .string(isBinding(raw) ? absolute(scoped(scope, raw?["@path"]?.string ?? "")) : "")
                    continue
                }
                switch p.kind {
                case .string:
                    if raw != nil { props[p.name] = .string(text(try take(value(data, scope, raw)))) }
                    else if p.required { props[p.name] = .string("") }
                case .strings:
                    var texts: [A2UIJSON] = []
                    for v in try take(value(data, scope, raw))?.array ?? [] { texts.append(.string(text(v))) }
                    props[p.name] = .array(texts)
                case .boolean(let d):
                    let v = raw == nil ? .bool(d) : value(data, scope, raw)
                    props[p.name] = .bool(v == .bool(true))
                case .enumeration(_, let d):
                    props[p.name] = .string(raw?.string ?? d)
                case .level(let d):
                    props[p.name] = .number(raw?.number ?? Double(d))
                case .terms:
                    let v = try take(value(data, scope, raw))
                    let bound = isBinding(raw)
                    let base = bound ? scoped(scope, raw?["@path"]?.string ?? "") : scope
                    var items: [A2UIJSON] = []
                    for (i, it) in (v?.array ?? []).enumerated() {
                        let s = bound ? "\(base)/\(i)" : scope
                        let term = text(try take(value(data, s, it.object?["term"])))
                        let detail = text(try take(value(data, s, it.object?["detail"])))
                        items.append(.object(["term": .string(term), "detail": .string(detail)]))
                    }
                    props[p.name] = .array(items)
                case .children:
                    if let ids = raw?.array {
                        for id in ids { if let c = surface.components[text(id)] { children.append(try node(c, scope, depth + 1)) } }
                    } else if let t = raw?.object {
                        let base = scoped(scope, text(t["path"]))
                        if let list = get(data, base)?.array, let tpl = surface.components[text(t["componentId"])] {
                            for i in list.indices { children.append(try node(tpl, "\(base)/\(i)", depth + 1)) }
                        }
                    }
                case .action, .input:
                    break
                }
            }
            if name == "ActionButton" {
                // Bindings stay bindings here; once the tree is whole, live() reads those no field writes and adds the
                // catalog's props.
                let id = text(comp["action"])
                var input = A2UIObject()
                if !cat.action(id)!.isPersonOnly, let given = comp["input"]?.object {
                    for (k, v) in given.pairs {
                        if isBinding(v) {
                            input[k] = .object(["@path": .string(absolute(scoped(scope, v["@path"]?.string ?? "")))])
                        } else {
                            _ = try take(v)
                            input[k] = v
                        }
                    }
                }
                props["action"] = .string(id)
                props["input"] = .object(input)
            }
            if let label = comp["@accessibility"]?.object?["label"] { props["@label"] = .string(text(try take(value(data, scope, label)))) }
            return A2UINode(id: text(comp["id"]), component: name, props: props, children: children)
        }
        return try live(cat, node(root, "", 1), data: data, label: label, take: take)
    }

    /// A pointer that starts at the data model's root.
    private static func absolute(_ p: String) -> String { startsAtRoot(p) ? p : "/\(p)" }

    /// The tree with each button input bound to a path no field writes read from the data now, as before fields
    /// existed; one bound to a field the person fills in stays bound, so a press sends their answer
    /// (``ComposedTree/resolveButton(_:data:)``). Each value it reads is charged to the surface's budget. Core's `live`.
    private static func live(_ cat: A2UICatalog, _ tree: A2UINode, data: A2UIJSON, label: A2UILabelResolver?,
                             take: (A2UIJSON?) throws(A2UIPastLimit) -> A2UIJSON?) throws(A2UIPastLimit) -> A2UINode {
        var written = Set<String>()
        func collect(_ n: A2UINode) {
            if inputComponents.contains(n.component), let path = n.props["value"]?.string { written.insert(path) }
            n.children.forEach(collect)
        }
        collect(tree)
        func fix(_ n: A2UINode) throws(A2UIPastLimit) -> A2UINode {
            var children: [A2UINode] = []
            for c in n.children { children.append(try fix(c)) }
            guard n.component == "ActionButton", let prepared = n.props["input"]?.object else {
                return A2UINode(id: n.id, component: n.component, props: n.props, children: children)
            }
            var rest = n.props
            rest["action"] = nil
            rest["input"] = nil
            rest["@label"] = nil
            // A value read from the data is a value: one shaped like a binding is sent as its text, never followed.
            func read(_ p: String) throws(A2UIPastLimit) -> A2UIJSON {
                let v = try take(get(data, p)) ?? .null
                return isBinding(v) ? .string(text(v)) : v
            }
            var input = A2UIObject()
            for (k, v) in prepared.pairs {
                if isBinding(v), let p = v["@path"]?.string, !written.contains(p) { input[k] = try read(p) } else { input[k] = v }
            }
            // The catalog's props, computed once per button, so the app's label resolver is asked once per field.
            var props = rest
            for (k, v) in ComposedTree.actionButtonProps(cat, action: text(n.props["action"]), prepared: input, label: label).pairs { props[k] = v }
            if let l = n.props["@label"] { props["@label"] = l }
            return A2UINode(id: n.id, component: n.component, props: props, children: children)
        }
        return try fix(tree)
    }

    /// Every surface a stream leaves, resolved, or the validator's problems when it has any. Use
    /// ``resolveSurfaces(_:catalog:label:)`` for each surface's data model too, which its fields start from.
    public static func resolve(_ messages: A2UIJSON, catalog cat: A2UICatalog, label: A2UILabelResolver? = nil) -> Result<[(String, A2UINode?)], A2UIProblems> {
        resolveSurfaces(messages, catalog: cat, label: label).map { $0.map { ($0.id, $0.node) } }
    }

    /// Every surface a stream leaves, with its tree and its data model, or the validator's problems when it has any.
    public static func resolveSurfaces(_ messages: A2UIJSON, catalog cat: A2UICatalog, label: A2UILabelResolver? = nil) -> Result<[A2UIResolvedSurface], A2UIProblems> {
        let problems = validate(messages, catalog: cat)
        if !problems.isEmpty { return .failure(A2UIProblems(problems: problems)) }
        var surfaces = Ordered<A2UISurfaceState>()
        apply(messages.array ?? [], to: &surfaces)
        return .success(surfaces.pairs.map { A2UIResolvedSurface(id: $0.0, node: resolve($0.1, catalog: cat, label: label), data: $0.1.data) })
    }

    /// The A2UI `action` message a composed button sends when the person presses it (after confirming, for a
    /// consequential one). Nil for a person-only button, which sends none, and for a consequential one not confirmed.
    public static func actionMessage(surfaceId: String, button: A2UINode, timestamp: String, confirmed: Bool = false) -> A2UIJSON? {
        PersonPress.of(button, confirmed: confirmed).map { actionMessage(surfaceId: surfaceId, press: $0, timestamp: timestamp) }
    }

    /// ``actionMessage(surfaceId:button:timestamp:confirmed:)``, saying how the press arrived: the same message from
    /// every origin, with the origin in `metadata.extensions`. Core's `actionMessage({ ..., origin })`.
    public static func actionMessage(surfaceId: String, button: A2UINode, timestamp: String, confirmed: Bool = false,
                                     origin: A2UIPressOrigin) -> A2UIJSON? {
        PersonPress.of(button, confirmed: confirmed, origin: origin).map { actionMessage(surfaceId: surfaceId, press: $0, timestamp: timestamp) }
    }

    /// A press wrapped in A2UI's `action` message: named after the action, the prepared input as its context, and in
    /// `metadata.extensions` the consent class, that the person pressed it and, when the press says, how it arrived.
    public static func actionMessage(surfaceId: String, press: PersonPress, timestamp: String) -> A2UIJSON {
        var ext: A2UIObject = ["consent": .string(press.consent), "by": .string("person")]
        if press.confirmed { ext["confirmed"] = .bool(true) }
        if let origin = press.origin { ext["origin"] = .string(origin.rawValue) }
        return .object([
            "version": .string(version),
            "action": .object([
                "name": .string(press.action),
                "surfaceId": .string(surfaceId),
                "sourceComponentId": .string(press.sourceComponentId),
                "timestamp": .string(timestamp),
                "userMessage": .string(press.label),
                "context": .object(press.input),
                "metadata": .object(["extensions": .object([actionExtensionKey: .object(ext)])]),
            ]),
        ])
    }
}

/// A surface a stream leaves: its id, its tree (nil until it has a root) and its data model, which the tree's fields
/// start from. Draw it with ``A2UISurface/init(_:now:onAction:onHandoff:)``.
public struct A2UIResolvedSurface: Sendable, Equatable {
    /// The surface's id, which each action message names.
    public let id: String
    /// The surface's tree; nil until it has a root.
    public let node: A2UINode?
    /// The surface's data model: `createSurface`'s `dataModel` with each `updateDataModel` applied.
    public let data: A2UIJSON
}

/// The problems a stream that doesn't validate has.
public struct A2UIProblems: Error, Sendable, Equatable {
    public let problems: [A2UIProblem]
}
