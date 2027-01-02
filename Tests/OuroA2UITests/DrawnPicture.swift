import CoreGraphics
import Foundation
@testable import OuroHXTesting
import SwiftUI
import Testing

/// A view as it draws, equal to another picture when no pixel differs by more than the renderer's own noise
/// (`OuroSnapshot.channelNoise`). Never compare the PNGs' bytes: the same view drawn twice in one process can land a
/// level apart (#285).
@MainActor struct DrawnPicture: @MainActor Equatable {
    let image: CGImage
    var info = ""

    init(_ view: some View) throws {
        image = try #require(OuroSnapshot.render(view.padding(16).frame(width: 390, alignment: .top).ouroTheme(.pearl), size: nil))
    }

    #if os(macOS)
    /// The view as a window draws it, for one with a text field: the real field with its text, where `ImageRenderer` can
    /// only draw a placeholder whose height isn't always the field's (#173, #1054). The window is never shown.
    init(inWindow view: some View) throws {
        let host = NSHostingView(rootView: view.padding(16).frame(width: 390, alignment: .top).ouroTheme(.pearl).environment(\.colorScheme, .light))
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        let drawn = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: drawn)
        image = try #require(drawn.cgImage)
        func fields(_ v: NSView) -> [NSTextField] { (v as? NSTextField).map { [$0] } ?? v.subviews.flatMap(fields) }
        func layers(_ v: NSView, _ d: Int) -> String { "\n" + String(repeating: " ", count: d) + "\(type(of: v)) \(v.frame) a\(v.alphaValue) anim\(v.layer?.animationKeys() ?? [])" + v.subviews.map { layers($0, d + 1) }.joined() }
        let ws = NSWorkspace.shared
        info = "px \(image.width)x\(image.height) bpc \(image.bitsPerComponent) alpha \(image.alphaInfo.rawValue) space \(image.colorSpace?.name as String? ?? "nil") host \(host.frame.size) scale \(window.backingScaleFactor) screen \(window.screen?.localizedName ?? "nil") screens \(NSScreen.screens.map { "\($0.frame) \($0.backingScaleFactor)" }) wspace \(window.colorSpace?.localizedName ?? "nil") app \(NSApp?.isActive ?? false) key \(NSApp?.keyWindow.map { "\(type(of: $0))" } ?? "nil") iskey \(window.isKeyWindow) first \(window.firstResponder.map { "\(type(of: $0))" } ?? "nil") look \(window.effectiveAppearance.name.rawValue) contrast \(ws.accessibilityDisplayShouldIncreaseContrast) motion \(ws.accessibilityDisplayShouldReduceMotion) ax \((NSApp?.accessibilityAttributeValue(NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))).map { "\($0)" } ?? "?") fields \(fields(host).map { "\($0.frame) '\($0.stringValue)' \($0.font?.fontName ?? "") \($0.font?.pointSize ?? 0) editor \($0.currentEditor() != nil) \($0.textColor?.description ?? "")" }) windows \(NSApp?.windows.count ?? 0)" + layers(host, 1)
    }
    #endif

    static func == (a: Self, b: Self) -> Bool {
        let d = OuroSnapshot.difference(a.image, b.image)
        if d != 0, let out = ProcessInfo.processInfo.environment["PROBE_OUT"] { save(a, b, "\(out)/eq-\(UUID().uuidString.prefix(6))") }
        return d == 0
    }

    static func save(_ a: Self, _ b: Self, _ to: String) {
        try? FileManager.default.createDirectory(atPath: (to as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try? OuroSnapshot.png(a.image)?.write(to: URL(filePath: to + "-a.png"))
        try? OuroSnapshot.png(b.image)?.write(to: URL(filePath: to + "-b.png"))
        try? "\(Date())\nshare \(OuroSnapshot.difference(a.image, b.image)) \(where_(a.image, b.image))\nA \(a.info)\nB \(b.info)".write(toFile: to + ".txt", atomically: true, encoding: .utf8)
    }

    /// The box the pixels over the noise are in, and the most any channel moved.
    static func where_(_ a: CGImage, _ b: CGImage) -> String {
        guard a.width == b.width, a.height == b.height, let p = OuroSnapshot.rgba(a), let q = OuroSnapshot.rgba(b) else { return "sizes \(a.width)x\(a.height) \(b.width)x\(b.height)" }
        var (x0, y0, x1, y1, most) = (Int.max, Int.max, -1, -1, 0)
        for i in p.indices {
            let d = abs(Int(p[i]) - Int(q[i])); most = max(most, d)
            if d > 2 { let (x, y) = ((i / 4) % a.width, i / 4 / a.width); (x0, y0, x1, y1) = (min(x0, x), min(y0, y), max(x1, x), max(y1, y)) }
        }
        return "x\(x0)-\(x1) y\(y0)-\(y1) most \(most)"
    }
}
