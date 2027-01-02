import OuroHX
import OuroHXTesting
import UIKit
import XCTest

final class ImmersiveControlsPageClaims: GalleryPageClaims {
    override class var page: String { "immersive" }

    @MainActor override class func voiceOver(_ app: XCUIApplication) {
        // The bars' controls are buttons named by their words, never their icons; the picture under them is one button.
        for name in names {
            XCTAssertTrue(app.buttons[name].exists, "immersive: no \(name) button")
        }
        XCTAssertTrue(app.buttons["immersive.content"].exists, "immersive: the picture is not one button")
    }

    /// The audit misreads words on Liquid Glass (see `ButtonsPageClaims.excuse`), so contrast on the bars' glass buttons
    /// is measured from the screen's pixels instead, in `afterAudit`.
    /// The audit reports them by name, with no identifier (a node inside the bar's glass container).
    @MainActor override class func excuse(_ app: XCUIApplication) -> ((XCUIAccessibilityAuditIssue) -> Bool)? {
        { issue in issue.auditType == .contrast && names.contains(issue.element?.label ?? "") }
    }

    static let names = ["Close", "Share", "Edit", "Favourite"]

    /// What that excuse could hide: each glass button's ink, scrolled into view and measured from the screen's own
    /// pixels, at 5:1 against the glass under it. The audit may leave the page scrolled away from its controls.
    @MainActor override class func afterAudit(_ app: XCUIApplication, _ run: GalleryAuditRun) {
        let window = app.windows.firstMatch
        let scroll = app.scrollViews.firstMatch
        for name in names {
            let button = app.buttons["immersive.glass.\(name.lowercased())"].firstMatch
            guard button.exists else { XCTFail("\(run.name): no glass \(name) button"); continue }
            func visible() -> Bool {
                let frame = button.frame
                return !frame.isEmpty && window.frame.intersection(scroll.frame).contains(frame) && button.isHittable
            }
            for _ in 0..<6 where !visible() {
                if button.frame.midY > scroll.frame.midY {
                    scroll.swipeUp(velocity: .slow)
                } else {
                    scroll.swipeDown(velocity: .slow)
                }
            }
            guard visible() else {
                XCTFail("\(run.name): glass \(name) is not on screen to measure, at \(button.frame) in \(scroll.frame)")
                continue
            }
            let shot = window.screenshot().image
            let ink = button.frame.offsetBy(dx: -window.frame.minX, dy: -window.frame.minY).insetBy(dx: 10, dy: 10)
            let ratio = ComponentClaimTests.inkContrast(shot, in: ink)
            XCTAssertGreaterThanOrEqual(ratio, 5, "\(run.name): glass \(button.label) reads at \(ratio):1")
        }
    }
}

extension ComponentClaimTests {
    /// At AX5 with Increase Contrast, the header can push every glass control below the window. Each control is
    /// still measured, in both appearances, whether the page starts at its top or its foot.
    func testImmersiveGlassContrastIsMeasuredAfterScrollingAtAX5() {
        for anchor in ["top", "bottom"] {
            for dark in [false, true] {
                let app = launch("immersive", size: Self.largest, extra: ["-settings", "1", "-anchor", anchor])
                let setting = GallerySetting(theme: .pearl, dark: dark, increasedContrast: true)
                CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                                     CFNotificationName(setting.notification as CFString), nil, nil, true)
                let drawn = app.staticTexts["gallery.drawn"]
                let shows = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", setting.name), object: drawn)
                guard XCTWaiter().wait(for: [shows], timeout: 15) == .completed else {
                    XCTFail("\(setting.name): never drawn")
                    continue
                }
                waitForTheScreenToHoldStill(app)
                ImmersiveControlsPageClaims.afterAudit(app, GalleryAuditRun(
                    name: "immersive AX5 \(setting.name), anchored at \(anchor)", size: Self.largest, extra: []))
            }
        }
    }
}
