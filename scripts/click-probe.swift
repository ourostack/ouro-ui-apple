import AppKit
import OuroHX
import SwiftUI
let kinds = ["nothing", "contentShape", "tap", "contentShape+tap", "overlay", "overlayOff", "background", "overlay+contentShape+tap", "overlayOff+contentShape+tap", "overlayOff+tap", "overlay+tap", "shapeBehind+overlayOff", "simultaneous+contentShape", "OuroComposer", "OuroTextField", "OuroTextField password"]
struct Page: View {
    let kind: String
    @State var text = ""
    @FocusState var f: Bool
    var parts: Set<String> { Set(kind.split(separator: "+").map(String.init)) }
    var body: some View {
        VStack {
            Spacer()
            switch kind {
            case "OuroComposer": OuroComposer("Message", text: $text, placeholder: "Write") { _ in }
            case "OuroTextField": OuroTextField("Name", text: $text)
            case "OuroTextField password": OuroTextField("Name", text: $text, type: .password)
            default: made
            }
            Spacer()
        }.padding(20)
    }
    var made: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous), p = parts
        return HStack { TextField("Msg", text: $text, axis: .vertical).textFieldStyle(.plain).focused($f) }.padding(12)
            .when(p.contains("background")) { AnyView($0.background(Color.gray, in: shape) ) }
            .when(p.contains("overlay")) { AnyView($0.overlay { shape.strokeBorder(Color.red, lineWidth: 1) } ) }
            .when(p.contains("overlayOff")) { AnyView($0.overlay { shape.strokeBorder(Color.red, lineWidth: 1).allowsHitTesting(false) } ) }
            .when(p.contains("shapeBehind")) { AnyView($0.background { Color.clear.contentShape(shape).onTapGesture { f = true } } ) }
            .when(p.contains("contentShape")) { AnyView($0.contentShape(shape) ) }
            .when(p.contains("simultaneous")) { AnyView($0.simultaneousGesture(TapGesture().onEnded { f = true }) ) }
            .when(p.contains("tap")) { AnyView($0.onTapGesture { f = true } ) }
    }
}
extension View { func when(_ on: Bool, _ then: (Self) -> AnyView) -> AnyView { on ? then(self) : AnyView(self) } }
final class Win: NSWindow { override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { r }; override var canBecomeKey: Bool { true }; override var isKeyWindow: Bool { true } }
final class App: NSApplication { override var isActive: Bool { true }; override var isFullKeyboardAccessEnabled: Bool { UserDefaults.standard.bool(forKey: "fka") } }
@MainActor func find<T: NSView>(_ v: NSView, _: T.Type) -> T? { (v as? T) ?? v.subviews.lazy.compactMap { find($0, T.self) }.first }
@MainActor func run() async {
    print(ProcessInfo.processInfo.operatingSystemVersionString)
    for kind in kinds { for place in ["middle", "padding"] {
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
