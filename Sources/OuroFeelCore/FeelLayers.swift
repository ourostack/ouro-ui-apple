/// One thing open over an app's page.
package struct FeelOpen: Equatable, Sendable {
    package enum Kind: Sendable { case sheet, cover, alert, question }
    /// A cover's content fills the window, a sheet's, a dialog's or a popover's doesn't, and a question is iOS's own. Nil for
    /// one that something else covers and iOS has emptied, which could be any of them.
    package var kind: Kind?
    /// Its title or first words; nil for one with no words yet.
    package var title: String?

    package init(_ kind: Kind?, _ title: String?) { (self.kind, self.title) = (kind, title) }
}

/// What is open over an app's page, read from the tree XCTest prints (`app.debugDescription`): the main window holds the
/// page first, then one more layer for each sheet, cover, alert, dialog or popover. `app.snapshot()` can't tell: a
/// simulator run with something open gave it one layer (2026-12-25).
package enum FeelLayers {
    /// The title, or the first words, of each layer with words in it, the page first. Nil when the tree has no window.
    package static func titles(_ tree: String) -> [String]? { read(tree)?.compactMap { $0.title } }

    /// Each layer over the page that holds anything, the front one last: a sheet that is still loading is open. The first
    /// layer is the page, with words or without. Nil when the tree has no window.
    package static func overPage(_ tree: String) -> [FeelOpen]? {
        read(tree)?.dropFirst().filter { $0.holds }.map { FeelOpen($0.kind, $0.title) }
    }

    private static func read(_ tree: String) -> [(title: String?, holds: Bool, kind: FeelOpen.Kind?)]? {
        var window: Int?, whole: Substring?, layer: Int?, inner: Int?
        var layers: [(title: String?, holds: Bool, kind: FeelOpen.Kind?)] = []
        for line in tree.split(separator: "\n") {
            if line.hasPrefix("Path to element") { break }
            let indent = line.prefix { $0 == " " }.count, node = line.dropFirst(indent)
            // A label can run over several lines; only an element's first line has its address.
            guard node.contains(", 0x") else { continue }
            guard let inside = window else {
                if node.hasPrefix("Window") { (window, whole) = (indent, frame(node)) }
                continue
            }
            if indent <= inside { break }
            if layer == nil { layer = indent }
            if indent == layer {
                layers.append((nil, false, nil))
                inner = nil
            } else {
                layers[layers.count - 1].holds = true
                if inner == nil { inner = indent }
                if node.hasPrefix("Alert,") {
                    layers[layers.count - 1].kind = .alert
                } else if indent == inner, layers[layers.count - 1].kind != .alert, !node.contains("identifier: 'PopoverDismissRegion'") {
                    if let whole, frame(node) == whole {
                        layers[layers.count - 1].kind = .cover
                    } else if layers[layers.count - 1].kind == nil {
                        layers[layers.count - 1].kind = .sheet
                    }
                }
            }
            if layers[layers.count - 1].title == nil, let words = words(node) { layers[layers.count - 1].title = words }
        }
        return window == nil ? nil : layers
    }

    private static func frame(_ node: Substring) -> Substring? {
        guard let start = node.firstRange(of: "{{"), let end = node[start.upperBound...].firstRange(of: "}}") else { return nil }
        return node[start.lowerBound..<end.upperBound]
    }

    private static let worded: Set<Substring> = ["Alert", "Sheet", "StaticText", "Button", "Image", "TextField", "TextView"]

    private static func words(_ node: Substring) -> String? {
        guard worded.contains(node.prefix { $0 != "," }), let start = node.firstRange(of: ", label: '")?.upperBound else { return nil }
        // What follows a label starts with a quote and a comma; a label can hold an apostrophe.
        let rest = node[start...], ends = ["', value: ", "', placeholderValue: ", "', Selected", "', Disabled", "', Focused"]
        let end = ends.compactMap { rest.firstRange(of: $0)?.lowerBound }.min() ?? (rest.last == "'" ? rest.index(before: rest.endIndex) : rest.endIndex)
        let label = String(rest[..<end])
        return label.isEmpty || label == "Sheet Grabber" ? nil : label
    }
}
