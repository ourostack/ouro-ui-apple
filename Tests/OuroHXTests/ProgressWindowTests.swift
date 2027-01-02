#if os(macOS)
import AppKit
import OuroHX
import SwiftUI
import Testing

@Suite(.serialized) @MainActor struct ProgressWindowTests {
    private final class Bounds {
        var sizes: [String: CGSize] = [:]
    }

    @Test func progressHasARoleNameAndValue() async throws {
        let app = NSApplication.shared, ask = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        _ = app.perform(ask, with: true, with: "AXEnhancedUserInterface")
        defer { _ = app.perform(ask, with: false, with: "AXEnhancedUserInterface") }

        // A Mac has two roles for progress: its own bar is a busy indicator while its value is unknown.
        let known = "AXProgressIndicator", unknown = "AXBusyIndicator"
        for (role, indeterminate) in [(known, false), (unknown, true)] {
            let system = NSProgressIndicator()
            system.isIndeterminate = indeterminate
            #expect(system.accessibilityRole()?.rawValue == role)
        }

        let samples: [(name: String, bar: OuroProgress, role: String, value: String)] = [
            ("Uploading photos", OuroProgress("Uploading photos", value: 3, max: 8, showValue: true), known, "38%"),
            ("Downloading update", OuroProgress("Downloading update", value: 200, hideLabel: true), known, "100%"),
            ("Preparing your cookbook", OuroProgress("Preparing your cookbook", value: nil), unknown, "Loading"),
            ("Waiting", OuroProgress("Waiting", value: 1, min: 2, max: 2, indeterminateText: "Please wait"), unknown, "Please wait"),
        ]
        let bounds = Bounds()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 320, height: 240),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: VStack {
            ForEach(samples.indices, id: \.self) { index in
                samples[index].bar
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { bounds.sizes[samples[index].name] = $0 }
            }
        }.frame(width: 320, height: 240))
        window.alphaValue = 0
        window.orderBack(nil)
        defer { window.close() }

        let root = ReplayWindow.Node(object: try #require(window.contentView))
        let roles = [known, unknown]
        for _ in 0..<100 {
            if root.all().filter({ roles.contains($0.role) }).count == samples.count,
               bounds.sizes.count == samples.count { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        let nodes = root.all()
        #expect(nodes.filter { roles.contains($0.role) }.count == samples.count)
        for (name, _, role, value) in samples {
            let bars = nodes.filter { $0.role == role && $0.name == name }
            let bar = try #require(bars.first, "\(name): \(nodes.map { "\($0.role) \($0.name)" })")
            #expect(bars.count == 1)
            let spoken = bar.answer("accessibilityValueDescription") as? String ?? bar.value as? String
            #expect(spoken == value, "\(name): \(String(describing: spoken))")
        }

        // A bar whose value is unknown slides a segment past its ends every 1.4 seconds: the outline holds still.
        for _ in 0..<15 {
            for (name, _, role, _) in samples {
                let bar = try #require(root.all().first { $0.role == role && $0.name == name })
                let size = try #require(bounds.sizes[name])
                #expect(size.width > 0 && size.height > 0)
                #expect(abs(bar.frame.width - size.width) < 1, "\(name): \(bar.frame.size) must cover the drawn width of \(size)")
                #expect(abs(bar.frame.height - size.height) < 1, "\(name): \(bar.frame.size) must cover the drawn height of \(size)")
            }
            try await Task.sleep(for: .milliseconds(100))
        }
    }
}
#endif
