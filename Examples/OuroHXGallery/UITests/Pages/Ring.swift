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
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed, "the ring says \(String(describing: ring.value)), not \(value)")
    }

    func testTapAndDragChooseAValue() {
        let (app, ring) = launch()
        defer { app.terminate() }
        // The ring is a square at the bottom of the control, 280 points across, or as wide as the screen gives it.
        let side = min(ring.frame.width, 280)
        func spot(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            ring.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: ring.frame.width / 2 + x, dy: ring.frame.height - side / 2 + y))
        }
        // Large is opposite Small, at the bottom.
        spot(0, 90).tap()
        waitForValue("Large", on: ring)
        // A quarter turn, from the bottom to the right, held before lifting so it doesn't coast.
        spot(0, 90).press(forDuration: 0.1, thenDragTo: spot(90, 0), withVelocity: .slow, thenHoldForDuration: 0.3)
        waitForValue("Extra large", on: ring)
        // Small is one on from Extra large, so it's at the right now.
        spot(90, 0).tap()
        waitForValue("Small", on: ring)
        // The middle turns nothing: just under the centre, a ring that listened there would choose Large. The value is read a
        // second later, when a turn would be over.
        sleep(1)
        spot(0, 10).tap()
        sleep(1)
        XCTAssertEqual(ring.value as? String, "Small", "a tap in the middle turned the ring")
    }

    #if os(iOS)
    func testVoiceOversSwipesChooseTheNextAndThePreviousValue() {
        let (app, ring) = launch()
        defer { app.terminate() }
        for (swipe, value) in [("increment", "Medium"), ("decrement", "Small"), ("decrement", "Extra large"), ("increment", "Small")] {
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                                 CFNotificationName("bot.ouro.hx.gallery.ring.\(swipe)" as CFString), nil, nil, true)
            waitForValue(value, on: ring)
        }
    }
    #endif
}
