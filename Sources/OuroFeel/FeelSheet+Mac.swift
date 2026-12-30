#if canImport(XCTest) && os(macOS)
import AppKit
import XCTest

extension OuroFeel {
    /// The screen as a person can use it: while a sheet is open, its window holds only that sheet, the front one when a
    /// sheet has opened another. On an iPhone the system leaves the page behind a sheet out of the tree. A Mac keeps it
    /// there, disabled, so its words and lists were judged as if they were in front of the sheet's (Ouro MD's Print).
    static func inFront(_ root: any XCUIElementSnapshot) -> any XCUIElementSnapshot {
        guard root.children.contains(where: { $0.elementType == .window && openSheet(in: $0) != nil }) else { return root }
        return FeelSnapshot(root, children: root.children.map { child in
            guard child.elementType == .window, let sheet = openSheet(in: child) else { return child }
            return FeelSnapshot(child, children: [sheet])
        })
    }

    static func openSheet(in window: any XCUIElementSnapshot) -> (any XCUIElementSnapshot)? {
        guard let sheet = window.children.last(where: { $0.elementType == .sheet }) else { return nil }
        return openSheet(in: sheet) ?? sheet
    }
}

/// A snapshot with other children than its own.
@MainActor
private final class FeelSnapshot: NSObject, XCUIElementSnapshot {
    private let whole: any XCUIElementSnapshot
    let children: [any XCUIElementSnapshot]

    init(_ whole: any XCUIElementSnapshot, children: [any XCUIElementSnapshot]) { (self.whole, self.children) = (whole, children) }

    var identifier: String { whole.identifier }
    var frame: CGRect { whole.frame }
    var value: Any? { whole.value }
    var title: String { whole.title }
    var label: String { whole.label }
    var elementType: XCUIElement.ElementType { whole.elementType }
    var isEnabled: Bool { whole.isEnabled }
    var horizontalSizeClass: XCUIElement.SizeClass { whole.horizontalSizeClass }
    var verticalSizeClass: XCUIElement.SizeClass { whole.verticalSizeClass }
    var placeholderValue: String? { whole.placeholderValue }
    var isSelected: Bool { whole.isSelected }
    var dictionaryRepresentation: [XCUIElement.AttributeName: Any] {
        var said = whole.dictionaryRepresentation
        said[.children] = children.map(\.dictionaryRepresentation)
        return said
    }
}
#endif
