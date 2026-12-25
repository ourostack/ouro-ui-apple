#if canImport(XCTest) && os(iOS)
import CoreGraphics
public import Foundation
public import OuroFeelCore
public import XCTest

extension OuroFeel {
    /// The clock stays readable (motion and chrome never surprise): the clock and battery stand out from what the app
    /// paints behind them, at rest and after each of `swipes` slow swipes up and back down the list named by identifier or
    /// label, or the biggest list on screen (with none, at rest only). XCUITest takes its pictures between swipes, while the list is still coming to rest, and once it has.
    public func clockStaysReadable(scrolling list: String? = nil, swipes: Int = 3) -> FeelResult {
        let looks = statusLooks(scrolling: list, swipes: swipes)
        var result = FeelStatus.check(looks)
        result.environment = environment
        return result
    }

    func statusLooks(scrolling list: String?, swipes: Int) -> [FeelStatusLook] {
        // Not the unnamed spaces around the clock and battery, nor the signal bars: iOS draws those faint with no signal,
        // which a simulator never has.
        let window = windowFrame, parts = statusBar(window: window).parts.filter { !$0.name.isEmpty && $0.name != "Cellular" }
        let read = readList(list)
        guard !parts.isEmpty, list == nil || read != nil else { return [] }
        let start = Date()
        var looks: [FeelStatusLook] = []
        func look(moving: Bool) {
            let t = Date().timeIntervalSince(start)
            guard let picture = picture() else { return }
            for part in parts {
                let rgba = Self.rgba(in: part.frame, of: picture, window: window)
                if let seen = FeelStatusLook(t: t, part: "\"\(part.name)\"", rgba: rgba, moving: moving) { looks.append(seen) }
            }
        }
        look(moving: false)
        guard let read else { return looks }
        let page = app.windows.firstMatch, top = page.frame.origin
        func at(_ y: CGFloat) -> XCUICoordinate {
            page.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: read.shown.midX - top.x, dy: y - top.y))
        }
        let high = read.shown.minY + read.shown.height * 0.2, low = read.shown.minY + read.shown.height * 0.8
        for i in 0..<(swipes * 2) {
            let up = i < swipes
            at(up ? low : high).press(forDuration: 0.02, thenDragTo: at(up ? high : low), withVelocity: .slow, thenHoldForDuration: 0)
            for _ in 0..<3 { look(moving: true) }
            pause(1.5)
            look(moving: false)
        }
        return looks
    }

    /// The pixels of `frame` in a picture of the app, as red, green, blue and alpha bytes, at the picture's own size.
    static func rgba(in frame: CGRect, of picture: CGImage, window: CGRect) -> [UInt8] {
        guard window.width > 0 else { return [] }
        let scale = CGFloat(picture.width) / window.width
        let area = CGRect(x: (frame.minX - window.minX) * scale, y: (frame.minY - window.minY) * scale, width: frame.width * scale, height: frame.height * scale).integral
        guard let crop = picture.cropping(to: area) else { return [] }
        var pixels = [UInt8](repeating: 0, count: crop.width * crop.height * 4)
        let read = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: crop.width, height: crop.height, bitsPerComponent: 8, bytesPerRow: crop.width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
            return true
        }
        return read ? pixels : []
    }
}
#endif
