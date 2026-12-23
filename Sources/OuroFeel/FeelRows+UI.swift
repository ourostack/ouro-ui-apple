#if canImport(XCTest) && (os(iOS) || os(macOS) || os(visionOS))
import CoreGraphics
public import OuroFeelCore
public import XCTest

extension OuroFeel {
    /// Rows keep one rhythm (the content is the canvas): from one row's words or picture to the next is the same
    /// distance all the way down a list. A row that starts or ends off screen is left out.
    ///
    /// It reads the list's cells. For rows that are not cells (a stack in a scroll view), give each an identifier that
    /// starts with `prefix`.
    public func rowsKeepRhythm(prefix: String? = nil) -> FeelResult {
        var rows: [FeelElement] = [], others: [CGRect] = []
        if let root = try? app.snapshot() {
            let window = Self.mainWindow(root)
            func ink(_ node: any XCUIElementSnapshot) -> CGRect {
                let type = node.elementType, frame = node.frame
                if type == .staticText || type == .image { return frame }
                var all = CGRect.null
                for child in node.children { all = all.union(ink(child)) }
                return all
            }
            func walk(_ node: any XCUIElementSnapshot, within: CGRect) {
                let type = node.elementType, identifier = node.identifier, frame = node.frame
                if Self.systemPlaced.contains(type) { return }
                if prefix.map(identifier.hasPrefix) ?? (type == .cell) {
                    let drawn = ink(node)
                    if !drawn.isNull, within.contains(frame) { rows.append(FeelElement(key: Self.firstWords(node), type: "row", frame: drawn)) }
                    return
                }
                if type == .staticText { others.append(frame) }
                let inner = Self.scrollTypes.contains(type) ? within.intersection(frame) : within
                for child in node.children { walk(child, within: inner) }
            }
            walk(root, within: window)
        }
        var result = FeelRows.check(rows: rows.sorted { $0.frame.minY < $1.frame.minY }, others: others)
        result.environment = environment
        return result
    }

    /// What a person would call a row: its identifier, or the first words in it.
    static func firstWords(_ node: any XCUIElementSnapshot) -> String {
        let own = key(node)
        if !own.isEmpty { return own }
        for child in node.children {
            let words = firstWords(child)
            if !words.isEmpty { return words }
        }
        return ""
    }
}
#endif
