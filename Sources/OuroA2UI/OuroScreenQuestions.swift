import OuroHX

extension A2UINode {
    /// The questions to ask over this tree, in its order. One waits, closed, while a part of the app's own that covers the screen
    /// comes after it: that part is on top, so nothing a person did to the question would count.
    func questions(under covering: Set<String>) -> [OuroQuestion] {
        var found: [OuroQuestion] = []
        func visit(_ node: A2UINode) {
            if covering.contains(node.component) { found = [] }
            if node.isQuestion { found.append(OuroQuestion(node)) }
            node.children.forEach(visit)
        }
        visit(self)
        return found
    }

    /// The tree as it's laid out: a question takes no space in it, nor a gap or a line. Nil when it's only a question.
    var withoutQuestions: A2UINode? {
        guard !isQuestion else { return nil }
        guard holdsQuestion else { return self }
        return A2UINode(id: id, component: component, props: props, children: children.compactMap(\.withoutQuestions))
    }

    private var isQuestion: Bool { component == "Screen.ConfirmDialog" }
    private var holdsQuestion: Bool { isQuestion || children.contains(where: \.holdsQuestion) }
}

extension OuroQuestion {
    fileprivate init(_ node: A2UINode) {
        self.init(id: bytes(node.id), title: node.text("title"), spokenTitle: node.props["@label"]?.string, description: node.props["description"]?.string,
                  confirmLabel: node.text("confirmLabel"), cancelLabel: node.props["cancelLabel"]?.string,
                  tone: OuroTone(rawValue: node.text("tone")) ?? .primary, isBusy: node.props["busy"] == .bool(true))
    }
}

extension A2UIPressOrigin {
    @MainActor init(_ press: OuroQuestion.Press) {
        self = switch press {
        case .button: .ofButtonAction()
        case .escape: .keyboard
        case .assistiveTechnology: .assistiveTechnology
        }
    }
}
