#if os(macOS)
import AppKit
@testable import OuroHX
import SwiftUI
import Testing

@Suite(.serialized) @MainActor struct TabProbe {
    @Test func edges() async throws {
        try await ReplayWindow.runEvents()
        let page = VStack { OuroTextField("Above", text: .constant("")); OuroButton("Edit") {}; OuroTextField("Below", text: .constant("")) }
            .ouroDialog("D", isPresented: .constant(true)) { OuroTextField("N", text: .constant("")) } actions: { OuroButton("Save") {} }
        let w = ReplayWindow(page.padding(20).frame(width: 640, height: 560).ouroTheme(.pearl), size: CGSize(width: 640, height: 560))
        try await Task.sleep(for: .milliseconds(2000))
        func rect(_ v: NSView) -> String { NSStringFromRect(v.convert(v.bounds, to: nil)) }
        func say() -> String { let r = w.window.firstResponder; return "\(r.map { String(describing: type(of: $0)).prefix(40).description } ?? "nil") \((r as? NSView).map(rect) ?? "")" }
        print("diag edges opened \(say())")
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        for v in all(w.window.contentView!) where v.canBecomeKeyView { print("diag view \(type(of: v)) \(rect(v)) next=\(v.nextKeyView.map { "\(type(of: $0))" + rect($0) } ?? "nil") valid=\(v.nextValidKeyView.map { "\(type(of: $0))" + rect($0) } ?? "nil")") }
        for n in w.nodes where ["AXButton", "AXTextField"].contains(n.role) { print("diag node \(n.role) \(n.name) \(NSStringFromRect(w.window.convertFromScreen(n.frame)))") }
        let edges = all(w.window.contentView!).compactMap { $0 as? OuroFocusEdges.Edge }
        let guards = edges.first?.edges
        for e in edges { e.edges = nil }
        for e in edges {
            for forward in [true, false] {
                for way in ["selectFrom", "responderThenSelect", "recalc", "tabKey"] {
                    w.window.makeFirstResponder(nil)
                    switch way {
                    case "selectFrom": if forward { w.window.selectKeyView(following: e) } else { w.window.selectKeyView(preceding: e) }
                    case "responderThenSelect":
                        w.window.makeFirstResponder(e); try await Task.sleep(for: .milliseconds(100))
                        if forward { w.window.selectNextKeyView(nil) } else { w.window.selectPreviousKeyView(nil) }
                    case "recalc": w.window.recalculateKeyViewLoop(); if forward { w.window.selectKeyView(following: e) } else { w.window.selectKeyView(preceding: e) }
                    default: 
                        w.window.makeFirstResponder(e); try await Task.sleep(for: .milliseconds(100))
                        w.window.contentView?.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: forward ? [] : .shift, timestamp: 0, windowNumber: w.window.windowNumber, context: nil, characters: forward ? "\t" : "\u{19}", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48)!)
                    }
                    try await Task.sleep(for: .milliseconds(250))
                    print("diag edge \(rect(e)) \(forward ? "fwd" : "back") \(way) -> \(say())")
                }
            }
        }
        for e in edges { e.edges = guards }
        await w.close()
    }
}
#endif
