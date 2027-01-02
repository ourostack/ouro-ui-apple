import Foundation
import Observation
import OuroHX

/// What a person typed in one field. It shows at once and each edit has a number, so the app can answer late without undoing
/// what was typed since. Core's `Screen.TextField`.
@MainActor @Observable final class OuroTypedField {
    /// How long typing rests before the app hears of it, as on web.
    nonisolated static let pause: Duration = .milliseconds(400)

    private(set) var text: String
    /// Goes up with each edit, from the one the field's first tree gave, and past any a tree has had since.
    @ObservationIgnored private(set) var edit: Int
    /// The edit the app was last told of.
    @ObservationIgnored private var told: Int
    /// What the newest tree with this field says, and the way to answer that tree.
    @ObservationIgnored private var newest: (text: String, edit: Int)
    @ObservationIgnored private var send: (@MainActor (OuroScreenEvent) -> Void)?
    @ObservationIgnored private var resting: Task<Void, Never>?
    @ObservationIgnored private let id: String
    /// The window it's in. On a Mac a sheet has its own.
    @ObservationIgnored let place = OuroWindowPlace()
    /// It has gone when its drawing has, and a view on its way out can still type.
    @ObservationIgnored private weak var typing: OuroScreenTyping?

    fileprivate init(_ node: ComposedNode, in typing: OuroScreenTyping) {
        id = node.id
        newest = Self.said(node)
        (text, edit, told) = (newest.text, newest.edit, newest.edit)
        self.typing = typing
    }

    private static func said(_ node: ComposedNode) -> (text: String, edit: Int) { (node.text("text"), Int(node.text("edit")) ?? 0) }

    private var isHalfWord: Bool { typing?.isHalfWord(in: self) == true }

    /// SwiftUI also writes a text that is already there, which is no edit.
    func typed(_ new: String) {
        typing?.current = self
        guard new != text else { return }
        text = new
        // Another window can have typed in this field too, and its number must never pass for this one's.
        edit = max(edit, newest.edit) + 1
        rest()
    }

    fileprivate func redrawn(_ node: ComposedNode, _ send: @escaping @MainActor (OuroScreenEvent) -> Void) {
        newest = Self.said(node)
        self.send = send
        takeNewest()
    }

    /// Takes the newest tree's text when it answers the latest edit, once no word is half composed.
    private func takeNewest() {
        guard newest.edit == edit, newest.text != text else { return }
        if isHalfWord {
            if resting == nil { rest() }
        } else {
            text = newest.text
        }
    }

    /// Tells the app once the typing has rested. A half-composed word holds it up, and the newest tree with it.
    private func rest() {
        resting?.cancel()
        // It keeps the field until then, so what was typed in one on its way out still goes.
        resting = Task { [typing] in
            repeat {
                if isHalfWord {
                    // Neither platform says when a word is finished without changing its text.
                    while isHalfWord {
                        try? await Task.sleep(for: .milliseconds(50))
                        if Task.isCancelled { return }
                    }
                    takeNewest()
                    // A Mac's field passes over the first new text after a word was given up, and shows it when drawn again.
                    try? await Task.sleep(for: .milliseconds(50))
                    if Task.isCancelled { return }
                    withMutation(keyPath: \.text) {}
                }
                try? await Task.sleep(for: Self.pause)
                if Task.isCancelled { return }
            } while isHalfWord
            resting = nil
            tellNew()
            withExtendedLifetime(typing) {}
        }
    }

    /// Before the app is told anything else. A tree with an older edit can come from an app that started again and lost this one, so
    /// it goes even if it went before. A tree with a newer one has what another window typed since, which this mustn't undo.
    fileprivate func tellBeforeOthers() {
        finishWord()
        if told != edit || newest.edit < edit { tell() }
    }

    /// When the field leaves the screen.
    fileprivate func tellLast() {
        finishWord()
        tellNew()
    }

    fileprivate func finishWord() {
        guard isHalfWord, let finished = typing?.halfWord.finish() else { return }
        typed(finished)
        takeNewest()
    }

    private func tellNew() { if told != edit { tell() } }

    private func tell() {
        resting?.cancel()
        resting = nil
        told = edit
        send?(OuroScreenEvent(id: id, event: "change", value: ["text": .string(text), "edit": .number(Double(edit))]))
    }
}

/// What people typed in a screen's fields, by id, so it stays wherever a new tree puts the field.
@MainActor final class OuroScreenTyping {
    /// The parts a person types in.
    private static let parts: Set<String> = ["Screen.TextField"]

    /// An id can move on to another kind of part, which isn't the same field.
    private struct Key: Hashable {
        let id: [UInt8]
        let component: String
        init(_ node: ComposedNode) { (id, component) = (bytes(node.id), node.component) }
    }

    private let given: OuroHalfWord?
    private(set) lazy var halfWord = given ?? .inTheField { [weak self] in self?.current?.place }
    /// The field somebody is in, which is the one a half-composed word is in.
    fileprivate weak var current: OuroTypedField?
    private var fields: [Key: OuroTypedField] = [:]
    /// The fields of the newest tree, in its order.
    private var order: [Key] = []
    private var tree: ComposedNode?
    /// Where the person was in a field the tree moved, until its new view has focus.
    private var caret: (field: OuroTypedField, range: NSRange)?

    init(halfWord: OuroHalfWord? = nil) { given = halfWord }

    fileprivate func isHalfWord(in field: OuroTypedField) -> Bool { current === field && halfWord.isThere() }

    /// The field a part draws. One that has just appeared takes the tree's text.
    func field(_ node: ComposedNode) -> OuroTypedField {
        let key = Key(node)
        if let field = fields[key] { return field }
        let field = OuroTypedField(node, in: self)
        fields[key] = field
        return field
    }

    func focusMoved(to id: [UInt8]?) {
        current = order.first { $0.id == id }.flatMap { fields[$0] }
        guard id != nil, let caret else { return }
        self.caret = nil
        guard let current, caret.field === current else { return }
        // A Mac selects all of a field that gets focus, and the next key would replace it. It does so after this.
        Task { if self.current === current { halfWord.select(caret.range) } }
    }

    /// Takes in the tree that is on the screen now. `send` answers this tree, so a field that has gone answers the last one that had it.
    func redrawn(_ tree: ComposedNode, _ send: @escaping @MainActor (OuroScreenEvent) -> Void) {
        if let current, let id = order.first(where: { fields[$0] === current })?.id, let around = tree.around(id), around != self.tree?.around(id) {
            // SwiftUI makes a new view for it, and the old one is still there now.
            current.finishWord()
            caret = halfWord.selection().map { (current, $0) }
        }
        self.tree = tree
        let nodes = Self.typedIn(tree), last = order
        order = nodes.map(Key.init)
        let here = Set(order)
        for key in last where !here.contains(key) { fields.removeValue(forKey: key)?.tellLast() }
        for node in nodes { field(node).redrawn(node, send) }
    }

    private static func typedIn(_ node: ComposedNode) -> [ComposedNode] {
        (parts.contains(node.component) ? [node] : []) + node.children.flatMap(typedIn)
    }

    /// Call this before the app is told anything else.
    func tellBeforeOthers() { order.forEach { fields[$0]?.tellBeforeOthers() } }

    /// The whole screen leaves. It can come back with the same fields, as a tab does.
    func tellLast() { order.forEach { fields[$0]?.tellLast() } }
}

/// The fields of every drawing of one screen, for whoever tells its app about links and going to the background.
@MainActor package final class OuroScreenWords {
    private let drawings = NSHashTable<OuroScreenTyping>.weakObjects()

    package nonisolated init() {}

    func add(_ typing: OuroScreenTyping) { drawings.add(typing) }

    /// Tells the app what people have typed that it doesn't have yet.
    package func tellBeforeOthers() { drawings.allObjects.forEach { $0.tellBeforeOthers() } }
}
