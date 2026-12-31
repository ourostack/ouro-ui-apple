import Foundation
import OuroHX

/// What a screen tells the app a person did. Core's `ScreenEventMessage`.
public struct OuroScreenEvent: Sendable, Equatable {
    /// The id of the node they did it to.
    public let id: String
    /// What they did, such as `press`.
    public let event: String
    /// The event's fields; nil when it has none.
    public let value: A2UIObject?
    /// How it arrived, for the app's record only. A program can send any of them, so it proves nothing.
    public let origin: A2UIPressOrigin?

    public init(id: String, event: String, value: A2UIObject? = nil, origin: A2UIPressOrigin? = nil) {
        self.id = id
        self.event = event
        self.value = value
        self.origin = origin
    }

    /// The message as core's checks read it.
    public var json: A2UIJSON {
        var o: A2UIObject = ["id": .string(id), "event": .string(event)]
        if let value { o["value"] = .object(value) }
        if let origin { o["origin"] = .string(origin.rawValue) }
        return .object(o)
    }
}

// MARK: The tree

extension OuroScreenCatalog {
    /// Every problem in a screen's tree: what ``ComposedTree/validate(_:catalog:path:)`` finds, an id used twice, and a
    /// part without a well-formed name. Empty means it draws. Core's `screenTreeProblems`.
    public func treeProblems(_ tree: A2UIJSON) -> [ComposedTreeProblem] {
        // A screen has no actions: a press goes to the app's own code as an event.
        var problems = ComposedTree.validate(tree, catalog: shown)
        // The check above has said so, and the walk below isn't safe on a tree this deep.
        if ComposedTree.tooNestedAt(tree) != nil { return problems }
        func fail(_ path: String, _ message: String) { problems.append(ComposedTreeProblem(path: path, message: message)) }
        var seen = Set<[UInt8]>()
        func visit(_ node: A2UIJSON, _ at: String) {
            // The check above has said what is wrong with one that isn't a node.
            guard let o = node.object, let id = o["id"]?.string, let name = o["component"]?.string, let props = o["props"]?.object, let children = o["children"]?.array else { return }
            if !seen.insert(bytes(id)).inserted {
                fail("\(at)/id", "\(A2UIJSON.string(id).serialized) is another node's id. Fix: give each its own, and never one that meant something else.")
            }
            let part = part(name)
            if let part, let key = part.namedBy {
                let words = props[key]
                if let label = props["@label"]?.string {
                    // The check above has read the label itself. What it can't know is which words this part shows.
                    if name.hasPrefix("Screen."), let shown = words?.string, OuroAccessibleName.fault(label) == nil, let fault = OuroAccessibleName.fault(label, visible: shown) {
                        fail("\(at)/props/@label", "@label \(fault)")
                    }
                } else if let words = words?.string {
                    if let fault = OuroAccessibleName.fault(words) { fail("\(at)/props/\(key)", "\(key) \(fault)") }
                } else if words == nil, part.spec.props.first(where: { $0.name == key })?.required != true {
                    fail("\(at)/props/\(key)", "\(name) needs \(key) or an @label: a screen reader speaks it.")
                }
            }
            for key in part?.alsoSpoken ?? [] {
                if let words = props[key]?.string, let fault = OuroAccessibleName.fault(words) {
                    fail("\(at)/props/\(key)", "\(key) \(fault)")
                }
            }
            let childIDs = children.map { $0.object?["id"]?.string.map(bytes) }
            var placed = Set<[UInt8]>()
            for slot in part?.slots ?? [] {
                let values = props[slot]?.array ?? props[slot].map { [$0] } ?? []
                for value in values {
                    guard let id = value.string else { continue }
                    let idBytes = bytes(id)
                    guard childIDs.contains(idBytes) else {
                        fail("\(at)/props/\(slot)", "\(slot) names \(A2UIJSON.string(id).serialized), which isn't one of its children. Fix: put it in children, or leave it out here.")
                        continue
                    }
                    if !placed.insert(idBytes).inserted {
                        fail("\(at)/props/\(slot)", "\(slot) names \(A2UIJSON.string(id).serialized), which already has a place. Fix: name each child once.")
                    }
                    let child = children.first { $0.object?["id"]?.string.map(bytes) == idBytes }
                    if part?.showsOnly.contains(slot) == true, let used = child.flatMap(firstUsable) {
                        fail("\(at)/props/\(slot)", "\(slot) only shows things, and \(A2UIJSON.string(used).serialized) is something a person uses. Fix: put it in another place.")
                    }
                    if part?.buttonsOnly.contains(slot) == true,
                       child?.object?["component"]?.string != "Screen.Button" {
                        fail("\(at)/props/\(slot)", "\(slot) holds only buttons, and \(A2UIJSON.string(id).serialized) isn't a Screen.Button. Fix: make it one, or put it in another place.")
                    }
                }
            }
            if part?.oneContent == true {
                let rest = childIDs.filter { $0.map { !placed.contains($0) } ?? true }.count
                if rest != 1 {
                    fail("\(at)/children", "\(name) holds one child besides those \(part!.slots.joined(separator: " and ")) name, and this has \(rest). Fix: give it one, and name each of the others in its place.")
                }
            }
            if let contentOnly = part?.contentOnly {
                for (index, child) in children.enumerated() {
                    guard let id = child.object?["id"]?.string, !placed.contains(bytes(id)),
                          child.object?["component"]?.string.map(bytes) != bytes(contentOnly) else { continue }
                    let slots = part?.slots.isEmpty == false ? ", or name it in \(part!.slots.joined(separator: " or "))" : ""
                    fail("\(at)/children/\(index)", "\(name) is made of \(contentOnly), and \(A2UIJSON.string(id).serialized) isn't one. Fix: make it one\(slots).")
                }
            }
            // An event names one of these, so each is there once, as a child's id is.
            for field in part?.events.flatMap(\.fields) ?? [] {
                guard let key = field.names, key != "children", let list = props[key]?.array else { continue }
                let there = "\(at)/props/\(key)"
                if Set(list.map { bytes($0.serialized) }).count != list.count, !problems.contains(where: { $0.path == there }) {
                    fail(there, "\(key) holds the same id twice. Fix: give each its own.")
                }
            }
            for (i, child) in children.enumerated() { visit(child, "\(at)/children/\(i)") }
        }
        visit(tree, "")
        return problems
    }

    /// The first child that a person can use, if any. Core's `firstUsable`.
    private func firstUsable(_ node: A2UIJSON) -> String? {
        guard let object = node.object, object["id"]?.string != nil, let component = object["component"]?.string,
              object["props"]?.isObject == true, let children = object["children"]?.array else { return nil }
        if part(component)?.events.isEmpty == false { return object["id"]?.string }
        for child in children {
            if let found = firstUsable(child) { return found }
        }
        return nil
    }
}

// MARK: The events

extension OuroScreenCatalog {
    /// Why an event doesn't count, or an empty list when it does. `tree` is the newest one that passed
    /// ``treeProblems(_:)``, read when the event's turn comes, after the app answered the one before. `drawn` is the tree
    /// that was on the screen when the person acted, just as the app sent it; often it's the same one.
    ///
    /// What is `exact` holds everything inside it: a button in a question counts only while the whole question is as it
    /// was. What a person typed (a `change` that sends its `edit`) counts in a field that is disabled, covered or changed
    /// by now, because they typed it before; for the last one from a field that has gone, pass the last tree that held it
    /// as both. Core's `screenEventProblems`.
    public func eventProblems(_ event: OuroScreenEvent, on tree: ComposedNode, drawn: ComposedNode) -> [ComposedTreeProblem] {
        eventProblems(event.json, on: tree, drawn: drawn)
    }

    /// The same for a message as JSON, which can be anything.
    public func eventProblems(_ message: A2UIJSON, on tree: ComposedNode, drawn: ComposedNode) -> [ComposedTreeProblem] {
        func no(_ path: String, _ message: String) -> [ComposedTreeProblem] { [ComposedTreeProblem(path: path, message: message)] }
        func quoted(_ text: String) -> String { A2UIJSON.string(text).serialized }
        for tree in [tree, drawn] where ComposedTree.tooNestedAt(tree.json) != nil {
            return no("", "The newest screen and the one the person acted on are both trees that passed their check.")
        }
        guard let o = message.object, let id = o["id"]?.string, let event = o["event"]?.string else { return no("", "An event is { id, event, value?, origin? }.") }
        if let extra = o.keys.first(where: { !["id", "event", "value", "origin"].contains($0) }) { return no("/\(extra)", "An event has no \(extra).") }
        if let origin = o["origin"], origin.string.flatMap(A2UIPressOrigin.init(rawValue:)) == nil {
            return no("/origin", "origin is one of \(A2UIPressOrigin.allCases.map(\.rawValue).joined(separator: ", ")).")
        }
        let path = tree.path(to: id)
        guard let node = path.last else { return no("/id", "\(quoted(id)) is no longer on the screen.") }
        let part = part(node.component)
        guard let part, let fields = part.event(event) else { return no("/event", "\(node.component) has no event \(quoted(event)).") }

        if !part.isTyping(event) {
            if node.props["disabled"] == .bool(true) { return no("/id", "\(quoted(id)) is disabled.") }
            if node.component == "Screen.Button", node.props["busy"] == .bool(true) { return no("/id", "\(quoted(id)) is busy.") }
            if let cover = topCover(tree), !path.contains(where: { bytes($0.id) == bytes(cover.id) }) { return no("/id", "\(quoted(id)) is behind \(quoted(cover.id)).") }
            let before = drawn.path(to: id)
            guard let last = before.last, bytes(last.component) == bytes(node.component) else { return no("/id", "\(quoted(id)) wasn't on the screen the person acted on.") }
            // The outermost one, in either tree: it holds any other.
            let now = path.first(where: isExact), then = before.first(where: isExact)
            if let held = now ?? then, !(now.flatMap { now in then.map { sameToThem(now, $0) } } ?? false) {
                return no("/id", "\(quoted(held.id)) changed after the person acted.")
            }
        }

        guard let value = (o["value"] ?? .object(A2UIObject())).object else { return no("/value", "value is an object of the event's fields.") }
        if let stray = value.keys.first(where: { key in !fields.contains { bytes($0.name) == bytes(key) } }) { return no("/value/\(stray)", "\(event) has no \(stray).") }
        for field in fields {
            if let fault = fault(field, node, value[field.name]) { return no("/value/\(field.name)", "\(field.name) \(fault)") }
        }
        return []
    }

    /// Whether what a person did to this node waits on something `exact`: it, or a part around it.
    func isHeldExact(_ id: String, in tree: ComposedNode) -> Bool { tree.path(to: id).contains(where: isExact) }

    private func isExact(_ node: ComposedNode) -> Bool { part(node.component)?.exact == true || node.props["exact"] == .bool(true) }

    /// The covering part on top: the last one in the tree, as the last drawn is above the rest. Core's `topCover`.
    private func topCover(_ node: ComposedNode) -> ComposedNode? {
        for child in node.children.reversed() {
            if let found = topCover(child) { return found }
        }
        return part(node.component)?.covers == true ? node : nil
    }

    /// Whether two nodes are the same to the person who acted. In a field they type in, `text` may differ when `edit`
    /// does too: that is the app answering what they typed just before they pressed. Core's `sameToThem`.
    private func sameToThem(_ a: ComposedNode, _ b: ComposedNode) -> Bool {
        guard bytes(a.id) == bytes(b.id), bytes(a.component) == bytes(b.component), a.children.count == b.children.count else { return false }
        let typed = part(a.component)?.isTyping("change") == true && !Self.isSame(a.props["edit"], b.props["edit"])
        func props(_ node: ComposedNode) -> A2UIJSON {
            var props = node.props
            if typed { props["text"] = .null; props["edit"] = .null }
            return .object(props)
        }
        return Self.isSame(props(a), props(b)) && zip(a.children, b.children).allSatisfy(sameToThem)
    }

    /// Whether two JSON values are the same, whatever order their keys are in. Core's `same`.
    static func isSame(_ a: A2UIJSON?, _ b: A2UIJSON?) -> Bool {
        switch (a, b) {
        case (nil, nil), (.null, .null): true
        case let (.bool(a), .bool(b)): a == b
        case let (.number(a), .number(b)): a == b
        case let (.string(a), .string(b)): bytes(a) == bytes(b)
        case let (.array(a), .array(b)): a.count == b.count && zip(a, b).allSatisfy { isSame($0, $1) }
        case let (.object(a), .object(b)): a.count == b.count && a.pairs.allSatisfy { key, value in b[key].map { isSame(value, $0) } ?? false }
        default: false
        }
    }

    /// Why a field's value is wrong for this node, or nil. Core's `fieldFault`.
    private func fault(_ field: OuroScreenField, _ node: ComposedNode, _ value: A2UIJSON?) -> String? {
        let texts: [String]
        switch field.type {
        case "boolean":
            if case .bool = value { return nil }
            return "is true or false."
        case "number": return value?.number.map(\.isFinite) == true ? nil : "is a finite number."
        case "string":
            guard let text = value?.string else { return "is text." }
            texts = [text]
        default:
            guard let list = value?.array, case let given = list.compactMap(\.string), given.count == list.count else { return "is a list of text." }
            texts = given
        }
        guard let names = field.names else { return nil }
        let now = (names == "children" ? node.children.map(\.id) : node.props[names]?.array?.compactMap(\.string) ?? []).map(bytes)
        if let gone = texts.first(where: { !now.contains(bytes($0)) }) { return "names \(A2UIJSON.string(gone).serialized), which isn't there now." }
        if field.all, texts.count != now.count || Set(texts.map(bytes)).count != texts.count { return "holds each one that is there now, once." }
        return nil
    }
}

extension A2UINode {
    /// The nodes from this one to the one with this id, itself last; empty when it isn't there. Core's `pathTo`.
    func path(to id: String) -> [A2UINode] {
        if bytes(self.id) == bytes(id) { return [self] }
        for child in children {
            let rest = child.path(to: id)
            if !rest.isEmpty { return [self] + rest }
        }
        return []
    }
}
