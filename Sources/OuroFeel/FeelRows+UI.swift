#if canImport(XCTest) && (os(iOS) || os(macOS) || os(visionOS))
import CoreGraphics
public import OuroFeelCore
public import XCTest

extension OuroFeel {
    /// Rows keep one rhythm (the content is the canvas): from one row's words or picture to the next is the same
    /// distance all the way down a list. A row that starts or ends off screen is left out.
    ///
    /// The picture says where a row's words are: accessibility gives a SwiftUI text its padding too. It reads the
    /// list's cells. For rows that are not cells (a stack in a scroll view), give each an identifier that
    /// starts with `prefix`.
    public func rowsKeepRhythm(prefix: String? = nil) -> FeelResult {
        var rows: [FeelElement] = [], others: [CGRect] = [], bars: [CGRect] = []
        if let root = try? app.snapshot(), let picture = picture() {
            let window = Self.mainWindow(root)
            func walk(_ node: any XCUIElementSnapshot, within: CGRect) {
                let type = node.elementType, frame = node.frame
                if Self.barTypes.contains(type) { bars.append(frame) }
                if Self.systemPlaced.contains(type) || Self.barTypes.contains(type) { return }
                if prefix.map(node.identifier.hasPrefix) ?? (type == .cell) {
                    let ink = within.contains(frame) ? Self.ink(in: frame, of: picture, window: window) : []
                    if let top = ink.firstIndex(of: true), let bottom = ink.lastIndex(of: true) {
                        rows.append(FeelElement(key: Self.firstWords(node), type: "row", frame: CGRect(
                            x: frame.minX, y: frame.minY + CGFloat(top), width: frame.width, height: CGFloat(bottom - top + 1))))
                    }
                    return
                }
                if type == .staticText { others.append(frame) }
                let inner = Self.scrollTypes.contains(type) ? within.intersection(frame) : within
                for child in node.children { walk(child, within: inner) }
            }
            walk(root, within: window)
            // Under a bar, the picture shows the bar.
            rows.removeAll { row in bars.contains { $0.intersects(row.frame) } }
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
