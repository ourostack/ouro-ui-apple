import AppKit
import SwiftUI
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let w = NSWindow(contentRect: CGRect(x: 100, y: 100, width: 400, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
struct Page: View { var body: some View { VStack { ForEach(0..<3) { Button("P\($0)") {}.buttonStyle(.plain) }; Button("K") {}.buttonStyle(.plain).onKeyPress(.return) { .handled } }.frame(width: 400, height: 400) } }
w.contentView = NSHostingView(rootView: Page())
w.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
func say(_ n: String) {
    let r = w.firstResponder, v = r as? NSView
    print("diag real \(n) active=\(app.isActive) key=\(w.isKeyWindow) fka=\(app.isFullKeyboardAccessEnabled) \(r.map { String(describing: type(of: $0)) } ?? "nil") \(v.map { NSStringFromRect($0.convert($0.bounds, to: nil)) } ?? "")"); fflush(stdout)
}
func tab(_ system: Bool) {
    if system {
        for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 48, keyDown: down)?.post(tap: .cghidEventTap) }
    } else {
        for t in [NSEvent.EventType.keyDown, .keyUp] { app.postEvent(NSEvent.keyEvent(with: t, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48)!, atStart: false) }
    }
}
Task { @MainActor in
    try? await Task.sleep(for: .seconds(2))
    for system in [true, false] {
        w.makeFirstResponder(nil); say("system=\(system) start")
        for i in 1...6 { tab(system); try? await Task.sleep(for: .milliseconds(700)); say("system=\(system) tab\(i)") }
    }
    exit(0)
}
app.run()
