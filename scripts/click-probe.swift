import AppKit
import OuroHX
import SwiftUI
let all = ["label", "limit", "pad", "frame", "key", "hint", "send", "haptic", "animation", "prompt", "stack"]
let kinds = ["OuroComposer", "full"] + all.map { "only " + $0 } + all.map { "without " + $0 }
struct Page: View {
    let kind: String
    @State var text = ""
    @FocusState var f: Bool
    func has(_ p: String) -> Bool { kind == "full" || kind == "only " + p || (kind.hasPrefix("without ") && kind != "without " + p) }
    var body: some View {
        VStack {
            Spacer()
            if kind == "OuroComposer" { OuroComposer("Message", text: $text, placeholder: "Write") { _ in } } else { made }
            Spacer()
        }.padding(20)
    }
    var field: some View {
        TextField("Msg", text: $text, prompt: has("prompt") ? Text("Write").foregroundStyle(Color.gray) : nil, axis: .vertical).textFieldStyle(.plain)
            .when(has("label")) { AnyView($0.accessibilityLabel(Text("Msg"))) }
            .when(has("limit")) { AnyView($0.lineLimit(1...6)) }
            .focused($f)
            .when(has("pad")) { AnyView($0.padding(.vertical, 6)) }
            .when(has("frame")) { AnyView($0.frame(minHeight: 44, alignment: .center)) }
            .when(has("key")) { AnyView($0.onKeyPress(.return, phases: .down) { _ in .handled }) }
            .when(has("hint")) { AnyView($0.accessibilityHint(Text("Return sends."))) }
    }
    var made: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return VStack(alignment: .leading, spacing: 8) {
            if has("stack") { EmptyView() }
            HStack(alignment: .bottom, spacing: 8) {
                field
                if has("send") { Button {} label: { Image(systemName: "arrow.up").frame(width: 32, height: 32).background(Color.blue, in: Circle()).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }.buttonStyle(.ouroPress).disabled(text.isEmpty) }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 4)
        .background(Color.white, in: shape)
        .overlay { shape.strokeBorder(Color.red, lineWidth: f ? 2 : 1) }
        .contentShape(shape)
        .onTapGesture { f = true }
        .when(has("haptic")) { AnyView($0.ouroHaptic(.turned, trigger: 0)) }
        .when(has("animation")) { AnyView($0.animation(.default, value: f)) }
    }
}
extension View { func when(_ on: Bool, _ then: (Self) -> AnyView) -> AnyView { on ? then(self) : AnyView(self) } }
final class Win: NSWindow { override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { r }; override var canBecomeKey: Bool { true }; override var isKeyWindow: Bool { true } }
final class App: NSApplication { override var isActive: Bool { true }; override var isFullKeyboardAccessEnabled: Bool { UserDefaults.standard.bool(forKey: "fka") } }
@MainActor func find<T: NSView>(_ v: NSView, _: T.Type) -> T? { (v as? T) ?? v.subviews.lazy.compactMap { find($0, T.self) }.first }
@MainActor func run() async {
    print(ProcessInfo.processInfo.operatingSystemVersionString)
    for kind in kinds { for place in ["middle"] {
        let w = Win(contentRect: CGRect(x: 0, y: 0, width: 900, height: 450), styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: Page(kind: kind).ouroTheme(.pearl))
        w.alphaValue = 0; w.setFrameOrigin(NSPoint(x: -4000, y: -4000)); w.orderBack(nil)
        try? await Task.sleep(for: .milliseconds(900))
        w.makeFirstResponder(w.contentView)
        guard let t = find(w.contentView!, NSTextField.self) else { print(kind, "no field"); continue }
        let r = t.convert(t.bounds, to: nil), at = place == "middle" ? NSPoint(x: r.midX, y: r.midY) : NSPoint(x: r.minX - 6, y: r.midY)
        let hit = w.contentView!.superview!.hitTest(at).map { String(describing: type(of: $0)).prefix(50) } ?? "nil"
        func ev(_ t: NSEvent.EventType) -> NSEvent { NSEvent.mouseEvent(with: t, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
        let up = ev(.leftMouseUp); NSApp.postEvent(up, atStart: false); w.sendEvent(ev(.leftMouseDown))
        try? await Task.sleep(for: .milliseconds(100)); w.sendEvent(up); try? await Task.sleep(for: .milliseconds(700))
        print(kind, "|", place, "| hit", hit.prefix(20), "->", w.firstResponder.map { String(describing: type(of: $0)).prefix(40) } ?? "nil")
        w.close()
    } }
    exit(0)
}
_ = App.shared
NSApplication.shared.setActivationPolicy(.prohibited)
Task { @MainActor in await run() }
NSApp.run()
