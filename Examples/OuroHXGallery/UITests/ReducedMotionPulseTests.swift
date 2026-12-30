import OuroHX
import UIKit
import XCTest

/// Under Reduce Motion, what is still under way fades in and out in place, so a slow save never looks frozen
/// (ourostack/ouro-ui#7502). Read from the screen's own pixels.
@MainActor
final class ReducedMotionPulseTests: XCTestCase {
    /// A pulse goes from full strength to 40% and back every 1.6 seconds. This watches it for up to 20.
    private func watch(until done: () -> Bool, _ look: (UIImage) -> Void) {
        let end = Date(timeIntervalSinceNow: 20)
        repeat { look(XCUIScreen.main.screenshot().image) } while !done() && Date() < end
    }

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments + ["-theme", "pearl", "-scheme", "light", "-reduceMotion", "1"]
        app.launch()
        return app
    }

    func testABusyButtonsRingPulsesInPlaceUnderReduceMotion() {
        let app = launch(["-page", "buttons", "-demo", "busy", "-open", "0"])
        defer { app.terminate() }
        let button = app.buttons["button.busy.solid.primary"]
        XCTAssertTrue(button.waitForExistence(timeout: 30), "no busy buttons")
        let middle = CGPoint(x: button.frame.midX, y: button.frame.midY)
        var strengths: [Double] = []
        watch(until: { strengths.min()! < 0.7 * strengths.max()! }) { image in
            // The arc is the ring's lower right quarter, and the upper left holds only the faint ring behind it.
            let arc = ComponentClaimTests.inkContrast(image, in: CGRect(x: middle.x, y: middle.y, width: 10, height: 10))
            let ring = ComponentClaimTests.inkContrast(image, in: CGRect(x: middle.x - 10, y: middle.y - 10, width: 10, height: 10))
            XCTAssertGreaterThan(arc, ring, "the arc has turned")
            strengths.append(arc)
        }
        XCTAssertLessThan(strengths.min()!, 0.7 * strengths.max()!, "the ring stands still: its arc reads at \(strengths)")
    }

    func testAnUnknownProgressBarPulsesInPlaceUnderReduceMotion() {
        let app = launch(["-page", "loading", "-anchor", "bottom"])
        defer { app.terminate() }
        let bar = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Preparing your cookbook' AND value != nil")).firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 30), "no progress bar")
        // The bar is the last 8 points of its element, under its words, with the page below it.
        let frame = bar.frame
        var strengths: [Double] = []
        /// How far a point of the bar stands out from the page just under it.
        func strength(_ image: UIImage, at part: Double) -> Double {
            ComponentClaimTests.inkContrast(image, in: CGRect(x: frame.minX + frame.width * part - 2, y: frame.maxY - 6, width: 4, height: 12))
        }
        watch(until: { strengths.min()! < 0.7 * strengths.max()! }) { image in
            let start = strength(image, at: 0.2), end = strength(image, at: 0.8)
            XCTAssertEqual(start, end, accuracy: 0.05, "part of the bar is filled, so something slides")
            strengths.append(start)
        }
        XCTAssertLessThan(strengths.min()!, 0.7 * strengths.max()!, "the bar stands still: it reads at \(strengths)")
    }
}
