import OuroHXTesting
import XCTest

/// PROBE, never merge.
@MainActor final class SheetSidesProbe: XCTestCase {
    func testSides() throws {
        continueAfterFailure = true
        let hinge = try OuroDuoHinge()
        try hinge.set(.closed)
        try look("shut", hinge)
        try hinge.rotateRight()
        try look("turned", hinge)
        for _ in 0..<3 { try hinge.rotateRight() }
    }

    private func look(_ pose: String, _ hinge: OuroDuoHinge) throws {
        for (name, args) in [("medium", ["-open", "1", "-sheetDetent", "medium"]), ("large", ["-open", "1", "-sheetDetent", "large"]),
                             ("fitted", ["-open", "1"]), ("own", ["-foldSheet", "1"])] {
            for fix in ["0", "1"] {
                let app = XCUIApplication()
                app.launchArguments = ["-page", "sheet", "-sheetSides", fix] + args
                app.launch()
                let seen = app.descendants(matching: .any).matching(identifier: "probe.sides").firstMatch
                print("SIDES \(pose) \(name) fix=\(fix) opened=\(seen.waitForExistence(timeout: 15))")
                Thread.sleep(forTimeInterval: 1.5)
                print("SIDES \(pose) \(name) fix=\(fix) window=\(app.windows.firstMatch.frame) \(seen.exists ? seen.label : "-")")
                for id in ["Save", "Done", "Close", "Weeknights"] where app.buttons[id].firstMatch.exists {
                    print("SIDES \(pose) \(name) fix=\(fix) button \(id) \(app.buttons[id].firstMatch.frame)")
                }
                try hinge.shot("\(pose)-\(name)-fix\(fix)")
                app.terminate()
            }
        }
    }
}
