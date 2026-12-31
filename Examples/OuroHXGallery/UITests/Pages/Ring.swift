import XCTest

final class RingPageClaims: GalleryPageClaims {
    override class var page: String { "ring" }

    @MainActor override class func voiceOver(_ app: XCUIApplication) {
        let ring = app.descendants(matching: .any)["ring.size"]
        XCTAssertTrue(ring.exists, "ring: the adjustable choice is missing")
        XCTAssertEqual(ring.label, "Size")
        XCTAssertEqual(ring.value as? String, "Small")
    }

    private static let marks: Set<String> = ["Small", "Medium", "Large", "Extra large", "Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]

    /// The marks share one circle, so they stop growing at the largest ordinary text size, which the audit reads as
    /// "partially unsupported" (docs/decisions/2026-12-29-ring.md). VoiceOver reads the ring as one control, never its marks.
    @MainActor override class func excuse(_ app: XCUIApplication) -> ((XCUIAccessibilityAuditIssue) -> Bool)? {
        { issue in
            issue.auditType == .dynamicType && issue.compactDescription.contains("partially") && marks.contains(issue.element?.label ?? "")
        }
    }

    /// What that excuse could hide. The chosen name above each ring grows all the way: at the largest size a line of it is
    /// over 55 points tall, and a one-line mark is 44. The marks grow to the largest ordinary size: "Medium" is 87 points
    /// wide at the default size and 107 there (run 52580153436), and about 102 one size short of it.
    @MainActor override class func afterAudit(_ app: XCUIApplication, _ run: GalleryAuditRun) {
        guard run.size == ComponentClaimTests.largest else { return }
        for name in ["Small", "Wednesday"] {
            let heights = app.staticTexts.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex.map(\.frame.height)
            XCTAssertGreaterThan(heights.max() ?? 0, 55, "\(run.name): the chosen name \(name) doesn't grow to the largest text size, \(heights)")
        }
        let mark = app.staticTexts.matching(NSPredicate(format: "label == 'Medium'")).allElementsBoundByIndex.map(\.frame.width)
        XCTAssertGreaterThan(mark.max() ?? 0, 104.5, "\(run.name): the marks stop growing before the largest ordinary text size, \(mark)")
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
