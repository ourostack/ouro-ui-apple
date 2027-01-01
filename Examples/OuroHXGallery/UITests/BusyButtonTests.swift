import OuroHX
import UIKit
import XCTest

/// A busy button's spinner stands in for its label, so it must be as easy to see. On a dark fill it once drew in the
/// system's grey and the button looked blank (#557).
@MainActor
final class BusyButtonTests: XCTestCase {
    /// Every tone in every variant, under core's 14 settings, measured from the screen's own pixels: the spinner reads
    /// at the contrast its label is held to (``OuroButtonPalette``, 5:1, or 7:1 under Increase Contrast), less what a thin
    /// mark loses at its edges. And it turns: two pictures of it differ. The glass buttons' words are held to the same,
    /// because iOS 26's glass could keep the last theme's look after a switch (#647).
    func testABusyButtonsSpinnerReadsLikeItsLabel() {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-page", "buttons", "-demo", "busy", "-open", "0", "-settings", "1"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.buttons["button.busy.solid.primary"].waitForExistence(timeout: 30), "no busy buttons")
        let frames = OuroButtonVariant.allCases.flatMap { variant in
            OuroTone.allCases.map { tone in (variant, tone, app.buttons["button.busy.\(variant.rawValue).\(tone.rawValue)"].frame) }
        }
        let words = OuroTone.allCases.map { ($0, app.buttons["button.glass.\($0.rawValue)"].frame.insetBy(dx: 12, dy: 10)) }
        let drawn = app.staticTexts.matching(identifier: "gallery.drawn")
        let first = frames[0].2
        // The bare glass just inside each glass button's leading edge, clear of its words or spinner.
        let glass = (frames.filter { $0.0 == .glass }.map { $0.2 } + OuroTone.allCases.map { app.buttons["button.glass.\($0.rawValue)"].frame })
            .map { CGRect(x: $0.minX + 5, y: $0.midY - 3, width: 4, height: 6) }
        func spinner() -> [UInt8] { Self.pixels(XCUIScreen.main.screenshot().image, in: Self.spinnerBox(first)) }
        let still = spinner()
        XCTAssertTrue((0..<5).contains { _ in spinner() != still }, "the spinner doesn't turn")
        for setting in GallerySetting.all {
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(setting.notification as CFString), nil, nil, true)
            let shows = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", setting.name), object: drawn.firstMatch)
            guard XCTWaiter().wait(for: [shows], timeout: 15) == .completed else { XCTFail("\(setting.name): never drawn"); continue }
            // Its colours fade in after the setting changes.
            Thread.sleep(forTimeInterval: 1)
            let shot = atRest(glass: glass, spinner: first, setting: setting.name)
            let picture = XCTAttachment(screenshot: shot)
            picture.name = "busy-\(setting.name)"
            picture.lifetime = .keepAlways
            add(picture)
            var ratios: [String] = []
            for (variant, tone, frame) in frames {
                let spinner = CGRect(x: frame.midX - 10, y: frame.midY - 10, width: 20, height: 20)
                let ratio = ComponentClaimTests.inkContrast(shot.image, in: spinner)
                ratios.append("\(variant).\(tone) \(String(format: "%.1f", ratio))")
                XCTAssertGreaterThanOrEqual(ratio, setting.increasedContrast ? 6.5 : 4.5, "\(setting.name): the \(variant) \(tone) button's spinner reads at \(ratio):1")
            }
            print("[ouro-hx] busy spinners, \(setting.name): \(ratios.joined(separator: ", "))")
            var labels: [String] = []
            for (tone, frame) in words {
                let ratio = ComponentClaimTests.inkContrast(shot.image, in: frame)
                labels.append("\(tone) \(String(format: "%.1f", ratio))")
                XCTAssertGreaterThanOrEqual(ratio, setting.increasedContrast ? 6.5 : 4.5, "\(setting.name): the glass \(tone) button's words read at \(ratio):1")
            }
            print("[ouro-hx] glass words, \(setting.name): \(labels.joined(separator: ", "))")
        }
    }

    /// The screen once the glass has stopped changing: the same in three pictures, each with the spinner turned since
    /// the one before. Equal pictures alone prove nothing. At its first switch to dark a CI iPad stands still for over a
    /// second, with the words already dark and the glass still light, and a fixed wait measured that picture (#896).
    /// Glass that never settles, or settles too light, is still measured.
    private func atRest(glass: [CGRect], spinner: CGRect, setting: String, timeout: TimeInterval = 15) -> XCUIScreenshot {
        let start = Date()
        var shot = XCUIScreen.main.screenshot()
        var turned = Self.pixels(shot.image, in: Self.spinnerBox(spinner))
        var still = glass.map { Self.pixels(shot.image, in: $0) }
        var turns = 0
        while turns < 3, Date().timeIntervalSince(start) < timeout {
            Thread.sleep(forTimeInterval: 0.15)
            shot = XCUIScreen.main.screenshot()
            let nowTurned = Self.pixels(shot.image, in: Self.spinnerBox(spinner))
            let now = glass.map { Self.pixels(shot.image, in: $0) }
            if !zip(still, now).allSatisfy({ Self.same($0, $1) }) {
                still = now
                turns = 0
            } else if nowTurned != turned {
                turns += 1
            }
            turned = nowTurned
        }
        let took = String(format: "%.1f", Date().timeIntervalSince(start))
        print("[ouro-hx] busy glass, \(setting): \(turns < 3 ? "never came to rest" : "at rest") after \(took) s")
        return shot
    }

    private static func spinnerBox(_ button: CGRect) -> CGRect {
        CGRect(x: button.midX - 10, y: button.midY - 10, width: 20, height: 20)
    }

    /// Two readings of the same place within 2 of 255 everywhere: less than an eye or the contrast can tell.
    private static func same(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { abs(Int($0) - Int($1)) <= 2 }
    }

    /// The bytes of `rect` (points), four to a pixel.
    private static func pixels(_ image: UIImage, in rect: CGRect) -> [UInt8] {
        let scale = image.scale
        let box = CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale).integral
        guard let crop = image.cgImage?.cropping(to: box) else { return [] }
        var bytes = [UInt8](repeating: 0, count: crop.width * crop.height * 4)
        let context = CGContext(data: &bytes, width: crop.width, height: crop.height, bitsPerComponent: 8, bytesPerRow: crop.width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
        return bytes
    }
}
