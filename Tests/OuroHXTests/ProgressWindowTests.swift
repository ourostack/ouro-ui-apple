#if os(macOS)
import AppKit
import OuroHX
import SwiftUI
import Testing

@Suite(.serialized) @MainActor struct ProgressWindowTests {
    @Test func progressHasARoleNameAndValue() async throws {
        let app = NSApplication.shared, ask = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        _ = app.perform(ask, with: true, with: "AXEnhancedUserInterface")
        defer { _ = app.perform(ask, with: false, with: "AXEnhancedUserInterface") }

        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 320, height: 240),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: VStack {
            OuroProgress("Uploading photos", value: 3, max: 8, showValue: true)
            OuroProgress("Downloading update", value: 200, hideLabel: true)
            OuroProgress("Preparing your cookbook", value: nil)
            OuroProgress("Waiting", value: 1, min: 2, max: 2, indeterminateText: "Please wait")
        }.frame(width: 320, height: 240))
        window.alphaValue = 0
        window.orderBack(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(500))

        let nodes = ReplayWindow.Node(object: try #require(window.contentView)).all()
        for (name, value) in [("Uploading photos", "38%"), ("Downloading update", "100%"),
                              ("Preparing your cookbook", "Loading"), ("Waiting", "Please wait")] {
            let bars = nodes.filter { $0.role == "AXProgressIndicator" && $0.name == name }
            let bar = try #require(bars.first, "\(name): \(nodes.map { "\($0.role) \($0.name)" })")
            #expect(bars.count == 1)
            let spoken = bar.answer("accessibilityValueDescription") as? String ?? bar.value as? String
            #expect(spoken == value, "\(name): \(String(describing: spoken))")
        }
    }
}
#endif
