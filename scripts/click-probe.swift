import AppKit
import OuroHX
import SwiftUI
struct Page: View {
    let kind: String
    @State var text = ""
    var chat: some View {
        VStack(spacing: 0) {
            OuroMessageList("Chat") { ForEach(0..<20, id: \.self) { n in OuroMessage(role: n % 2 == 0 ? .user : .assistant) { Text("\(n): a few more words here") } } }.frame(height: 200)
            OuroComposer("Message", text: $text, placeholder: "Write") { _ in }.padding(12)
        }
    }
    var body: some View {
        switch kind {
        case "bare": chat
        case "scroll": ScrollView { VStack(alignment: .leading) { Text("Header"); chat } }
        case "scroll+plain field": ScrollView { VStack { TextField("Msg", text: $text).textFieldStyle(.plain) } }
        case "scroll+vertical field": ScrollView { VStack { TextField("Msg", text: $text, axis: .vertical).textFieldStyle(.plain) } }
        case "toaster": chat.ouroToaster()
        case "fold": OuroFoldReader { _, _ in chat }
        default: OuroFoldReader { _, _ in ScrollView { VStack(alignment: .leading) { Text("Header"); chat } } }.ouroToaster()
        }
    }
}
final class Win: NSWindow { override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { r }; override var canBecomeKey: Bool { true }; override var isKeyWindow: Bool { true } }
final class App: NSApplication { override var isActive: Bool { true }; override var isFullKeyboardAccessEnabled: Bool { UserDefaults.standard.bool(forKey: "fka") } }
@MainActor func find<T: NSView>(_ v: NSView, _: T.Type) -> T? { (v as? T) ?? v.subviews.lazy.compactMap { find($0, T.self) }.first }
@MainActor func run() async {
    for kind in ["bare", "scroll", "scroll+plain field", "scroll+vertical field", "toaster", "fold", "all"] {
        let w = Win(contentRect: CGRect(x: 0, y: 0, width: 900, height: 450), styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: Page(kind: kind).ouroTheme(.pearl))
        w.alphaValue = 0; w.setFrameOrigin(NSPoint(x: -4000, y: -4000)); w.orderBack(nil)
        try? await Task.sleep(for: .milliseconds(900))
        w.makeFirstResponder(w.contentView)
        guard let t = find(w.contentView!, NSTextField.self) else { print(kind, "no field"); continue }
        let r = t.convert(t.bounds, to: nil), at = NSPoint(x: r.midX, y: r.midY)
        let hit = w.contentView!.superview!.hitTest(at).map { String(describing: type(of: $0)).prefix(50) } ?? "nil"
        func ev(_ t: NSEvent.EventType) -> NSEvent { NSEvent.mouseEvent(with: t, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
        let up = ev(.leftMouseUp); NSApp.postEvent(up, atStart: false); w.sendEvent(ev(.leftMouseDown))
        try? await Task.sleep(for: .milliseconds(100)); w.sendEvent(up); try? await Task.sleep(for: .milliseconds(700))
        print(kind, "| field", r, "| hit", hit, "->", w.firstResponder.map { String(describing: type(of: $0)).prefix(40) } ?? "nil")
        w.close()
    }
    exit(0)
}
_ = App.shared
NSApplication.shared.setActivationPolicy(.prohibited)
Task { @MainActor in await run() }
NSApp.run()
