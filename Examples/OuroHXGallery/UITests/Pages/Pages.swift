import OuroHXTesting
import XCTest

final class PagesPageClaims: GalleryPageClaims {
    override class var page: String { "page" }

    /// With the theme's bar and with a colour of the page's own.
    override class var auditVariants: [(suffix: String, extra: [String])] { [("", []), (" own colour", ["-pageFill", "6b3f1d"])] }

    @MainActor override class func voiceOver(_ app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["Visits"].exists, "page: its title isn't read")
        XCTAssertTrue(app.buttons["Visit 10"].exists, "page: a row that can be pressed isn't a button")
        XCTAssertTrue(app.buttons["Close"].exists, "page: no Close")
    }

    /// Keeps a picture of the page as it was audited, in the run's result bundle.
    @MainActor override class func afterAudit(_ app: XCUIApplication, _ run: GalleryAuditRun) {
        XCTContext.runActivity(named: "\(run.name) picture") { activity in
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.name = run.name
            picture.lifetime = .keepAlways
            activity.add(picture)
        }
    }
}

extension ComponentClaimTests {
    /// A pull asks for what's new once, and somebody at the top sees it.
    func testPullingAPageDownRefreshesItOnce() {
        let app = launch("page")
        XCTAssertTrue(visit(20, in: app).exists, "the page didn't open")
        let from = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 400)), withVelocity: .default, thenHoldForDuration: 0.3)
        expectOneRefresh(app, after: "a pull")
    }

    /// Command-R does too, though an iPhone's bar has no button.
    func testCommandRRefreshesAPageOnce() {
        let app = launchForKeys("page")
        app.buttons["Open a page"].tap()
        XCTAssertTrue(visit(20, in: app).waitForExistence(timeout: 5), "the page didn't open")
        XCTAssertFalse(app.buttons["Refresh"].exists, "a screen reader finds a button that nobody sees")
        app.typeKey("r", modifierFlags: .command)
        expectOneRefresh(app, after: "Command-R")
    }

    /// The clock is black or white like the words on the bar, whatever the colour scheme is.
    func testTheClockReadsOnAPagesOwnColour() {
        for (fill, scheme, isWhite) in [("6b3f1d", "light", true), ("ffd60a", "dark", false)] {
            let app = launch("page", scheme: scheme, extra: ["-pageFill", fill])
            // Left of the camera, where the clock is.
            let pixels = BusyButtonTests.pixels(app.screenshot().image, in: CGRect(x: 0, y: 0, width: app.frame.width / 3, height: app.navigationBars.firstMatch.frame.minY))
            let greys = stride(from: 0, to: pixels.count, by: 4).filter { at in
                let rgb = pixels[at..<at + 3]
                return isWhite ? rgb.allSatisfy { $0 > 230 } : rgb.allSatisfy { $0 < 25 }
            }
            XCTAssertGreaterThan(greys.count, 50, "page: the clock on #\(fill) in \(scheme) isn't \(isWhite ? "white" : "black")")
        }
    }

    /// Rows that come in over somebody reading further down leave what they read where it was.
    func testRowsAddedAboveAReaderMoveNothing() {
        let app = launch("page")
        let row = app.buttons["Visit 10"]
        for _ in 0..<6 where !(row.isHittable && row.frame.midY < app.frame.height * 0.7) {
            let from = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -200)), withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        waitForTheScreenToHoldStill(app)
        let before = row.frame
        XCTAssertTrue(row.isHittable, "the row never came into view: \(before)")
        row.tap()
        XCTAssertTrue(visit(22, in: app).waitForExistence(timeout: 5), "no rows came in")
        waitForTheScreenToHoldStill(app)
        XCTAssertEqual(row.frame.minY, before.minY, accuracy: 1, "two rows came in above, and the one being read moved")
    }

    /// A row nobody can press is one element, and its label can go on with its description.
    private func visit(_ number: Int, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "Visit \(number)", "Visit \(number), ")).firstMatch
    }

    /// Each refresh brings two visits.
    private func expectOneRefresh(_ app: XCUIApplication, after what: String) {
        let newest = visit(22, in: app)
        XCTAssertTrue(newest.waitForExistence(timeout: 10), "\(what) didn't refresh the page")
        XCTAssertFalse(visit(24, in: app).waitForExistence(timeout: 3), "\(what) refreshed the page more than once")
        XCTAssertTrue(newest.isHittable, "somebody at the top doesn't see what's new after \(what)")
    }
}
