import AppKit
import SwiftUI
/// Does a rounded `clipShape` lose the click at a field's exact middle, as a rounded `contentShape` does (#606)?
struct Page: View {
    let how: String, radius: CGFloat, height: CGFloat
    @State var text = ""
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let field = TextField("Name", text: $text).textFieldStyle(.plain).padding(.horizontal, 12).frame(width: 350, height: height)
        VStack { Spacer()
            switch how {
            case "content": field.contentShape(shape).onTapGesture {}
            case "clip": field.clipShape(shape)
            case "clip-tap": field.clipShape(shape).onTapGesture {}
            default: field
            }
            Spacer() }.padding(20)
    }
}
@MainActor func find(_ v: NSView) -> NSView? { v is NSTextField ? v : v.subviews.lazy.compactMap { find($0) }.first }
@MainActor func run() async {
    print(ProcessInfo.processInfo.operatingSystemVersionString)
    for how in ["none", "content", "clip", "clip-tap"] {
        var bad: [String] = [], tried = 0
        for radius in [6, 8, 10, 12, 14, 16, 18, 20, 22, 24, 28] as [CGFloat] { for height in stride(from: 36, through: 72, by: 4) as StrideThrough<CGFloat> {
            let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 420, height: 320), styleMask: [.titled], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: Page(how: how, radius: radius, height: height))
            w.alphaValue = 0; w.orderBack(nil)
            try? await Task.sleep(for: .milliseconds(120))
            defer { w.close() }
            guard let t = find(w.contentView!) else { print("no field"); continue }
            tried += 1
            let f = t.convert(t.bounds, to: nil), whole = w.contentView!.superview!
            let missed = stride(from: -6.0, through: 6.0, by: 0.25).filter { whole.hitTest(NSPoint(x: f.midX, y: f.midY + $0))?.isDescendant(of: t) != true }
            if !missed.isEmpty { bad.append("r\(Int(radius))h\(Int(height))@\(missed)") }
        } }
        print("\(how): \(bad.count) of \(tried) miss \(bad.prefix(12))")
    }
    exit(0)
}
setvbuf(stdout, nil, _IOLBF, 0)
NSApplication.shared.setActivationPolicy(.prohibited)
Task { @MainActor in await run() }
NSApp.run()
