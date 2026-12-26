#if canImport(XCTest) && os(iOS)
public import OuroFeelCore
public import XCTest

extension OuroFeel {
    /// A sheet shows a way out (your intent is the unit): call it with a sheet open. A grabber, or a button named Close,
    /// Cancel, Done or the like, is on screen. ``look(on:floating:)`` runs it whenever a sheet is open.
    public func sheetShowsAWayOut() -> FeelResult {
        openSheetShowsAWayOut() ?? {
            var result = FeelResult.judged(check: FeelCheck.sheetShowsAWayOut.name, passing: "", failing: { _ in "" },
                                           findings: [.couldNotCheck("no sheet was open over the page")])
            result.environment = environment
            return result
        }()
    }

    /// Nil when no sheet is open. An alert and a dialog are iOS's own and end with a choice; a full-screen cover may be a
    /// step nobody is meant to leave, such as signing in. Only a sheet has iOS's tap-to-dismiss region behind it.
    func openSheetShowsAWayOut() -> FeelResult? {
        guard FeelLayers.titles(app.debugDescription)?.count ?? 0 > 1, let root = try? app.snapshot(),
              let sheet = Self.layers(in: root).last else { return nil }
        let window = Self.mainWindow(root)
        var buttons: [(identifier: String, label: String)] = [], grabber = false, isSheet = false, asks = false
        func walk(_ node: any XCUIElementSnapshot) {
            if node.elementType == .alert || node.elementType == .sheet { asks = true }
            if node.identifier == "PopoverDismissRegion" {
                isSheet = true
            } else if node.label == "Sheet Grabber" {
                grabber = true
            } else if node.elementType == .button, node.isEnabled, window.intersects(node.frame) {
                buttons.append((node.identifier, node.label))
            }
            node.children.forEach(walk)
        }
        walk(sheet)
        guard isSheet, !asks else { return nil }
        var result = FeelSheetWayOut.check(buttons: buttons, grabber: grabber)
        result.environment = environment
        return result
    }
}
#endif
