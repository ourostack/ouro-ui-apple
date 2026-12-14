import Foundation

/// Ouro HX's same-screen rule (ouro-ui-core's
/// [`standard/hx/same-screen.md`](https://github.com/ourostack/ouro-ui-core/blob/main/standard/hx/same-screen.md)): a
/// native screen reads as its web version. One scripted journey runs on web and on a native kit. After every step each
/// kit reads the screen the way its assistive technology reads it, and the two readings are compared by meaning: the
/// same nodes, by role and name, with the same states and values, the same focus order and reading order, and every
/// node within ``boxTolerance`` points of its place on web. A difference fails unless the journey writes it down for the
/// platform, as a convention with why or as a gap with its issue and last day.
///
/// A port of core's comparison, `src/same-screen.mts` at ouro-ui-core 65555f6 (core ships it as
/// `dist/hx/ouro-same-screen.mts`). It passes core's cases, `same-screen.cases.json`, vendored in
/// `Tests/OuroHXTests/Specs` and pinned in `core-provenance.json`, and it says what fails in core's sentences, word for
/// word. Readings and journeys are read as ``JSON``, which keeps each object's keys in order, because a reading's steps
/// come in the journey's order and differences come in web's.
public enum OuroSameScreen {
    /// The roles a reading uses: the roles a component spec's agent tree uses. Each kit maps its platform's roles to these.
    public static let roles = ["button", "text", "heading", "group", "listitem", "textbox", "image", "progressbar", "status", "checkbox"]

    /// The states a reading uses. Each kit maps its platform's states to these and lists every one that holds.
    public static let states = ["busy", "checked", "disabled", "expanded", "focused", "invalid", "selected"]

    /// The platforms whose readings are compared with web's.
    public static let nativePlatforms = ["apple", "windows", "android"]

    /// The keys a journey's step can press. Tab and Shift+Tab move keyboard focus; the others act on what has it.
    public static let keys = ["Tab", "Shift+Tab", "Enter", "Space", "Escape", "ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight"]

    /// How far apart, in points, the same edge of a node's box may be on web and on a native kit.
    public static let boxTolerance: Double = 2

    /// Frames come back in fractions of a point, so a hundredth of a point past the tolerance is rounding, the slack
    /// `testEveryControlIs44Points` allows (ComponentClaimTests.swift).
    static let boxSlack = 0.01

    /// A box's edges, in the order they are compared.
    public enum Edge: String, Sendable, Hashable, CaseIterable {
        case left, top, right, bottom
    }

    /// What can differ, in the order they are compared. `step` is a step only one reading has, and `node` a node only
    /// one has.
    public enum Field: String, Sendable, Hashable, CaseIterable {
        case step, node, role, name, states, value, focus, order, box
    }

    /// Where a node is, in points from the top-left corner of the journey's screen.
    public struct Box: Sendable, Hashable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }

    /// One node of a reading: something assistive technology reaches on the screen.
    public struct Node: Sendable, Hashable {
        /// One of ``OuroSameScreen/roles``.
        public var role: String
        /// Its accessible name, compared exactly.
        public var name: String
        /// Each of ``OuroSameScreen/states`` that holds, compared as a set.
        public var states: [String]?
        /// What a text box holds, or how far a progress bar is, compared exactly; an empty value is no value.
        public var value: String?
        /// Its place in the focus order, from 1, when Tab reaches it.
        public var focus: Int?
        public var box: Box

        public init(role: String, name: String, states: [String]? = nil, value: String? = nil, focus: Int? = nil, box: Box) {
            self.role = role
            self.name = name
            self.states = states
            self.value = value
            self.focus = focus
            self.box = box
        }
    }

    /// A journey's readings, by step id in the order they were read: after each step, the screen's nodes in the order a
    /// screen reader reads them.
    public struct Steps: Sendable, Hashable, ExpressibleByDictionaryLiteral {
        /// The step ids, in order.
        public private(set) var ids: [String] = []
        private var nodes: [String: [Node]] = [:]

        public init() {}

        public init(dictionaryLiteral elements: (String, [Node])...) {
            for (id, nodes) in elements { self[id] = nodes }
        }

        /// A step's nodes. Setting a new step adds it after the others; setting one again keeps its place, as a
        /// JavaScript object does.
        public subscript(id: String) -> [Node]? {
            get { nodes[id] }
            set {
                if newValue == nil { ids.removeAll { $0 == id } } else if nodes[id] == nil { ids.append(id) }
                nodes[id] = newValue
            }
        }
    }

    /// A screen's size, in points.
    public struct Size: Sendable, Hashable {
        public var width: Double
        public var height: Double

        public init(width: Double, height: Double) {
            self.width = width
            self.height = height
        }
    }

    /// What a kit writes when it runs a journey.
    public struct Reading: Sendable, Hashable {
        /// The journey's name and version.
        public var journey: String
        public var version: String
        /// web, or one of ``OuroSameScreen/nativePlatforms``.
        public var platform: String
        /// The size it laid the screen out at, in points.
        public var screen: Size
        public var steps: Steps

        public init(journey: String, version: String, platform: String, screen: Size, steps: Steps) {
            self.journey = journey
            self.version = version
            self.platform = platform
            self.screen = screen
            self.steps = steps
        }
    }

    /// A node an allowance or a press names, by its role, its name or both.
    public struct NodeRef: Sendable, Hashable {
        public var role: String?
        public var name: String?

        public init(role: String? = nil, name: String? = nil) {
            self.role = role
            self.name = name
        }
    }

    /// A difference a platform may have: a convention it keeps on purpose, or a gap it owes a fix for.
    public struct Allowance: Sendable, Hashable {
        /// The step it applies to; every step when there is none.
        public var step: String?
        /// The node it applies to, as web reads it, or as the native kit reads a node web doesn't have. A part left out
        /// matches any.
        public var node: NodeRef?
        /// The field that may differ: any of ``Field`` but `step`.
        public var field: Field
        /// For `box`: the edges that may differ. Any edge when there are none.
        public var edges: [Edge]?
        /// Why, in a sentence.
        public var why: String
        /// A gap's last day, yyyy-mm-dd. From the next day it allows nothing.
        public var until: String?
        /// A gap's issue, where its fix is tracked.
        public var issue: String?

        public init(step: String? = nil, node: NodeRef? = nil, field: Field, edges: [Edge]? = nil, why: String, until: String? = nil, issue: String? = nil) {
            self.step = step
            self.node = node
            self.field = field
            self.edges = edges
            self.why = why
            self.until = until
            self.issue = issue
        }
    }

    /// A platform's written-down differences: its conventions, and its gaps with their last days.
    public struct Allowances: Sendable, Hashable {
        public var conventions: [Allowance]
        public var gaps: [Allowance]

        public init(conventions: [Allowance] = [], gaps: [Allowance] = []) {
            self.conventions = conventions
            self.gaps = gaps
        }

        public static let none = Allowances()
    }

    /// A scripted journey through one screen of the sample app: its size, its steps and each native platform's
    /// written-down differences. The screen's components are left in its JSON; a kit builds them by hand.
    public struct Journey: Sendable, Hashable {
        /// One step: the first opens the screen; each after it presses a key where focus is, or a node with a pointer.
        public struct Step: Sendable, Hashable {
            public var id: String
            /// One of ``OuroSameScreen/keys``.
            public var key: String?
            /// The node to press, by its role and name.
            public var press: NodeRef?
            /// What a person sees after the step, in a sentence.
            public var person: String
        }

        public var name: String
        /// The version of the screen and the steps; a reading records the version it ran.
        public var version: String
        public var summary: String
        /// The size every kit lays the screen out at, in points.
        public var screen: Size
        public var steps: [Step]
        /// Each native platform's written-down differences from web.
        public var platforms: [String: Allowances]
    }

    /// An allowance, by its place in the platform's conventions or gaps, counted from 0.
    public enum AllowanceRef: Sendable, Hashable {
        case convention(Int)
        case gap(Int)
    }

    /// One way a native reading differs from web's.
    public struct Difference: Sendable, Hashable {
        public var step: String
        public var field: Field
        /// The node's place in web's reading of the step, from 0. None for a node only the native kit has.
        public var web: Int?
        /// The node's place in the native kit's reading of the step, from 0. None for a node only web has.
        public var native: Int?
        /// For `box`: the edges more than ``OuroSameScreen/boxTolerance`` apart, in ``Edge``'s order.
        public var edges: [Edge]?
        /// What allows it. A difference with nothing here fails the journey.
        public var allowedBy: AllowanceRef?
        /// A gap that names this difference but whose last day has passed, so it allows nothing.
        public var endedGap: Int?

        public init(step: String, field: Field, web: Int? = nil, native: Int? = nil, edges: [Edge]? = nil, allowedBy: AllowanceRef? = nil, endedGap: Int? = nil) {
            self.step = step
            self.field = field
            self.web = web
            self.native = native
            self.edges = edges
            self.allowedBy = allowedBy
            self.endedGap = endedGap
        }
    }

    public struct Verdict: Sendable, Hashable {
        /// Every difference, in the order ``screenDifferences(_:_:)`` gives them.
        public var differences: [Difference]
        /// The allowances that allowed nothing, conventions first: each is stale, names something that isn't there, or
        /// is a gap that has ended.
        public var unused: [AllowanceRef]
    }

    // MARK: Comparing

    static func stateSet(_ node: Node) -> [String] {
        Array(Set(node.states ?? [])).sorted(by: OuroSameTree.precedes)
    }

    private static func edgesOf(_ b: Box) -> [Edge: Double] {
        [.left: b.x, .top: b.y, .right: b.x + b.width, .bottom: b.y + b.height]
    }

    /// The edges of two boxes more than ``boxTolerance`` apart, in ``Edge``'s order.
    public static func farEdges(_ a: Box, _ b: Box) -> [Edge] {
        let ea = edgesOf(a), eb = edgesOf(b)
        return Edge.allCases.filter { abs(ea[$0]! - eb[$0]!) > boxTolerance + boxSlack }
    }

    /// The area two boxes share; 0 when they only touch or don't meet.
    private static func overlap(_ a: Box, _ b: Box) -> Double {
        let width = min(a.x + a.width, b.x + b.width) - max(a.x, b.x)
        let height = min(a.y + a.height, b.y + b.height) - max(a.y, b.y)
        return width > 0 && height > 0 ? width * height : 0
    }

    /// Which native node is each web node, as (web index, native index) in the order they were paired. First by meaning:
    /// the same role and name, the first web node with them to the first native node with them, the second to the
    /// second, and so on. Then by place: each web node left, in reading order, to the native node left whose box overlaps
    /// its box and that has the same name (so its role differs) or, failing that, the same role (so its name differs);
    /// among those, the one with the most area in common, then the first in reading order. A node with neither its role
    /// nor its name is never the same node.
    public static func pairNodes(_ web: [Node], _ native: [Node]) -> [(web: Int, native: Int)] {
        var pairs: [(web: Int, native: Int)] = []
        var paired = Set<Int>(), taken = Set<Int>()
        for (i, w) in web.enumerated() {
            guard let j = native.indices.first(where: { !taken.contains($0) && native[$0].role == w.role && native[$0].name == w.name }) else { continue }
            pairs.append((i, j))
            paired.insert(i)
            taken.insert(j)
        }
        for (i, w) in web.enumerated() where !paired.contains(i) {
            var best = -1, bestName = false, bestArea = 0.0
            for (j, n) in native.enumerated() {
                if taken.contains(j) || (n.name != w.name && n.role != w.role) { continue }
                let area = overlap(w.box, n.box)
                if area <= 0 { continue }
                let sameName = n.name == w.name
                if best < 0 || (sameName && !bestName) || (sameName == bestName && area > bestArea) {
                    best = j
                    bestName = sameName
                    bestArea = area
                }
            }
            if best < 0 { continue }
            pairs.append((i, best))
            taken.insert(best)
        }
        return pairs
    }

    /// Each web index in `order` mapped to the web index before it there, or -1 for the first.
    private static func before(_ order: [Int]) -> [Int: Int] {
        var out: [Int: Int] = [:]
        for (k, w) in order.enumerated() { out[w] = k > 0 ? order[k - 1] : -1 }
        return out
    }

    /// How two readings of a step line up: which native node is each web node, and, for each web node both readings
    /// have, the one before it among those nodes, in each reading's order and in each reading's focus order (among the
    /// nodes both can focus).
    private struct LineUp {
        var pairs: [Int: Int] = [:]
        var webOf: [Int: Int] = [:]
        var readWeb: [Int: Int] = [:]
        var readNative: [Int: Int] = [:]
        var focusWeb: [Int: Int] = [:]
        var focusNative: [Int: Int] = [:]

        init(_ web: [Node], _ native: [Node]) {
            var pairs: [Int: Int] = [:], webOf: [Int: Int] = [:]
            for pair in pairNodes(web, native) {
                pairs[pair.web] = pair.native
                webOf[pair.native] = pair.web
            }
            let both = pairs.keys.sorted()
            let focusable = both.filter { web[$0].focus != nil && native[pairs[$0]!].focus != nil }
            let webFocus = { (i: Int) in web[i].focus! }, nativeFocus = { (i: Int) in native[pairs[i]!].focus! }
            self.pairs = pairs
            self.webOf = webOf
            readWeb = before(both)
            readNative = before(webOf.keys.sorted().map { webOf[$0]! })
            // JavaScript's sort is stable, so nodes with the same focus number keep web's reading order.
            focusWeb = before(focusable.sorted { (webFocus($0), $0) < (webFocus($1), $1) })
            focusNative = before(focusable.sorted { (nativeFocus($0), $0) < (nativeFocus($1), $1) })
        }
    }

    /// Every way the native kit's reading of one step differs from web's. Each web node, in reading order, gives `node`
    /// when the native reading has no node for it, and otherwise each field that differs, in ``Field``'s order. Then
    /// each native node no web node is paired with gives `node`, in reading order. `focus` and `order` compare a node's
    /// neighbour: among the nodes both readings have, the one before it in the focus order (among those both can focus)
    /// and in the reading order. So a node one reading adds moves no other node.
    static func stepDifferences(_ step: String, _ web: [Node], _ native: [Node]) -> [Difference] {
        let line = LineUp(web, native)
        var out: [Difference] = []
        for (i, w) in web.enumerated() {
            guard let j = line.pairs[i] else {
                out.append(Difference(step: step, field: .node, web: i))
                continue
            }
            let n = native[j]
            func add(_ field: Field, _ edges: [Edge]? = nil) { out.append(Difference(step: step, field: field, web: i, native: j, edges: edges)) }
            if w.role != n.role { add(.role) }
            if w.name != n.name { add(.name) }
            if stateSet(w) != stateSet(n) { add(.states) }
            if (w.value ?? "") != (n.value ?? "") { add(.value) }
            let focuses = w.focus != nil
            if focuses != (n.focus != nil) || (focuses && line.focusWeb[i] != line.focusNative[i]) { add(.focus) }
            if line.readWeb[i] != line.readNative[i] { add(.order) }
            let edges = farEdges(w.box, n.box)
            if !edges.isEmpty { add(.box, edges) }
        }
        for j in native.indices where line.webOf[j] == nil { out.append(Difference(step: step, field: .node, native: j)) }
        return out
    }

    /// Every way a native reading differs from web's: step by step in web's order, then any step only the native kit read.
    public static func screenDifferences(_ web: Steps, _ native: Steps) -> [Difference] {
        var out: [Difference] = []
        for step in web.ids {
            if let here = native[step] { out += stepDifferences(step, web[step] ?? [], here) } else { out.append(Difference(step: step, field: .step)) }
        }
        for step in native.ids where web[step] == nil { out.append(Difference(step: step, field: .step)) }
        return out
    }

    /// The node a difference is about: web's, or the native kit's for a node web doesn't have.
    private static func subject(_ d: Difference, _ web: Steps, _ native: Steps) -> Node? {
        if let i = d.web { return web[d.step]?[safe: i] }
        if let j = d.native { return native[d.step]?[safe: j] }
        return nil
    }

    private static func allows(_ a: Allowance, _ d: Difference, _ node: Node?) -> Bool {
        if a.field != d.field || d.field == .step { return false }
        if let step = a.step, step != d.step { return false }
        if let role = a.node?.role, role != node?.role { return false }
        if let name = a.node?.name, name != node?.name { return false }
        guard let edges = a.edges else { return true }
        return (d.edges ?? []).allSatisfy(edges.contains)
    }

    /// Today in UTC, yyyy-mm-dd, the form a gap's last day takes.
    public static func utcToday() -> String {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withFullDate]
        format.timeZone = TimeZone(identifier: "UTC")
        return format.string(from: Date())
    }

    /// Whether `today` is on or before a gap's last day, compared as text as core compares it.
    private static func notPast(_ today: String, _ until: String?) -> Bool {
        !OuroSameTree.precedes(until ?? "", today)
    }

    /// Every difference, each with the first convention that allows it, or else the first gap that allows it and whose
    /// last day isn't past `today`; a difference no allowance allows fails. A gap allows a difference through its last day.
    public static func compareScreens(_ web: Steps, _ native: Steps, allow: Allowances = .none, today: String = utcToday()) -> Verdict {
        var conventions = Set<Int>(), gaps = Set<Int>()
        let differences = screenDifferences(web, native).map { d -> Difference in
            var d = d
            let node = subject(d, web, native)
            if let convention = allow.conventions.firstIndex(where: { allows($0, d, node) }) {
                conventions.insert(convention)
                d.allowedBy = .convention(convention)
            } else if let gap = allow.gaps.firstIndex(where: { allows($0, d, node) && notPast(today, $0.until) }) {
                gaps.insert(gap)
                d.allowedBy = .gap(gap)
            } else if let ended = allow.gaps.firstIndex(where: { allows($0, d, node) }) {
                d.endedGap = ended
            }
            return d
        }
        let unused = allow.conventions.indices.filter { !conventions.contains($0) }.map(AllowanceRef.convention)
            + allow.gaps.indices.filter { !gaps.contains($0) }.map(AllowanceRef.gap)
        return Verdict(differences: differences, unused: unused)
    }

    // MARK: Saying what differs

    private static let platformNames = ["web": "web", "apple": "Apple", "windows": "Windows", "android": "Android"]
    static func platformName(_ platform: String) -> String { platformNames[platform] ?? platform }
    private static func article(_ word: String) -> String { word.unicodeScalars.first.map { "aeiou".unicodeScalars.contains($0) } == true ? "an" : "a" }
    private static func said(_ node: Node) -> String { "\(node.role) \(OuroSameTree.json(node.name))" }
    static func listed(_ items: [String]) -> String { "[\(items.joined(separator: ", "))]" }
    static func points(_ n: Double) -> String { numberText(jsRound(n * 100) / 100) }
    private static func place(_ b: Box) -> String { "\(points(b.width)) × \(points(b.height)) at (\(points(b.x)), \(points(b.y)))" }
    private static func joined(_ words: [String]) -> String {
        words.count < 2 ? words.joined() : "\(words.dropLast().joined(separator: ", ")) and \(words[words.count - 1])"
    }
    private static func holds(_ value: String?) -> String {
        guard let value, !value.isEmpty else { return "nothing" }
        return OuroSameTree.json(value)
    }

    /// JavaScript's `Math.round`: the nearest whole number, and of two, the one toward +∞.
    private static func jsRound(_ n: Double) -> Double {
        let down = n.rounded(.down)
        return n - down >= 0.5 ? down + 1 : down
    }

    /// JavaScript's `String(n)` for the numbers a reading holds: 16, not 16.0; 244.66666666666666; 1e-7; 1e+21.
    static func numberText(_ n: Double) -> String {
        if n.isNaN || n.isInfinite { return "null" }
        if n == 0 { return "0" }
        if n.rounded() == n, abs(n) < 1e21 { return String(format: "%.0f", n) }
        let d = "\(n)"
        guard let e = d.firstIndex(where: { $0 == "e" || $0 == "E" }) else { return d }
        var mantissa = String(d[..<e])
        if mantissa.hasSuffix(".0") { mantissa.removeLast(2) }
        var exponent = String(d[d.index(after: e)...])
        let negative = exponent.hasPrefix("-")
        exponent = String(exponent.drop(while: { $0 == "-" || $0 == "+" }).drop(while: { $0 == "0" }))
        return "\(mantissa)e\(negative ? "-" : "+")\(exponent.isEmpty ? "0" : exponent)"
    }

    /// A difference as a sentence a developer reads. A node is named as web reads it, unless only the native kit has it.
    public static func describeDifference(_ d: Difference, web: Reading, native: Reading) -> String {
        let kit = platformName(native.platform)
        let step = OuroSameTree.json(d.step)
        if d.field == .step {
            return web.steps[d.step] != nil ? "\(kit) has no reading of step \(step), which web read." : "\(kit) read a step \(step), which web didn't."
        }
        let webNodes = web.steps[d.step] ?? [], nativeNodes = native.steps[d.step] ?? []
        let w = d.web.flatMap { webNodes[safe: $0] }, n = d.native.flatMap { nativeNodes[safe: $0] }
        guard let n else { return w.map { "In step \(step), \(kit) has no \(said($0)), which web has, \(place($0.box))." } ?? "" }
        guard let w else { return "In step \(step), \(kit) has \(article(n.role)) \(said(n)), \(place(n.box)), which web doesn't have." }
        let it = "In step \(step), the \(said(w))"
        let edges = (d.edges ?? []).map(\.rawValue)
        switch d.field {
        case .role: return "\(it) is \(article(n.role)) \(n.role) on \(kit)."
        case .name: return "\(it) is named \(OuroSameTree.json(n.name)) on \(kit)."
        case .states: return "\(it) reports \(listed(stateSet(w))) on web and \(listed(stateSet(n))) on \(kit)."
        case .value: return "\(it) holds \(holds(w.value)) on web and \(holds(n.value)) on \(kit)."
        case .box:
            let edge = edges.count == 1 ? "edge is" : "edges are"
            return "\(it) is \(place(w.box)) on web and \(place(n.box)) on \(kit), so its \(joined(edges)) \(edge) more than \(numberText(boxTolerance)) points from web's."
        default: break
        }
        let line = LineUp(webNodes, nativeNodes)
        func after(_ k: Int?) -> String {
            guard let k, k >= 0, let node = webNodes[safe: k] else { return "first" }
            return "after the \(said(node))"
        }
        let i = d.web ?? -1
        if d.field == .order { return "\(it) comes \(after(line.readWeb[i])) on web and \(after(line.readNative[i])) on \(kit)." }
        guard let webFocus = w.focus else { return "\(it) can't take focus on web, and is number \(n.focus.map(String.init) ?? "undefined") in \(kit)'s focus order." }
        guard n.focus != nil else { return "\(it) is number \(webFocus) in web's focus order, and can't take focus on \(kit)." }
        return "\(it) comes \(after(line.focusWeb[i])) in web's focus order and \(after(line.focusNative[i])) in \(kit)'s."
    }

    /// What fails, as sentences a developer reads: one for each difference no convention or gap allows, with its fix,
    /// and the gap that named it when that gap has ended. Empty when the native screen reads as web's, but for what the
    /// journey writes down.
    public static func sameScreenProblems(web: Reading, native: Reading, allow: Allowances = .none, today: String = utcToday()) -> [String] {
        let written = "platforms.\(native.platform)"
        return compareScreens(web.steps, native.steps, allow: allow, today: today).differences.filter { $0.allowedBy == nil }.map { d in
            let ended = d.endedGap.flatMap { allow.gaps[safe: $0] }.map { " The gap that allowed it ended on \($0.until ?? "undefined") (\($0.issue ?? "undefined"))." } ?? ""
            let fix = d.field == .step
                ? "Fix: read the screen after every step of the journey, on both."
                : "Fix: make \(platformName(native.platform)) read as web does, or write the difference down in the journey's \(written), as a convention with why or a gap with its issue and last day."
            return "\(describeDifference(d, web: web, native: native))\(ended) \(fix)"
        }
    }
}

extension Array {
    fileprivate subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
