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
        func spinner() -> Data? {
            let shot = XCUIScreen.main.screenshot().image
            let box = CGRect(x: (first.midX - 10) * shot.scale, y: (first.midY - 10) * shot.scale, width: 20 * shot.scale, height: 20 * shot.scale)
            return shot.cgImage?.cropping(to: box).flatMap { UIImage(cgImage: $0).pngData() }
        }
        let still = spinner()
        XCTAssertTrue((0..<5).contains { _ in spinner() != still }, "the spinner doesn't turn")
        for setting in GallerySetting.all {
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(setting.notification as CFString), nil, nil, true)
            let shows = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", setting.name), object: drawn.firstMatch)
            guard XCTWaiter().wait(for: [shows], timeout: 15) == .completed else { XCTFail("\(setting.name): never drawn"); continue }
            // Its colours fade in after the setting changes.
            Thread.sleep(forTimeInterval: 1)
            let shot = XCUIScreen.main.screenshot()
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
}
