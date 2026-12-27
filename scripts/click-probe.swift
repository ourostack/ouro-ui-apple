import AppKit
import OuroHX
import SwiftUI
struct Page: View {
    let kind: String, width: CGFloat
    @State var text: String
    var body: some View {
        VStack { Spacer()
            if kind == "composer" { OuroComposer("Message", text: $text, placeholder: "Write") { _ in } } else { OuroTextField("Name", text: $text) }
            Spacer() }.frame(width: width).padding(20)
    }
}
@MainActor func find(_ v: NSView) -> NSView? { (v is NSTextField || v is NSTextView) ? v : v.subviews.lazy.compactMap { find($0) }.first }
@MainActor func run() async {
    print(ProcessInfo.processInfo.operatingSystemVersionString)
    // Where a rounded outline itself says its middle line is not inside it.
    for r in [4, 8, 10, 12, 16, 20, 22, 24] as [CGFloat] { for h in [36, 40, 44, 48] as [CGFloat] {
        let p = RoundedRectangle(cornerRadius: r, style: .continuous).path(in: CGRect(x: 0, y: 0, width: 350, height: h))
        let out = stride(from: 1, to: h, by: 0.25).filter { !p.contains(CGPoint(x: 175, y: $0)) }
        if !out.isEmpty { print("PATH radius \(r) height \(h) not inside at \(out)") }
    } }
    let d = UserDefaults.standard
    func look(_ kind: String, _ theme: OuroThemeName, _ shape: String, _ ring: String, _ back: String, _ text: String, _ width: CGFloat) async {
        d.set(shape, forKey: "pShape"); d.set(ring, forKey: "pRing"); d.set(back, forKey: "pBack")
        let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 420, height: 320), styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: Page(kind: kind, width: width, text: text).ouroTheme(theme))
        w.alphaValue = 0; w.setFrameOrigin(NSPoint(x: -4000, y: -4000)); w.orderBack(nil)
        try? await Task.sleep(for: .milliseconds(250))
        defer { w.close() }
        guard let t = find(w.contentView!) else { print("no field", kind); return }
        let f = t.convert(t.bounds, to: nil), whole = w.contentView!.superview!
        var missed: [String] = []
        for x in [0.1, 0.5, 0.9] { let reach = (f.height / 2 - 0.5).rounded(.down)
            for up in stride(from: -reach, through: reach, by: 0.25) where whole.hitTest(NSPoint(x: f.minX + f.width * x, y: f.midY + up))?.isDescendant(of: t) != true { missed.append("\(x)@\(up)") } }
        print(missed.isEmpty ? "ok " : "BAD", "\(kind) \(theme.rawValue) shape \(shape) ring \(ring) back \(back) chars \(text.count) width \(width) h \(f.height) \(missed.prefix(8))")
    }
    let lines = "one\ntwo\nthree"
    for kind in ["composer", "field"] { for shape in ["shape", "rect", "none"] { for ring in ["on", "off"] { for back in ["on", "off"] { await look(kind, .pearl, shape, ring, back, "", 350) } } } }
    for kind in ["composer", "field"] { for theme in OuroThemeName.allCases { for (shape, ring) in [("shape", "on"), ("shape", "off"), ("rect", "on"), ("rect", "off")] { await look(kind, theme, shape, ring, "on", "", 350) } } }
    for theme in OuroThemeName.allCases { for text in ["one\ntwo", lines] { for (shape, ring) in [("shape", "on"), ("rect", "off")] { await look("composer", theme, shape, ring, "on", text, 333) } } }
    exit(0)
}
NSApplication.shared.setActivationPolicy(.prohibited)
Task { @MainActor in await run() }
NSApp.run()
