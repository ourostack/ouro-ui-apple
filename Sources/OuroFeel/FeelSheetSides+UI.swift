#if canImport(XCTest) && os(iOS)
import CoreGraphics
public import OuroFeelCore
public import XCTest

extension OuroFeel {
    /// A sheet sits even (the content is the canvas): call it with a sheet open. What is in the sheet has the same room on
    /// its left and right, unless the sheet reaches up beside the clock. ``look(on:floating:)`` runs it whenever something
    /// is open over the page.
    public func sheetSitsEven() -> FeelResult {
        openSheetSitsEven() ?? {
            var result = FeelResult.judged(check: FeelCheck.sheetSitsEven.name, passing: "", failing: { _ in "" },
                                           findings: [.couldNotCheck("nothing was open over the page")])
            result.environment = environment
            return result
        }()
    }

    /// Nil when nothing is open over the page.
    func openSheetSitsEven() -> FeelResult? {
        guard FeelLayers.titles(app.debugDescription)?.count ?? 0 > 1, let root = try? app.snapshot(),
              let sheet = Self.layers(in: root).last else { return nil }
        var controls: [CGRect] = [], words: [CGRect] = []
        func walk(_ node: any XCUIElementSnapshot) {
            let type = node.elementType
            if Self.systemPlaced.contains(type) { return }
            if [.button, .textField, .secureTextField, .searchField, .textView, .cell, .slider, .segmentedControl].contains(type) {
                controls.append(node.frame)
            } else if type == .staticText || type == .image {
                words.append(node.frame)
            }
            // A row that scrolls sideways runs off the side on purpose.
            if Self.scrollTypes.contains(type), Self.sideways(node) { return }
            node.children.forEach(walk)
        }
        walk(sheet)
        let window = Self.mainWindow(root)
        var result = FeelSheetSides.check(controls: controls, words: words, window: window,
                                          clockBottom: clockArea(window: window).parts.map(\.frame.maxY).max() ?? window.minY)
        result.environment = environment
        return result
    }
}
#endif
