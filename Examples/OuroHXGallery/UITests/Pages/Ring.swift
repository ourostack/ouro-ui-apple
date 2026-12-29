import XCTest

final class RingPageClaims: GalleryPageClaims {
    override class var page: String { "ring" }

    @MainActor override class func voiceOver(_ app: XCUIApplication) {
        let ring = app.descendants(matching: .any)["ring.size"]
        XCTAssertTrue(ring.exists, "ring: the adjustable choice is missing")
        XCTAssertEqual(ring.label, "Size")
        XCTAssertEqual(ring.value as? String, "Small")
    }
}

@MainActor
final class RingInteractionTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch() -> (XCUIApplication, XCUIElement) {
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-page", "ring", "-scheme", "light", "-ring-probe"]
        app.launch()
        let ring = app.descendants(matching: .any)["ring.size"]
        XCTAssertTrue(ring.waitForExistence(timeout: 30))
        return (app, ring)
    }

    private func waitForValue(_ value: String, on ring: XCUIElement) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: ring)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed, "ring did not choose \(value)")
    }

    func testTapAndDragChooseAValue() {
        let (app, ring) = launch()
        defer { app.terminate() }
        // The bottom stop is opposite the initial top choice.
        let origin = ring.coordinate(withNormalizedOffset: .zero)
        let bottom = origin.withOffset(CGVector(dx: ring.frame.width / 2, dy: 245))
        bottom.tap()
        waitForValue("Large", on: ring)
        // Turn the bottom stop to the right, holding before lifting so it does not coast.
        let right = origin.withOffset(CGVector(dx: ring.frame.width / 2 + 98, dy: 147))
        bottom.press(forDuration: 0.1, thenDragTo: right, withVelocity: .slow, thenHoldForDuration: 0.3)
        waitForValue("Extra large", on: ring)
        // The first numbered choice below the ring can be tapped as well.
        origin.withOffset(CGVector(dx: 20, dy: 300)).tap()
        waitForValue("Small", on: ring)
    }

    #if os(iOS)
    func testAccessibilityIncrementChoosesAValue() {
        let (app, ring) = launch()
        defer { app.terminate() }
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName("bot.ouro.hx.gallery.ring.increment" as CFString),
                                             nil, nil, true)
        waitForValue("Medium", on: ring)
    }
    #endif

}
