#if canImport(XCTest) && os(iOS)
import CoreGraphics
public import OuroFeelCore
public import XCTest

extension OuroFeel {
    /// A sheet shows a way out (your intent is the unit): call it with a sheet open. A grabber, or a button named Close,
    /// Cancel, Done or the like, is on screen. ``look(on:floating:)`` runs it whenever a sheet is open.
    public func sheetShowsAWayOut() -> FeelResult {
        Self.screenRead.startCheck()
        return openSheetShowsAWayOut() ?? {
            var result = FeelResult.judged(check: FeelCheck.sheetShowsAWayOut.name, passing: "", failing: { _ in "" },
                                           findings: [.couldNotCheck("no sheet was open over the page")])
            result.environment = environment
            return result
        }()
    }

    /// Nil when no sheet is open.
    func openSheetShowsAWayOut() -> FeelResult? {
        guard let (sheet, window) = openSheet() else { return nil }
        var buttons: [(identifier: String, label: String)] = [], grabber = false
        func walk(_ node: any XCUIElementSnapshot) {
            if node.label == "Sheet Grabber" {
                grabber = true
            } else if node.elementType == .button, node.isEnabled, window.intersects(node.frame) {
                buttons.append((node.identifier, node.label))
            }
            node.children.forEach(walk)
        }
        sheet.children.forEach(walk)
        var result = FeelSheetWayOut.check(buttons: buttons, grabber: grabber)
        result.environment = environment
        return result
    }

    /// The sheet open over the page and the window it is in, or nil. An alert and a dialog are iOS's own and end with a
    /// choice; a full-screen cover is a page (Anyhoo's reader), and may be a step nobody is meant to leave, such as signing
    /// in. A cover fills the window; a sheet never does, full height included. iOS's tap-to-dismiss region can't tell them
    /// apart: behind a sheet at full height it has no name (Poopalz, 2026-12-26).
    func openSheet() -> (sheet: any XCUIElementSnapshot, window: CGRect)? {
        guard FeelLayers.titles(app.debugDescription)?.count ?? 0 > 1, let root = readScreen(),
              let sheet = Self.layers(in: root).last else { return nil }
        let window = Self.mainWindow(root)
        func isNoSheet(_ node: any XCUIElementSnapshot) -> Bool {
            // A popover and a menu go away with a tap beside them.
            [.alert, .sheet, .popover, .menu].contains(node.elementType)
                // The region behind a sheet is larger than the window.
                || (abs(node.frame.width - window.width) < 1 && abs(node.frame.height - window.height) < 1)
                || node.children.contains(where: isNoSheet)
        }
        return sheet.children.contains(where: isNoSheet) ? nil : (sheet, window)
    }
}
#endif
