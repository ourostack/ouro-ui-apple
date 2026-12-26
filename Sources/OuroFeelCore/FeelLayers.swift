/// What is open over an app's page, read from the tree XCTest prints (`app.debugDescription`): the main window holds the
/// page first, then one more layer for each sheet, cover, alert, dialog or popover. `app.snapshot()` can't tell: a
/// simulator run with something open gave it one layer (2026-12-25).
package enum FeelLayers {
    /// The title, or the first words, of each layer with words in it, the page first. Nil when the tree has no window.
    package static func titles(_ tree: String) -> [String]? {
        var window: Int?, layer: Int?, titles: [String?] = []
        for line in tree.split(separator: "\n") {
            if line.hasPrefix("Path to element") { break }
            let indent = line.prefix { $0 == " " }.count, node = line.dropFirst(indent)
            // A label can run over several lines; only an element's first line has its address.
            guard node.contains(", 0x") else { continue }
            guard let inside = window else {
                if node.hasPrefix("Window") { window = indent }
                continue
            }
            if indent <= inside { break }
            if layer == nil { layer = indent }
            if indent == layer { titles.append(nil) }
            if titles.last == .some(nil), let words = words(node) { titles[titles.count - 1] = words }
        }
        return window == nil ? nil : titles.compactMap { $0 }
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
