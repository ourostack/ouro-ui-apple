import Foundation
import OuroHX

// Ouro HX's accessible-name rule (core's `name.well-formed`, `OuroAccessibleName` in OuroHX) on composed UI, ported
// from ouro-ui-core's src/composed.mts and src/a2ui.mts at db2eadf (ouro-ui-core#201): each name a node carries, each
// label an A2UI catalog gives an action and its fields, and each name an A2UI stream binds to its data once it resolves
// (the end of `A2UI.validate`, which places each problem in the stream with `streamPath` here).
// Core's conformance cases invalid-names.json, invalid-bound-names.json and invalid-update-unnamed-field.json, vendored
// in Tests/OuroA2UITests/Conformance, prove it gives core's problems.

extension ComposedTree {
    /// The prop holding the words each component shows as its own, which an `@label` naming it must include (WCAG
    /// 2.5.3). Core's `SHOWN_WORDS`.
    static let shownWords = [
        "ActionButton": "label", "TextField": "label", "Checkbox": "label", "Select": "label", "Heading": "text", "Text": "text",
        "Badge": "text", "Alert": "title",
    ]
    /// The prop that names each control and picture when no `@label` does: what a screen reader speaks for it. Core's
    /// `NAMED_BY`.
    static let namedBy = ["ActionButton": "label", "TextField": "label", "Checkbox": "label", "Select": "label", "Image": "description"]

    /// A node's names against Ouro HX's accessible-name rule (`name.well-formed`): its `@label`, which includes the
    /// words the node shows, so a person using voice control can say what they see; else the prop that names a control
    /// or a picture; and each of a Select's options, which a person picks by its name. Core's `nodeNameProblems`.
    static func nameProblems(_ component: String, _ props: A2UIObject, _ at: String, _ fail: (String, String) -> Void) {
        func check(_ key: String, _ what: String, _ name: String, visible: String? = nil) {
            if let fault = OuroAccessibleName.fault(name, visible: visible) { fail("\(at)/props/\(key)", "\(what) \(fault)") }
        }
        if let label = props["@label"]?.string {
            check("@label", "@label", label, visible: shownWords[component].flatMap { props[$0]?.string })
        } else if let key = namedBy[component], let name = props[key]?.string {
            check(key, key, name)
        }
        if component == "Select", let options = props["options"]?.array {
            for (i, option) in options.enumerated() {
                if let option = option.string { check("options/\(i)", "option \(i + 1)", option) }
            }
        }
    }
}

extension A2UICatalog {
    /// The first label in a catalog's actions that isn't a well-formed name, as the error loading it throws, or nil. An
    /// action's label names its button and its confirm sheet, and a field's label names its row, so each meets Ouro HX's
    /// accessible-name rule, as core's `defineAction` already holds the declarations a catalog is generated from. Core's
    /// `loadCatalog`.
    static func labelProblem(catalog id: String, actions: A2UIObject) -> A2UICatalogError? {
        for (action, a) in actions.pairs {
            let fields = (a["input"]?.object?.pairs ?? []).map { k, f in ("\(action)'s input \(k)'s label", f["label"]) }
            for (what, label) in [("\(action)'s label", a["label"])] + fields {
                if let fault = OuroAccessibleName.fault(label?.string) { return A2UICatalogError(description: "catalog \(id): \(what) \(fault)") }
            }
        }
        return nil
    }
}

extension A2UI {
    /// Where a problem in a resolved tree sits in the stream: the component its node came from, then the prop's own key,
    /// where `@label` is the component's `@accessibility/label`. Empty when no component in the stream has the node's
    /// id. Core's `streamPath`.
    static func streamPath(_ tree: A2UINode, _ treePath: String, _ byId: Ordered<(comp: A2UIObject, path: String)>) -> String {
        let scalars = treePath.unicodeScalars
        let cut = scalars.firstRange(of: "/props/".unicodeScalars)
        var node: A2UINode? = tree
        for m in String(scalars[..<(cut?.lowerBound ?? scalars.endIndex)]).matches(of: #/\/children\/([0-9]+)/#) {
            node = node.flatMap { n in Int(m.1).flatMap { n.children.indices.contains($0) ? n.children[$0] : nil } }
        }
        guard let node, let at = byId[node.id]?.path else { return "" }
        guard let cut else { return at }
        let key = scalars[cut.upperBound...]
        let label = "@label".unicodeScalars
        return "\(at)/" + (key.starts(with: label) ? "@accessibility/label" + String(key.dropFirst(label.count)) : String(key))
    }
}
