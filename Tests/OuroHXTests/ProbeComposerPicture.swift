#if os(macOS)
import AppKit
import SwiftUI
import Testing
@testable import OuroHX

@Test @MainActor func composerPictures() throws {
    let out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PICTURES"]!)
    let page = VStack(spacing: 16) {
        ForEach([1, 2, 3], id: \.self) { n in
            OuroComposer("Message", text: .constant(["The heating is off", "in the hall, and the", "kitchen light stays on"].prefix(n).joined(separator: "\n"))) { _ in }
        }
    }.padding(20).frame(width: 340).background(Color.white).environment(\.colorScheme, .light)
    let view = NSHostingView(rootView: page)
    view.frame = CGRect(origin: .zero, size: view.fittingSize)
    let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: .aqua); window.contentView = view; view.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 1))
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2), pixelsHigh: Int(view.bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = view.bounds.size
    view.cacheDisplay(in: view.bounds, to: rep)
    try rep.representation(using: .png, properties: [:])!.write(to: out)
}
#endif
