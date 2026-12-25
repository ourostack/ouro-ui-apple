import XCTest

/// Throwaway: does app.snapshot() leave out the page behind something open, where the printed tree keeps it?
@MainActor final class LayerProbeTests: XCTestCase {
    func testLayers() throws {
        for kind in ["none", "sheet", "uikit", "cover", "alert", "dialog", "popover"] {
            let app = XCUIApplication()
            app.launchArguments = ["-page", "unasked", "-bug", kind == "none" ? "0" : "1", "-kind", kind]
            app.launch()
            Thread.sleep(forTimeInterval: 4)
            let printed = app.debugDescription
            for window in try app.snapshot().children {
                func words(_ n: any XCUIElementSnapshot) -> [String] { (n.elementType != .other && !n.label.isEmpty ? [n.label] : []) + n.children.flatMap(words) }
                print("LAYERS \(kind) snapshot: \(window.children.count) children, words \(window.children.map { Array(words($0).prefix(3)) })")
            }
            print("LAYERS \(kind) printed: page \(printed.contains("Kitchen")), news \(printed.contains("pal's pal") || printed.contains("Got it"))")
        }
    }
}
