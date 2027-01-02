import OuroHXTesting
import XCTest

final class PagesPageClaims: GalleryPageClaims {
    override class var page: String { "page" }

    /// With the theme's bar, with a colour of the page's own, with a footer, and with no bar.
    override class var auditVariants: [(suffix: String, extra: [String])] {
        [("", []), (" own colour", ["-pageFill", "6b3f1d"]), (" footer", ["-pageKind", "footer"]), (" no bar", ["-pageKind", "noBar"])]
    }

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

    /// A page's button stays above the home bar while the rest scrolls, and sits on the keyboard while somebody types.
    func testAPagesFooterStaysAtTheBottomAndOnTheKeyboard() {
        let app = launch("page", extra: ["-pageKind", "footer"])
        let order = app.buttons["Order"], words = app.staticTexts["You pay when it comes"]
        let at = order.frame
        XCTAssertTrue(order.isHittable, "the button isn't in view")
        XCTAssertGreaterThan(at.width, min(app.frame.width, 560) - 60, "the button isn't as wide as the page: \(at)")
        XCTAssertLessThanOrEqual(words.frame.maxY, app.frame.height - 20, "the home bar covers the line under the button")
        XCTAssertGreaterThan(words.frame.maxY, app.frame.height - 80, "the footer isn't at the bottom: \(words.frame)")
        drag(app, by: -500)
        XCTAssertEqual(order.frame.minY, at.minY, accuracy: 1, "it moved as the page scrolled")
        let note = app.textFields["Note"]
        XCTAssertLessThanOrEqual(note.frame.maxY, order.frame.minY, "the last field stays behind the button")

        note.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "no keyboard")
        waitForTheScreenToHoldStill(app)
        keep(app, "a footer on the keyboard")
        XCTAssertLessThanOrEqual(words.frame.maxY, keyboard.frame.minY, "the keyboard covers the footer")
        XCTAssertLessThan(order.frame.minY, at.minY - 100, "the button didn't come up with the keyboard")
        XCTAssertTrue(note.isHittable && note.frame.maxY <= order.frame.minY, "the field being typed in is at \(note.frame), the button at \(order.frame)")
        order.tap()
        XCTAssertTrue(app.buttons["Open a page"].waitForExistence(timeout: 5), "the button on the keyboard doesn't work")
    }

    /// With too little room for both, the button comes after everything else, and what is typed in stays in view.
    func testAPagesFooterScrollsWhenThereIsTooLittleRoom() {
        let app = launch("page", size: Self.largest, extra: ["-pageKind", "footer"])
        let order = app.buttons["Order"], keyboard = app.keyboards.firstMatch
        for turned in [false, true] {
            if turned {
                XCUIDevice.shared.orientation = .landscapeLeft
                XCTAssertTrue(Self.waitUntil(10) { app.frame.width > app.frame.height }, "the phone never turned")
            }
            let name = app.textFields["Name"], way = turned ? "on its side" : "upright"
            for _ in 0..<12 where !name.isHittable { drag(app, by: app.frame.height * 0.3) }
            name.tap()
            XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "\(way): no keyboard")
            name.typeText("Maya")
            waitForTheScreenToHoldStill(app)
            keep(app, "a footer that scrolls, \(way)")
            XCTAssertLessThan(name.frame.midY, keyboard.frame.minY, "\(way): the keyboard covers the field")
            XCTAssertGreaterThan(name.frame.midY, 0, "\(way): the field went out of view: \(name.frame)")
            XCTAssertFalse(order.isHittable, "\(way): the button takes the room the field needs")
            for _ in 0..<30 where !(order.isHittable && order.frame.maxY <= keyboard.frame.minY) { drag(app, by: -app.frame.height * 0.15, from: 0.3) }
            XCTAssertTrue(order.isHittable, "\(way): nobody can scroll to the button: \(order.frame)")
        }
    }

    /// With no bar the page starts under the clock, and nothing of it shows behind the clock when it scrolls.
    func testAPageWithNoBarKeepsTheClockClear() {
        let app = launch("page", size: Self.largest, extra: ["-pageKind", "noBar"])
        XCTAssertFalse(app.navigationBars.firstMatch.exists, "it has a bar")
        XCTAssertFalse(app.staticTexts["Reminders"].exists, "its title shows")
        let heading = app.staticTexts["One last thing"], top = heading.frame.minY
        XCTAssertGreaterThan(top, 40, "its heading is behind the clock")
        // Between the clock and the camera, where the phone draws nothing of its own.
        let middle = CGRect(x: app.frame.width * 0.3, y: 0, width: app.frame.width * 0.05, height: 20)
        let before = BusyButtonTests.pixels(app.screenshot().image, in: middle)
        drag(app, by: -app.frame.height * 0.3)
        keep(app, "no bar, scrolled")
        XCTAssertLessThan(heading.frame.minY, top - 50, "the page didn't scroll")
        XCTAssertEqual(before, BusyButtonTests.pixels(app.screenshot().image, in: middle), "the page shows behind the clock")
    }

    private func drag(_ app: XCUIApplication, by y: CGFloat, from start: CGFloat? = nil) {
        let from = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: start ?? (y < 0 ? 0.7 : 0.3)))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: y)), withVelocity: .default, thenHoldForDuration: 0.3)
        waitForTheScreenToHoldStill(app, timeout: 3)
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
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
