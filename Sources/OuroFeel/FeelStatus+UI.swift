#if canImport(XCTest) && os(iOS)
import CoreGraphics
public import Foundation
public import OuroFeelCore
import UIKit
public import XCTest

extension OuroFeel {
    /// The clock stays readable (motion and chrome never surprise): the clock and battery stand out from what the app
    /// paints behind them, at rest and while a finger drags the list named by identifier or label, or the biggest list on
    /// screen (with none, at rest only). It pulls the list past its top and holds it there, then drags `swipes` times up
    /// and `swipes` times back, taking pictures all the while: past an end the page behind the rows shows, and iOS can
    /// recolour the clock for that alone (Poopalz's cream page behind its brown side, 2026-12-24). In a sheet it only drags
    /// up, because a drag down there closes the sheet (Anyhoo's Contents, 2026-12-26).
    public func clockStaysReadable(scrolling list: String? = nil, swipes: Int = 3) -> FeelResult {
        let looks = statusLooks(scrolling: list, swipes: swipes)
        var result = FeelStatus.check(looks, scrolled: list != nil || readList(nil) != nil)
        result.environment = environment
        return result
    }

    func statusLooks(scrolling list: String?, swipes: Int) -> [FeelStatusLook] {
        // Not the signal bars: iOS draws those faint with no signal, which a simulator never has.
        let window = windowFrame, area = clockArea(window: window, onScreen: true)
        let parts = area.parts.filter { !$0.name.isEmpty && $0.name != "Cellular" }
        // iOS draws the iPhone Duo's battery as a ring around the Wi-Fi symbol, and names only the symbol.
        let hasBattery = parts.contains { $0.name.localizedCaseInsensitiveContains("battery") }
        let ring = hasBattery ? nil : parts.first { $0.name.hasSuffix(".combined") }.map(\.frame)
        let read = readList(list)
        guard !parts.isEmpty, list == nil || read != nil else { return [] }
        let watch = StatusWatch(feel: self, parts: parts, ring: ring, window: window)
        watch.look(moving: false)
        guard let read else { return watch.looks }
        let page = app.windows.firstMatch, top = page.frame.origin
        func at(_ share: CGFloat) -> XCUICoordinate {
            page.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: read.shown.midX - top.x, dy: read.shown.minY + read.shown.height * share - top.y))
        }
        let drags = Array(repeating: true, count: swipes), inSheet = FeelLayers.titles(app.debugDescription)?.count ?? 0 > 1
        for up in inSheet ? drags : [false] + drags + drags.map({ !$0 }) {
            watch.during { at(up ? 0.8 : 0.2).press(forDuration: 0.02, thenDragTo: at(up ? 0.2 : 0.8), withVelocity: .slow, thenHoldForDuration: 1) }
            pause(1.5)
            watch.look(moving: false)
        }
        return watch.looks
    }

    /// Takes pictures of the clock and battery, also while XCUITest is busy with a gesture: it turns the main run loop as
    /// it waits, so a timer there still fires.
    @MainActor private final class StatusWatch {
        let feel: OuroFeel, parts: [(name: String, frame: CGRect)], ring: CGRect?, window: CGRect, frame: CGRect, start = Date()
        var looks: [FeelStatusLook] = [], looking = false
        /// What the last picture at rest found out, so that one during a gesture needn't (#799).
        var openDuo = false, lost = false
        /// Works out which way up an open Duo's picture is once.
        let camera: () -> UIImage

        init(feel: OuroFeel, parts: [(name: String, frame: CGRect)], ring: CGRect?, window: CGRect) {
            (self.feel, self.parts, self.ring, self.window, frame) = (feel, parts, ring, window, feel.appFrame() ?? .zero)
            camera = feel.camera(open: true, readings: 1)
        }

        func look(moving: Bool) {
            // Taking a picture turns the run loop too.
            guard !looking else { return }
            looking = true
            defer { looking = false }
            // The picture that couldn't be taken at rest has been reported.
            if moving, lost { return }
            let t = Date().timeIntervalSince(start)
            let picture = moving && openDuo ? OuroFeel.upright(camera()) : feel.picture(frame: frame) {
                self.openDuo = true
                return OuroFeel.upright(self.camera())
            }
            if !moving { lost = picture == nil }
            guard let picture else { return }
            for part in parts {
                let rgba = OuroFeel.rgba(in: part.frame, of: picture, window: window)
                if let seen = FeelStatusLook(t: t, part: "\"\(part.name)\"", rgba: rgba, moving: moving) { looks.append(seen) }
            }
            if let ring {
                let reach = FeelStatusLook.ringReach
                let square = CGRect(x: ring.midX, y: ring.midY, width: 0, height: 0).insetBy(dx: -reach, dy: -reach)
                let (rgba, width) = OuroFeel.pixels(in: square, of: picture, window: window)
                if let seen = FeelStatusLook(t: t, part: "battery", rgba: FeelStatusLook.ring(in: rgba, width: width), moving: moving) { looks.append(seen) }
            }
        }

        /// XCUITest waits up to 60 s for the app to settle before a gesture and again after it. When a wait runs out, it
        /// cuts off a read of the app made inside it and fails the test (#568), so a picture here asks the app nothing. (On
        /// an open Duo that holds once the picture at rest has found the inner screen: `camera`.)
        func during(_ gesture: () -> Void) {
            let timer = Timer(timeInterval: 0.1, repeats: true) { _ in
                MainActor.assumeIsolated { self.look(moving: true) }
            }
            RunLoop.main.add(timer, forMode: .common)
            gesture()
            timer.invalidate()
        }
    }

    /// The pixels of `frame` in a picture of the app, as red, green, blue and alpha bytes, at the picture's own size.
    nonisolated static func rgba(in frame: CGRect, of picture: CGImage, window: CGRect) -> [UInt8] {
        pixels(in: frame, of: picture, window: window).rgba
    }

    /// The same, with how many pixels wide it is.
    nonisolated static func pixels(in frame: CGRect, of picture: CGImage, window: CGRect) -> (rgba: [UInt8], width: Int) {
        guard window.width > 0 else { return ([], 0) }
        let scale = CGFloat(picture.width) / window.width
        let area = CGRect(x: (frame.minX - window.minX) * scale, y: (frame.minY - window.minY) * scale, width: frame.width * scale, height: frame.height * scale).integral
        guard let crop = picture.cropping(to: area) else { return ([], 0) }
        var pixels = [UInt8](repeating: 0, count: crop.width * crop.height * 4)
        let read = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: crop.width, height: crop.height, bitsPerComponent: 8, bytesPerRow: crop.width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
            return true
        }
        return read ? (pixels, crop.width) : ([], 0)
    }
}
#endif
