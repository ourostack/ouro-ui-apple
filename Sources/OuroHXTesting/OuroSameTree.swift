public import Foundation

/// Ouro HX's theme rule: a theme changes how a component looks, never what it is. In every theme, in light and in dark,
/// and with increased contrast, each spec case reads the same accessibility tree: the same roles, names, states, actions
/// and focus order, node for node. The rule's page is ouro-ui-core's `standard/hx/same-tree.md` and its claim is
/// `theme.same-tree` in `standard/hx/components.claims.json`.
///
/// This is the Swift port of core's comparison, `src/same-tree.mts` (shipped as `dist/hx/ouro-same-tree.mts`). It
/// passes every case in core's `standard/hx/same-tree.cases.json`, vendored as
/// `Tests/OuroHXTests/Specs/same-tree.cases.json` and pinned by hash in `core-provenance.json` (`SameTreeTests`). A
/// kit reads a tree in its own words for roles, states and actions; the comparison needs only that one kit's readings
/// use the same words under every setting.
///
/// ```swift
/// var readings: OuroSameTree.Readings = [:]
/// for setting in OuroSameTree.settings { readings[setting] = readTheTree(under: setting) }
/// XCTAssertEqual(OuroSameTree.sameTreeProblems(readings), [])
/// ```
public enum OuroSameTree {
    /// Ouro HX's themes, in core's order (`SAME_TREE_THEMES`).
    public static let themes = ["pearl", "abyss", "brass", "chart", "cookbook", "coral"]

    /// The settings a kit reads each case's tree under (`SAME_TREE_SETTINGS`): every theme in light and in dark, then
    /// Pearl in light and in dark with the platform's increased-contrast setting on. The first, Pearl in light, is the
    /// base every other is compared with.
    public static let settings = [
        "pearl-light", "pearl-dark",
        "abyss-light", "abyss-dark",
        "brass-light", "brass-dark",
        "chart-light", "chart-dark",
        "cookbook-light", "cookbook-dark",
        "coral-light", "coral-dark",
        "pearl-light-contrast", "pearl-dark-contrast",
    ]

    /// Pearl in light: the setting every other reading is compared with.
    public static let base = "pearl-light"

    /// One node of the tree a kit reads for a case, in the kit's own words for roles, states and actions.
    public struct Node: Sendable, Hashable, Codable {
        /// What the node is, such as a button, a heading or a checkbox.
        public var role: String
        /// Its accessible name: the words a screen reader speaks for it. Compared exactly.
        public var name: String
        /// What it reports about itself, such as checked, disabled, expanded, selected or a value. Compared as a set.
        public var states: [String]?
        /// What a person or an agent can do to it, such as press, toggle, increment or dismiss. Compared in order, since
        /// a screen reader lists them in order.
        public var actions: [String]?
        /// Its place in the focus order, from 1, when keyboard focus can reach it.
        public var focus: Int?
        public var children: [Node]?

        public init(role: String, name: String, states: [String]? = nil, actions: [String]? = nil, focus: Int? = nil, children: [Node]? = nil) {
            self.role = role
            self.name = name
            self.states = states
            self.actions = actions
            self.focus = focus
            self.children = children
        }
    }

    /// A case's tree under each setting it was read under: the nodes at its top, keyed by setting. A setting with no
    /// key has no reading.
    public typealias Readings = [String: [Node]]

    /// What can differ, in the order a node's fields are compared. `reading` is a setting with no reading at all, and
    /// `node` a place only one tree has a node at.
    public enum Field: String, Sendable, Hashable, Codable, CaseIterable {
        case reading, node, role, name, states, actions, focus
    }

    /// One way a setting's tree differs from the base's, Pearl in light.
    public struct Difference: Sendable, Hashable, Codable, CustomStringConvertible {
        public var setting: String
        /// Where: each node's index among its siblings from the top, counted from 0, so [0, 2] is the first top node's
        /// third child. Empty for a missing reading.
        public var path: [Int]
        public var field: Field

        public init(setting: String, path: [Int], field: Field) {
            self.setting = setting
            self.path = path
            self.field = field
        }

        public var description: String { "\(setting) [\(path.map(String.init).joined(separator: ", "))] \(field.rawValue)" }
    }

    /// One case of core's `same-tree.cases.json`.
    public struct Case: Sendable, Hashable, Codable {
        public var why: String
        /// The tree every setting reads, but for those in `changes` and `missing`.
        public var tree: [Node]
        /// The tree a setting reads instead. A setting that isn't in ``settings`` is one more reading.
        public var changes: [String: [Node]]?
        /// The settings with no reading.
        public var missing: [String]?
        /// What ``treeDifferences(_:)`` gives for the case's readings, in order.
        public var differences: [Difference]

        public init(why: String, tree: [Node], changes: [String: [Node]]? = nil, missing: [String]? = nil, differences: [Difference] = []) {
            self.why = why
            self.tree = tree
            self.changes = changes
            self.missing = missing
            self.differences = differences
        }
    }

    /// Core's `same-tree.cases.json`: its version, the settings, and the cases every kit's copy of the comparison passes.
    public struct Cases: Sendable, Hashable, Codable {
        public var version: String
        public var settings: [String]
        public var cases: [Case]
    }

    /// A case's readings: its tree under every setting in ``settings``, except that a missing setting has none and a
    /// changed one reads its change, and then any other setting the case changes.
    public static func caseReadings(_ c: Case) -> Readings {
        var readings: Readings = [:]
        for s in settings where !(c.missing ?? []).contains(s) { readings[s] = c.changes?[s] ?? c.tree }
        for (s, tree) in c.changes ?? [:] where !settings.contains(s) { readings[s] = tree }
        return readings
    }

    /// Every way a case's trees differ, setting by setting in the order of ``settings`` and then any other settings the
    /// kit read, sorted. Each tree is compared with the base's, Pearl in light, node by node at the same place, depth
    /// first; a node's fields are compared in ``Field``'s order before its children. A setting in ``settings`` with no
    /// reading is a difference, and without the base's reading nothing else is compared.
    public static func treeDifferences(_ readings: Readings) -> [Difference] {
        var out: [Difference] = []
        let baseTree = readings[base]
        for setting in settingsOf(readings) {
            guard let here = readings[setting] else {
                out.append(Difference(setting: setting, path: [], field: .reading))
                continue
            }
            if let baseTree, setting != base { compareNodes(setting, baseTree, here, [], &out) }
        }
        return out
    }

    /// What differs, as sentences a developer reads: one for each setting whose tree differs from the base's or is
    /// missing, saying the first difference, how many more there are, and the fix. Empty when every reading is the
    /// same tree.
    public static func sameTreeProblems(_ readings: Readings) -> [String] {
        let differences = treeDifferences(readings)
        var problems: [String] = []
        for setting in settingsOf(readings) {
            let mine = differences.filter { $0.setting == setting }
            guard let first = mine.first else { continue }
            if first.field == .reading {
                problems.append(sentence(first, readings))
                continue
            }
            let more = mine.count - 1
            let also = more > 0 ? " It differs in \(more) more \(more == 1 ? "place" : "places") after that." : ""
            problems.append("\(sentence(first, readings))\(also) Fix: find what reads the theme, the colour scheme or the contrast setting and changes this node, and make it change only how the node looks.")
        }
        return problems
    }

    // MARK: - The comparison

    /// A node's states as a set: each once, sorted as JavaScript's `sort()` sorts strings, by UTF-16 code unit.
    static func stateSet(_ node: Node) -> [String] {
        Array(Set(node.states ?? [])).sorted(by: precedes)
    }

    /// JavaScript's default string order: by UTF-16 code unit, so core's sentences and settings come out the same.
    static func precedes(_ a: String, _ b: String) -> Bool { a.utf16.lexicographicallyPrecedes(b.utf16) }

    private static func compareNodes(_ setting: String, _ baseNodes: [Node], _ here: [Node], _ path: [Int], _ out: inout [Difference]) {
        for i in 0..<max(baseNodes.count, here.count) {
            let at = path + [i]
            guard i < baseNodes.count, i < here.count else {
                out.append(Difference(setting: setting, path: at, field: .node))
                continue
            }
            let b = baseNodes[i], h = here[i]
            if b.role != h.role { out.append(Difference(setting: setting, path: at, field: .role)) }
            if b.name != h.name { out.append(Difference(setting: setting, path: at, field: .name)) }
            if stateSet(b) != stateSet(h) { out.append(Difference(setting: setting, path: at, field: .states)) }
            if (b.actions ?? []) != (h.actions ?? []) { out.append(Difference(setting: setting, path: at, field: .actions)) }
            if b.focus != h.focus { out.append(Difference(setting: setting, path: at, field: .focus)) }
            compareNodes(setting, b.children ?? [], h.children ?? [], at, &out)
        }
    }

    /// The settings a set of readings is compared under, in order: ``settings``, then any others the kit read, sorted.
    private static func settingsOf(_ readings: Readings) -> [String] {
        settings + readings.keys.filter { !settings.contains($0) }.sorted(by: precedes)
    }

    private static func nodeAt(_ nodes: [Node]?, _ path: [Int]) -> Node? {
        var nodes = nodes, node: Node?
        for i in path {
            node = nodes.flatMap { i < $0.count ? $0[i] : nil }
            nodes = node?.children
        }
        return node
    }

    private static func said(_ node: Node) -> String { "\(node.role) \(json(node.name))" }

    private static func listed(_ items: [String]) -> String { "[\(items.joined(separator: ", "))]" }

    private static func sentence(_ d: Difference, _ readings: Readings) -> String {
        if d.field == .reading {
            return "There is no reading under \(d.setting). Fix: read the case's tree under every setting in SAME_TREE_SETTINGS."
        }
        let b = nodeAt(readings[base], d.path), h = nodeAt(readings[d.setting], d.path)
        let place = "at \(d.path.map(String.init).joined(separator: "."))"
        let under = "Under \(d.setting)"
        guard let b else { return "\(under), there is an extra \(h.map(said) ?? "node") \(place), which \(base) doesn't have." }
        guard let h else { return "\(under), the \(said(b)) \(place) is gone." }
        let it = "\(under), the \(said(b)) \(place)"
        switch d.field {
        case .role: return "\(it) has the role \(h.role)."
        case .name: return "\(it) is named \(json(h.name))."
        case .states: return "\(it) reports \(listed(stateSet(h))), where under \(base) it reports \(listed(stateSet(b)))."
        case .actions: return "\(it) offers \(listed(h.actions ?? [])), where under \(base) it offers \(listed(b.actions ?? []))."
        case .focus, .reading, .node:
            guard let hf = h.focus else { return "\(it) can't take focus, where under \(base) it is number \(b.focus.map(String.init) ?? "none") in the focus order." }
            guard let bf = b.focus else { return "\(it) is number \(hf) in the focus order, where under \(base) it can't take focus." }
            return "\(it) is number \(hf) in the focus order, where under \(base) it is number \(bf)."
        }
    }

    /// A string as JavaScript's `JSON.stringify` writes it: quoted, with a quote, a backslash and the control
    /// characters escaped, and everything else as it is.
    static func json(_ s: String) -> String {
        var out = "\""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case _ where scalar.value < 0x20: out += String(format: "\\u%04x", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }
}
