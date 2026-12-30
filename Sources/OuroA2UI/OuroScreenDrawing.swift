package import SwiftUI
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

    package init(tree: ComposedNode, components: [String: OuroScreenComponent], focus wanted: OuroScreenFocus? = nil,
                 send: @escaping @MainActor (OuroScreenEvent) -> Void) {
        self.tree = tree
        self.wanted = wanted
        pen = OuroScreenPen(components: components, send: send)
    }

    package var body: some View {
        OuroScreenNodeView(node: tree, pen: pen, focus: $focus, spoken: $spoken)
            .onChange(of: focus) { _, now in focusMemory.moved(to: now) }
            .onChange(of: spoken) { _, now in spokenMemory.moved(to: now) }
            .onChange(of: tree) { _, now in
                focusMemory.redrawn(now) { if focus == nil { focus = $0 } }
                spokenMemory.redrawn(now) { if spoken == nil { spoken = $0 } }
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
    let send: @MainActor (OuroScreenEvent) -> Void
}

/// Which part has focus, so one the tree moves to another parent, which is a new view to SwiftUI, gets it back. Focus a
/// person took away themselves is never put back.
@MainActor private final class OuroScreenFocusMemory {
    private var held: [UInt8]?
    private var isRedrawing = false

    func moved(to id: [UInt8]?) {
        if let id { held = id; return }
        // The tree's own change can be told just after this one.
        Task { if !isRedrawing { held = nil } }
    }

    func redrawn(_ tree: ComposedNode, _ restore: @escaping @MainActor ([UInt8]) -> Void) {
        guard let held, tree.holds(held) else { return self.held = nil }
        isRedrawing = true
        Task {
            // The moved part is on the screen once this change has been drawn.
            try? await Task.sleep(for: .milliseconds(50))
            isRedrawing = false
            if self.held == held { restore(held) }
        }
    }
}

extension A2UINode {
    fileprivate func holds(_ id: [UInt8]) -> Bool { bytes(self.id) == id || children.contains { $0.holds(id) } }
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

    var body: some View {
        let children = OuroScreenChildren(nodes: node.children, pen: pen, focus: focus, spoken: spoken)
        Group {
            if node.component == "Screen.Button" {
                OuroScreenButton(node: node, send: pen.send)
                    .focused(focus, equals: bytes(node.id))
                    .accessibilityFocused(spoken, equals: bytes(node.id))
            } else if let part = pen.components[node.component] {
                part.draw(OuroScreenPartContent(node: node, children: children, send: pen.send))
            } else {
                A2UIShownView(node: node) { children }
            }
        }
        .modifier(A2UILabel(label: node.props["@label"]?.string))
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
