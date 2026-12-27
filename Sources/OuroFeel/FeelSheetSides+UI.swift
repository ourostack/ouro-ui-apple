#if canImport(XCTest) && os(iOS)
import CoreGraphics
public import OuroFeelCore
public import XCTest

extension OuroFeel {
    /// A sheet sits even (the content is the canvas): call it with a sheet open. What is in the sheet has the same room on
    /// its left and right, unless the sheet reaches up beside the clock. ``look(on:floating:)`` runs it whenever a sheet is
    /// open; a full-screen cover is a page, not a sheet.
    public func sheetSitsEven() -> FeelResult {
        Self.screenRead.startCheck()
        return openSheetSitsEven() ?? {
            var result = FeelResult.judged(check: FeelCheck.sheetSitsEven.name, passing: "", failing: { _ in "" },
                                           findings: [.couldNotCheck("no sheet was open over the page")])
            result.environment = environment
            return result
        }()
    }

    /// Nil when no sheet is open.
    func openSheetSitsEven() -> FeelResult? {
        guard let (sheet, window) = openSheet() else { return nil }
        var controls: [CGRect] = [], words: [CGRect] = []
        // iOS reports a cropped photo's frame uncropped, so what is in a control counts only as far as the control goes.
        func walk(_ node: any XCUIElementSnapshot, within control: CGRect) {
            let type = node.elementType
            if Self.systemPlaced.contains(type) { return }
            var within = control
            if [.button, .textField, .secureTextField, .searchField, .textView, .cell, .slider, .segmentedControl].contains(type) {
                controls.append(node.frame)
                within = control.intersection(node.frame)
            } else if type == .staticText || type == .image {
                words.append(node.frame.intersection(control))
            }
            // A row that scrolls sideways runs off the side on purpose.
            if Self.scrollTypes.contains(type), Self.sideways(node) { return }
            node.children.forEach { walk($0, within: within) }
        }
        walk(sheet, within: .infinite)
        var result = FeelSheetSides.check(controls: controls, words: words, window: window,
                                          clockBottom: clockArea(window: window).parts.map(\.frame.maxY).max() ?? window.minY)
        result.environment = environment
        return result
    }
}
#endif
