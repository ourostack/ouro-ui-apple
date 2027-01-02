public import SwiftUI
import OuroHX

/// Where the app wants focus. Asking for the same part again is a new turn.
package struct OuroScreenFocus: Equatable {
    let id: String
    let turn: Int

    package init(id: String, turn: Int) {
        self.id = id
        self.turn = turn
    }
}

/// Draws a screen's tree and knows nothing of what answers it: ``OuroScreen`` and OuroApp's host both do. It draws what it
/// is given, so check the tree first.
package struct OuroScreenDrawing: View {
    let pen: OuroScreenPen
    let tree: ComposedNode
    let wanted: OuroScreenFocus?
    @FocusState private var focus: [UInt8]?
    @AccessibilityFocusState private var spoken: [UInt8]?
    @State private var focusMemory = OuroScreenFocusMemory()
    @State private var spokenMemory = OuroScreenFocusMemory()
    @State private var rings = OuroScreenRings()

    package init(tree: ComposedNode, components: [String: OuroScreenComponent], focus: OuroScreenFocus? = nil,
                 send: @escaping @MainActor (OuroScreenEvent) -> Void) {
        self.init(tree: tree, components: components, focus: focus, answers: nil, send: send)
    }

    package init(tree: ComposedNode, components: [String: OuroScreenComponent], focus wanted: OuroScreenFocus? = nil,
                 answers: OuroScreenAnswers?, send: @escaping @MainActor (OuroScreenEvent) -> Void) {
        self.tree = tree
        self.wanted = wanted
        pen = OuroScreenPen(components: components, answers: answers, send: send)
    }

    package var body: some View {
        OuroScreenNodeView(node: tree, pen: OuroScreenPen(components: pen.components, answers: pen.answers, send: pen.send, rings: rings), focus: $focus, spoken: $spoken)
            .onChange(of: focus) { _, now in focusMemory.moved(to: now) }
            .onChange(of: spoken) { _, now in spokenMemory.moved(to: now) }
            .onChange(of: tree) { before, now in
                rings.redrawn(now)
                focusMemory.redrawn(from: before, to: now) { if focus == nil { focus = $0 } }
                spokenMemory.redrawn(from: before, to: now) { if spoken == nil { spoken = $0 } }
            }
            .onChange(of: wanted, initial: true) {
                guard let wanted else { return }
                Task {
                    // The part can be new in the same change. It is on the screen once that has been drawn.
                    try? await Task.sleep(for: .milliseconds(50))
                    focus = bytes(wanted.id)
                    spoken = bytes(wanted.id)
                }
            }
    }
}

struct OuroScreenPen {
    let components: [String: OuroScreenComponent]
    /// Says when an event has been answered. Nil when whoever draws this can't tell.
    let answers: OuroScreenAnswers?
    let send: @MainActor (OuroScreenEvent) -> Void
    var rings = OuroScreenRings()
}

/// Which rings are open, by id. A ring that a new tree moves to another parent is a new view to SwiftUI, and its tree's
/// `open` counts only the first time it shows.
@MainActor final class OuroScreenRings {
    var open: [[UInt8]: Bool] = [:]
    private var places: [[UInt8]: OuroReactionRingPlace] = [:]

    nonisolated init() {}

    /// Where the person is in a ring, kept while its id is in the tree.
    func place(_ id: [UInt8]) -> OuroReactionRingPlace {
        if let place = places[id] { return place }
        let place = OuroReactionRingPlace()
        places[id] = place
        return place
    }

    func redrawn(_ tree: ComposedNode) {
        guard !open.isEmpty else { return }
        var there = Set<[UInt8]>(), left = [tree]
        while let node = left.popLast() { there.insert(bytes(node.id)); left += node.children }
        open = open.filter { there.contains($0.key) }
        places = places.filter { there.contains($0.key) }
    }
}

/// Which part has focus, so one that a new tree makes a new view to SwiftUI, such as by moving it to another parent, gets it
/// back. When nothing around the part changed, it lost focus for another reason, such as being disabled or the person moving
/// on, and never gets it back.
@MainActor final class OuroScreenFocusMemory {
    private var held: [UInt8]?
    private var isLost = false
    private var restoring: Task<Void, Never>?

    func moved(to id: [UInt8]?) {
        isLost = id == nil
        if let id { held = id; return }
        // The tree's own change can be told just after this one.
        Task { if restoring == nil { held = nil } }
    }

    @discardableResult
    func redrawn(from before: ComposedNode, to now: ComposedNode, _ restore: @escaping @MainActor ([UInt8]) -> Void) -> Task<Void, Never>? {
        guard let held, let around = now.around(held) else { self.held = nil; return nil }
        guard around != before.around(held) else { return nil }
        restoring?.cancel()
        let task = Task {
            // A new view is on the screen once this change has been drawn.
            try? await Task.sleep(for: .milliseconds(50))
            // It changed again, and that change's own task does this.
            if Task.isCancelled { return }
            restoring = nil
            guard isLost, self.held == held else { return }
            // One try: a part that takes focus is held again by `moved(to:)`.
            self.held = nil
            restore(held)
        }
        restoring = task
        return task
    }
}

extension A2UINode {
    /// What can make the part with this id a new view: everything it's inside, from the root down, without the other
    /// children, and whether it has a label of its own.
    fileprivate func around(_ id: [UInt8]) -> [A2UINode]? {
        if bytes(self.id) == id { return props["@label"] == nil ? [] : [A2UINode(id: "", component: "@label", props: A2UIObject())] }
        for child in children {
            if let rest = child.around(id) { return [A2UINode(id: self.id, component: component, props: props)] + rest }
        }
        return nil
    }
}

/// A part's children, drawn in order. Each keeps its place by its id.
public struct OuroScreenChildren: View {
    let nodes: [ComposedNode]
    let pen: OuroScreenPen
    let focus: FocusState<[UInt8]?>.Binding
    let spoken: AccessibilityFocusState<[UInt8]?>.Binding

    private struct Child: Identifiable {
        let node: ComposedNode
        var id: [UInt8] { bytes(node.id) }
    }

    public var body: some View {
        ForEach(nodes.map(Child.init)) { OuroScreenNodeView(node: $0.node, pen: pen, focus: focus, spoken: spoken) }
    }
}

struct OuroScreenNodeView: View {
    let node: ComposedNode
    let pen: OuroScreenPen
    let focus: FocusState<[UInt8]?>.Binding
    let spoken: AccessibilityFocusState<[UInt8]?>.Binding
    @Environment(\.ouroLetsTapsThrough) private var letsTapsThrough

    var body: some View {
        if node.component == "Screen.Item" {
            // It gives its `@label` to its words, which are its one element.
            OuroScreenItem(node: node, pen: pen, focus: focus, spoken: spoken)
                .modifier(OuroPageRow(id: bytes(node.id)))
        } else if node.component == "Screen.Page" {
            OuroScreenPage(node: node, pen: pen) { OuroScreenChildren(nodes: node.children, pen: pen, focus: focus, spoken: spoken) }
                // Another page starts at its own top, with no spinner left from the last one.
                .id(bytes(node.id))
        } else {
            shown
                .modifier(A2UILabel(label: node.props["@label"]?.string))
                // What only shows something gives its tap to the pressable row it's in.
                .allowsHitTesting(!letsTapsThrough || node.canTakeTaps)
                // A stack's own children say more about where a reader is than the whole of it.
                .modifier(OuroPageRow(id: bytes(node.id), isOwn: node.component != "Stack"))
        }
    }

    private var shown: some View {
        let children = OuroScreenChildren(nodes: node.children, pen: pen, focus: focus, spoken: spoken)
        return Group {
            if node.component == "Screen.ReactionRing" {
                OuroScreenReactionRingView(node: node, pen: pen, focus: focus, spoken: spoken)
                    .id(bytes(node.id))
                    .focused(focus, equals: bytes(node.id))
                    .accessibilityFocused(spoken, equals: bytes(node.id))
            } else if node.component == "Screen.Reaction" {
                EmptyView()
            } else if node.component == "Screen.Button" {
                OuroScreenButton(node: node, send: pen.send)
                    .focused(focus, equals: bytes(node.id))
                    .accessibilityFocused(spoken, equals: bytes(node.id))
            } else if let part = pen.components[node.component] {
                // Only the app knows what its part does with a tap, so a card or a badge in it keeps one.
                part.draw(OuroScreenPartContent(node: node, children: children, send: pen.send))
                    .environment(\.ouroLetsTapsThrough, false)
            } else {
                A2UIShownView(node: node) { children }
            }
        }
    }
}

extension A2UINode {
    /// Whether it, or something in it, may be there to be pressed. Only the app knows what a part of its own does.
    fileprivate var canTakeTaps: Bool {
        switch component {
        case "Screen.Button", "Screen.ReactionRing": true
        case "Screen.Item": props["pressable"] == .bool(true) || children.contains(where: \.canTakeTaps)
        default: component.hasPrefix("App.") || children.contains(where: \.canTakeTaps)
        }
    }
}

/// `Screen.Item` as Ouro HX's ``OuroItem``: its `media` and `actions` name the children that go there, and the rest are its
/// content.
private struct OuroScreenItem: View {
    let node: ComposedNode
    let pen: OuroScreenPen
    let focus: FocusState<[UInt8]?>.Binding
    let spoken: AccessibilityFocusState<[UInt8]?>.Binding

    var body: some View {
        let first = node.props["media"]?.string.map(bytes), after = (node.props["actions"]?.array ?? []).compactMap(\.string).map(bytes)
        let media = node.children.first { bytes($0.id) == first }
        let actions = after.compactMap { id in node.children.first { bytes($0.id) == id } }
        let content = node.children.filter { bytes($0.id) != first && !after.contains(bytes($0.id)) }
        let size = OuroItemMediaSize(rawValue: node.text("mediaSize")) ?? OuroItemMetrics.defaultMediaSize
        OuroItem(node.text("title"), description: node.props["description"]?.string, variant: OuroItemVariant(rawValue: node.text("variant")) ?? .plain,
                 size: OuroItemSize(rawValue: node.text("size")) ?? .md, mediaSize: size,
                 onPress: node.props["pressable"] == .bool(true) ? { pressed(.ofButtonAction()) } : nil,
                 hasMedia: media != nil, hasActions: !actions.isEmpty,
                 media: OuroScreenItemMedia(node: media, size: size) { kids([$0]) },
                 content: content.isEmpty ? nil : AnyView(kids(content)), actions: kids(actions),
                 host: OuroItemHost(spokenTitle: node.props["@label"]?.string, id: bytes(node.id), focus: focus, spoken: spoken) { pressed(.assistiveTechnology) })
    }

    private func kids(_ nodes: [ComposedNode]) -> OuroScreenChildren { OuroScreenChildren(nodes: nodes, pen: pen, focus: focus, spoken: spoken) }
    private func pressed(_ origin: A2UIPressOrigin) { pen.send(OuroScreenEvent(id: node.id, event: "press", origin: origin)) }
}

/// What goes before a row's words. An emoji takes the tile's size and a picture fills its place, where in a stack each has a
/// size of its own.
private struct OuroScreenItemMedia: View {
    let node: ComposedNode?
    let size: OuroItemMediaSize
    let drawn: (ComposedNode) -> OuroScreenChildren

    var body: some View {
        if let node {
            if size == .icon, node.component == "Text" {
                Text(node.text("text"))
            } else if node.component == "Image" {
                A2UIImageView(url: node.text("url"), description: node.props["@label"]?.string ?? node.text("description"), aspect: "square", fillsItsPlace: size != .icon)
            } else {
                drawn(node)
            }
        }
    }
}

/// `Screen.Page` as Ouro HX's ``OuroPage``.
private struct OuroScreenPage<Content: View>: View {
    let node: ComposedNode
    let pen: OuroScreenPen
    @ViewBuilder let content: Content

    var body: some View {
        OuroPage(node.text("title"), fill: node.props["fill"]?.string, layout: OuroPageLayout(rawValue: node.text("layout")) ?? OuroPageMetrics.defaultLayout,
                 isRefreshing: node.props["refreshing"] == .bool(true), refreshLabel: node.props["refreshLabel"]?.string ?? OuroPageMetrics.refreshLabel,
                 refreshingLabel: node.props["refreshingLabel"]?.string ?? OuroPageMetrics.refreshingLabel,
                 onRefresh: node.props["refreshable"] == .bool(true) ? refresh : nil) { content }
    }

    @MainActor private func refresh() async {
        let event = OuroScreenEvent(id: node.id, event: "refresh")
        if let answers = pen.answers { await answers.answer(to: node.id) { pen.send(event) } } else { pen.send(event) }
    }
}

private struct OuroScreenReactionRingView: View {
    let node: ComposedNode
    let pen: OuroScreenPen
    let focus: FocusState<[UInt8]?>.Binding
    let spoken: AccessibilityFocusState<[UInt8]?>.Binding

    private var reactions: [OuroReactionRingItem] {
        node.children.filter { $0.component == "Screen.Reaction" }.map {
            OuroReactionRingItem(
                id: $0.id,
                label: Self.name($0),
                emoji: $0.text("emoji"),
                mine: $0.props["mine"] == .bool(true),
                disabled: $0.props["disabled"] == .bool(true)
            )
        }
    }

    /// What a screen reader speaks. The tree's check has read the one it gives.
    private static func name(_ node: ComposedNode) -> String { node.props["@label"]?.string ?? node.text("label") }

    @ViewBuilder private var center: some View {
        if let id = node.props["centre"]?.string,
           let child = node.children.first(where: { bytes($0.id) == bytes(id) }) {
            OuroScreenNodeView(node: child, pen: pen, focus: focus, spoken: spoken)
        } else {
            EmptyView()
        }
    }

    var body: some View {
        OuroReactionRing(
            Self.name(node),
            closeLabel: node.props["closeLabel"]?.string ?? "Close",
            open: pen.rings.open[bytes(node.id)] ?? (node.props["open"] == .bool(true)),
            disabled: node.props["disabled"] == .bool(true),
            reactions: reactions,
            onOpenChange: { pen.rings.open[bytes(node.id)] = $0 },
            center: { center },
            onPress: { pen.send(OuroScreenEvent(id: $0, event: "press", origin: .ofButtonAction())) }
        )
        .keepingPlace(in: pen.rings.place(bytes(node.id)))
        .onAssistivePress { pen.send(OuroScreenEvent(id: $0, event: "press", origin: .assistiveTechnology)) }
        .onAppear {
            let id = bytes(node.id)
            if pen.rings.open[id] == nil { pen.rings.open[id] = node.props["open"] == .bool(true) && node.props["disabled"] != .bool(true) }
        }
    }
}

/// `Screen.Button` as Ouro HX's ``OuroButton``. It only says it was pressed: whether that still counts is checked when its
/// turn comes.
private struct OuroScreenButton: View {
    let node: ComposedNode
    let send: @MainActor (OuroScreenEvent) -> Void

    var body: some View {
        OuroButton(node.text("label"), tone: OuroTone(rawValue: node.text("tone")) ?? .primary, variant: OuroButtonVariant(rawValue: node.text("variant")) ?? .solid,
                   size: OuroButtonSize(rawValue: node.text("size")) ?? .md, loading: node.props["busy"] == .bool(true)) {
            pressed(.ofButtonAction())
        }
        .accessibilityAction { pressed(.assistiveTechnology) }
        .disabled(node.props["disabled"] == .bool(true))
    }

    private func pressed(_ origin: A2UIPressOrigin) { send(OuroScreenEvent(id: node.id, event: "press", origin: origin)) }
}
