import AppKit
import OuroHX
import SwiftUI
struct Case { var pad: CGFloat = 0, frame: CGFloat = 0, send: CGFloat = 0, bottom = true, fix = "", vertical = true, tap = true, label = "" }
struct Page: View {
    let c: Case
    @State var text = ""
    @FocusState var f: Bool
    var body: some View {
        VStack { Spacer()
            switch c.label {
            case "composer": OuroComposer("Message", text: $text, placeholder: "Write") { _ in }
            default: made
            }
            Spacer() }.padding(20)
    }
    func fix(_ n: String, _ v: some View) -> AnyView {
        switch (c.fix, n) {
        case ("shapeField", "field"), ("shapePad", "pad"), ("shapeFrame", "frame"): AnyView(v.contentShape(Rectangle()))
        case ("fixed", "field"): AnyView(v.fixedSize(horizontal: false, vertical: true))
        case ("group", "pad"): AnyView(VStack(spacing: 0) { v })
        case ("composite", "frame"): AnyView(v.zIndex(1))
        default: AnyView(v)
        }
    }
    var made: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let field = fix("field", TextField("Msg", text: $text, axis: c.vertical ? .vertical : .horizontal).textFieldStyle(.plain).font(.body).lineLimit(1...8).focused($f))
        let padded = c.fix == "spacers" ? AnyView(VStack(spacing: 0) { Color.clear.frame(height: c.pad); field; Color.clear.frame(height: c.pad) }) : c.fix == "inset" ? AnyView(field.safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: c.pad) }.safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: c.pad) }) : c.pad > 0 ? fix("pad", field.padding(.vertical, c.pad)) : field
        let framed = c.frame > 0 ? fix("frame", padded.frame(minHeight: c.frame, alignment: .center)) : padded
        let row = HStack(alignment: c.bottom ? .bottom : .center, spacing: 8) { framed; if c.send > 0 { Color.blue.frame(width: 32, height: c.send) } }
            .padding(.horizontal, 12).padding(.vertical, 4).background(Color.white, in: shape)
            .overlay { shape.strokeBorder(Color.red, lineWidth: 1).allowsHitTesting(c.fix != "ringOff") }
        return c.tap ? AnyView(row.contentShape(shape).onTapGesture { f = true }) : AnyView(row)
    }
}
@MainActor func find(_ v: NSView) -> NSTextField? { (v as? NSTextField) ?? v.subviews.lazy.compactMap { find($0) }.first }
@MainActor func run() async {
    print(ProcessInfo.processInfo.operatingSystemVersionString)
    var cases: [Case] = [Case(label: "composer")]
    for tap in [true, false] { for (frame, send) in [(0, 0), (40, 0), (40, 40), (44, 44), (0, 44)] as [(CGFloat, CGFloat)] { for pad in [0, 2, 4, 6, 8, 10] as [CGFloat] { cases.append(Case(pad: pad, frame: frame, send: send, tap: tap)) } } }
    for pad in [6, 8] as [CGFloat] { cases.append(Case(pad: pad, frame: 40, send: 40, vertical: false)) }
    for fix in ["shapeField", "shapePad", "shapeFrame", "fixed", "group", "composite", "spacers", "inset", "ringOff"] { for (pad, frame, send) in [(6, 0, 0), (8, 0, 0), (8, 40, 40), (8, 44, 44)] as [(CGFloat, CGFloat, CGFloat)] { cases.append(Case(pad: pad, frame: frame, send: send, fix: fix)) } }
    for c in cases {
        let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 390, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: Page(c: c).ouroTheme(.pearl))
        w.alphaValue = 0; w.setFrameOrigin(NSPoint(x: -4000, y: -4000)); w.orderBack(nil)
        try? await Task.sleep(for: .milliseconds(250))
        guard let t = find(w.contentView!) else { print("no field", c); continue }
        let r = t.convert(t.bounds, to: nil), whole = w.contentView!.superview!
        // A column of points from 4 below the field to 4 above it: # lands on the field, . does not.
        let column = stride(from: r.minY - 4 + 0.5, to: r.maxY + 4, by: 1).map { y in whole.hitTest(NSPoint(x: r.midX, y: y))?.isDescendant(of: t) == true ? "#" : "." }.joined()
        let mid = whole.hitTest(NSPoint(x: r.midX, y: r.midY))?.isDescendant(of: t) == true
        print(mid ? "ok " : "BAD", "\(c.label) pad \(c.pad) frame \(c.frame) send \(c.send) tap \(c.tap) vertical \(c.vertical) fix \(c.fix) | y \(r.minY) h \(r.height) |\(column)|")
        w.close()
    }
    exit(0)
}
_ = NSApplication.shared
NSApplication.shared.setActivationPolicy(.prohibited)
Task { @MainActor in await run() }
NSApp.run()
