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
        let hasPageTitle = ["Screen.Page", "Screen.TabView"].contains(tree["component"]?.string)
        /// The pages that hide their title and have a level 1 heading of their own, by place.
        var headed = Set<String>()
        /// `page` is the one the node is in.
        func visit(_ node: A2UIJSON, _ at: String, in parent: String?, of page: PageTitle) {
            // The check above has said what is wrong with one that isn't a node.
            guard let o = node.object, let id = o["id"]?.string, let name = o["component"]?.string, let props = o["props"]?.object, let children = o["children"]?.array else { return }
            if !seen.insert(bytes(id)).inserted {
                fail("\(at)/id", "\(A2UIJSON.string(id).serialized) is another node's id. Fix: give each its own, and never one that meant something else.")
            }
            if name == "Screen.Page", !at.isEmpty, parent != "Screen.Tab" {
                fail("\(at)/component", "Screen.Page is a whole screen, so it holds the others. Fix: make it the root, or a tab's page.")
            }
            let part = part(name)
            var page = page
            if name == "Screen.Page" {
                page = props["hideTitle"] == .bool(true) ? .hidden(at) : .shown
                // The bar holds the refresh button, which is the only way to refresh without touch on some platforms.
                for (key, why) in [("refreshable", "the refresh button is in the bar"), ("fill", "fill colours the bar")] where page != .shown {
                    if let given = props[key], given != .bool(false) { fail("\(at)/props/\(key)", "hideTitle leaves out the bar, and \(why). Fix: leave out one of them.") }
                }
                let footer = (props["footer"]?.array ?? []).compactMap(\.string).map(bytes)
                for child in children {
                    guard let id = child["id"]?.string, footer.contains(bytes(id)), let kind = child["component"]?.string, !["Screen.Button", "Text"].contains(kind) else { continue }
                    fail("\(at)/props/footer", "footer holds buttons and short lines, and \(A2UIJSON.string(id).serialized) is a \(kind). Fix: make it a Screen.Button or a Text, or leave it out here.")
                }
            }
            if page != .shown, part?.covers == true { page = .covered }
            if name == "Heading", hasPageTitle, props["level"]?.number == 1 {
                switch page {
                case .covered: fail("\(at)/props/level", "What covers the page has a title of its own. Fix: use level 2 or 3.")
                case .shown: fail("\(at)/props/level", "The page's title is its one level 1 heading. Fix: use level 2 or 3.")
                case .hidden(let place):
                    if !headed.insert(place).inserted { fail("\(at)/props/level", "The page has a level 1 heading already. Fix: use level 2 or 3.") }
                }
            }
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
                if let words = props[key]?.string, let fault = OuroAccessibleName.fault(words) { fail("\(at)/props/\(key)", "\(key) \(fault)") }
            }
            for key in part?.colors ?? [] {
                if let color = props[key]?.string, !OuroFillColors.isColor(color) {
                    fail("\(at)/props/\(key)", "\(key) is \(A2UIJSON.string(color).serialized), which isn't a colour. Fix: # and six hex digits, such as #4eac63.")
                }
            }
            // A child is in one place: a slot that names it, or the part's content.
            var placed = Set<[UInt8]>()
            for slot in part?.slots ?? [] {
                let given = props[slot], there = "\(at)/props/\(slot)"
                // The check above has said so when one isn't text.
                for id in (given?.array ?? [given].compactMap(\.self)).compactMap(\.string) {
                    let child = children.first { $0["id"]?.string.map(bytes) == bytes(id) }, name = A2UIJSON.string(id).serialized
                    if child == nil {
                        fail(there, "\(slot) names \(name), which isn't one of its children. Fix: put it in children, or leave it out here.")
                    } else if placed.contains(bytes(id)) {
                        fail(there, "\(slot) names \(name), which already has a place. Fix: name each child once.")
                    }
                    placed.insert(bytes(id))
                    if part?.showsOnly.contains(slot) == true, let used = child.flatMap(firstUsable) {
                        fail(there, "\(slot) only shows things, and \(A2UIJSON.string(used).serialized) is something a person uses. Fix: put it in another place.")
                    }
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
            for (i, child) in children.enumerated() { visit(child, "\(at)/children/\(i)", in: name, of: page) }
        }
        visit(tree, "", in: nil, of: .shown)
        return problems
    }

    /// Whether a page's title is its level 1 heading.
    private enum PageTitle: Equatable {
        case shown
        /// The page at this place leaves its bar out, so what it holds may have the heading.
        case hidden(String)
        /// In something over such a page, which has a title of its own.
        case covered
    }

    /// The id of the first node from here down that has events, or nil. Core's `firstUsable`.
    private func firstUsable(_ node: A2UIJSON) -> String? {
        guard let id = node["id"]?.string, let name = node["component"]?.string, node["props"]?.object != nil, let children = node["children"]?.array else { return nil }
        if part(name)?.events.isEmpty == false { return id }
        return children.lazy.compactMap(firstUsable).first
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
            if node.component == "Screen.Item", node.props["pressable"] != .bool(true) { return no("/id", "\(quoted(id)) isn't pressable.") }
            if node.component == "Screen.Page", event == "refresh" {
                if node.props["refreshable"] != .bool(true) { return no("/id", "\(quoted(id)) isn't refreshable.") }
                if node.props["refreshing"] == .bool(true) { return no("/id", "\(quoted(id)) is refreshing.") }
            }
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
