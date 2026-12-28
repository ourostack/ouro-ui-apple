import OuroHX
import UIKit
import XCTest

/// Probe for #647, never merged: whether a toast's words stay readable after each theme switch.
@MainActor
final class ToastProbeTests: XCTestCase {
    func testAToastsWordsAfterEachSwitch() {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-page", "toasts", "-open", "1", "-settings", "1"]
        app.launch()
        defer { app.terminate() }
        let words = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Couldn\u{2019}t save")).firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 30), "no toast: \(app.debugDescription)")
        ToastsPageClaims.settle(app)
        let frame = words.frame
        let line = UIFont.preferredFont(forTextStyle: .subheadline).lineHeight
        let drawn = app.staticTexts.matching(identifier: "gallery.drawn")
        for round in 1...3 {
            for setting in GallerySetting.all {
                CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(setting.notification as CFString), nil, nil, true)
                let shows = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", setting.name), object: drawn.firstMatch)
                guard XCTWaiter().wait(for: [shows], timeout: 15) == .completed else { XCTFail("\(setting.name): never drawn"); continue }
                Thread.sleep(forTimeInterval: 1.5)
                let shot = XCUIScreen.main.screenshot()
                let ratio = ComponentClaimTests.lineInkContrast(shot.image, in: frame, lineHeight: line)
                print("[toast] round \(round) \(setting.name) \(String(format: "%.2f", ratio)) frame \(frame)")
                if ratio < 4.5 {
                    XCTFail("round \(round) \(setting.name): the toast's words read at \(ratio):1")
                    let picture = XCTAttachment(screenshot: shot)
                    picture.name = "toast-\(round)-\(setting.name)"
                    picture.lifetime = .keepAlways
                    add(picture)
                }
            }
        }
    }
}
