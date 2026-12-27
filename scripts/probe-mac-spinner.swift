// Draws the Mac's spinner as OuroButton does, on black and on white, under each scheme, to look at.
import AppKit
import SwiftUI
struct Cells: View {
    var body: some View {
        HStack(spacing: 0) {
            ForEach([Color.black, .brown, .white], id: \.self) { fill in
                VStack(spacing: 0) {
                    ForEach([ColorScheme.light, .dark], id: \.self) { s in
                        ZStack { fill; ProgressView().tint(.white).environment(\.colorScheme, s) }.frame(width: 120, height: 90)
                    }
                }
            }
        }
    }
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let w = NSWindow(contentRect: CGRect(x: 100, y: 300, width: 360, height: 180), styleMask: [.titled], backing: .buffered, defer: false)
w.contentView = NSHostingView(rootView: Cells())
w.level = .floating
w.makeKeyAndOrderFront(nil)
DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
    let p = Process()
    p.executableURL = URL(filePath: "/usr/sbin/screencapture")
    p.arguments = ["-x", "-l", "\(w.windowNumber)", CommandLine.arguments[1]]
    try? p.run(); p.waitUntilExit(); exit(p.terminationStatus)
}
app.run()
