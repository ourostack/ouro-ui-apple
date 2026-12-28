#if os(macOS)
import AppKit
@testable import OuroHX
import SwiftUI
import Testing

@Suite(.serialized) @MainActor struct TabProbe {
    func walk(_ name: String, _ page: some View) async throws {
        try await ReplayWindow.runEvents()
        let w = ReplayWindow(page.padding(20).frame(width: 640, height: 560).ouroTheme(.pearl), size: CGSize(width: 640, height: 560))
        try await Task.sleep(for: .milliseconds(800))
        func say() -> String {
            guard let r = w.window.firstResponder else { return "nil" }
            let v = r as? NSView
            return "\(String(describing: type(of: r)).prefix(60)) \(v.map { NSStringFromRect($0.convert($0.bounds, to: nil)) } ?? "") next=\(v?.nextValidKeyView.map { String(describing: type(of: $0)).prefix(40) + NSStringFromRect($0.convert($0.bounds, to: nil)) } ?? "nil")"
        }
        w.window.makeFirstResponder(nil)
        print("diag \(name) start \(say())")
        for i in 1...5 {
            if w.window.firstResponder === w.window.contentView { w.window.makeFirstResponder(nil) }
            try w.key("Tab")
            try await Task.sleep(for: .milliseconds(700))
            print("diag \(name) tab\(i) \(say())")
        }
        w.window.selectNextKeyView(nil)
        try await Task.sleep(for: .milliseconds(500))
        print("diag \(name) selectNext \(say())")
        await w.close()
    }

    @Test func walks() async throws {
        try await walk("plain", VStack { ForEach(0..<3) { Button("P\($0)") {} } })
        try await walk("plainstyle", VStack { ForEach(0..<3) { Button("P\($0)") {}.buttonStyle(.plain) } })
        try await walk("plainkey", VStack { ForEach(0..<3) { Button("P\($0)") {}.onKeyPress(.return) { .handled } } })
        try await walk("ourostyle", VStack { ForEach(0..<3) { Button("P\($0)") {}.buttonStyle(.ouro()) } })
        try await walk("ouro", VStack { ForEach(0..<3) { OuroButton("P\($0)") {} } })
        try await walk("toggles", VStack { ForEach(0..<3) { OuroSwitch("P\($0)", isOn: .constant(false)) } })
        try await walk("mixed", VStack { OuroButton("Before") {}; OuroTextField("T", text: .constant("")); OuroButton("Edit") {}; OuroSwitch("A", isOn: .constant(false)); OuroButton("Last") {} })
        try await walk("ouro-dialogmod", VStack { ForEach(0..<3) { OuroButton("P\($0)") {} } }.ouroDialog("D", isPresented: .constant(false)) { EmptyView() } actions: { EmptyView() })
        try await walk("section", VStack { ForEach(0..<3) { OuroButton("P\($0)") {} } }.focusSection())
        try await walk("open-dialog", VStack { OuroTextField("B", text: .constant("")) }.ouroDialog("D", isPresented: .constant(true)) { OuroTextField("N", text: .constant("")) } actions: { OuroButton("Save") {} })
    }
}
#endif
