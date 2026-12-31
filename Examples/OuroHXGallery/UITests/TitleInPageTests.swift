import UIKit
import XCTest

/// A page's own heading is its title at rest, and the bar shows the title once that heading has scrolled under it
/// (`ouroTitleInPage`), on ``TitleInPageScene``. On an iPad on its side the column is narrower than the window, so the
/// title's place shows there (#769).
@MainActor
final class TitleInPageTests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        XCUIDevice.shared.orientation = .portrait
    }

    func testAPageHeadersTitleMovesIntoTheBarAsItScrolls() throws {
        try walk(launch())
    }

    func testAHeadingOfYourOwnMovesIntoTheBarAsItScrolls() throws {
        try walk(launch(["-ownHeading", "1"]))
    }

    /// An app turns it off when the window changes shape. The bar then has the title at rest, and turning it back on
    /// over a scrolled page leaves the title in the bar.
    func testItTurnsOffAndOnWhileThePageIsOpen() {
        let app = launch()
        app.buttons["Title in bar"].tap()
        expect(barTitle(app), exists: true, "turned off, the bar has no title")
        XCTAssertFalse(app.scrollViews.staticTexts["Recipes"].exists, "turned off, the page still draws its heading")
        app.swipeUp()
        app.buttons["Title in page"].tap()
        expect(barTitle(app), exists: true, "turned on over a scrolled page, no title shows")
        app.swipeDown(velocity: .fast)
        app.swipeDown(velocity: .fast)
        expect(barTitle(app), exists: false, "back at the top, the bar repeats the page's title")
        XCTAssertTrue(heading(app).isHittable, "back at the top, the heading isn't on screen")
    }

    /// A heading that scrolled away while this was off reports no change when it comes on, and the bar must still have
    /// the title.
    func testItTurnsOnOverAHeadingThatScrolledAwayWhileItWasOff() {
        let app = launch(["-keepsHeading", "1"])
        app.buttons["Title in bar"].tap()
        expect(barTitle(app), exists: true, "turned off, the bar has no title")
        app.swipeUp()
        app.buttons["Title in page"].tap()
        XCTAssertTrue(app.buttons["Title in bar"].waitForExistence(timeout: 10), app.debugDescription)
        // Long enough for the bar to drop a title it shouldn't.
        XCTAssertFalse(barTitle(app).waitForNonExistence(timeout: 3), "turned on over a scrolled page, no title shows")
    }

    /// A `List` drops the heading's row once it has scrolled away.
    func testInAListTheBarTakesTheTitleOverAsItScrolls() {
        let app = launch(["-inList", "1"])
        expect(barTitle(app), exists: false, "at rest, the bar repeats the page's title")
        app.swipeUp()
        app.swipeUp()
        expect(barTitle(app), exists: true, "scrolled, the bar has no title")
        backToTheTop(app)
        expect(barTitle(app), exists: false, "back at the top, the bar repeats the page's title")
    }

    /// Turned on over a scrolled `List`, the heading's row isn't built, so it says nothing about where it is.
    func testItTurnsOnOverAListWhoseHeadingWasNeverBuilt() {
        let app = launch(["-inList", "1"])
        app.buttons["Title in bar"].tap()
        expect(barTitle(app), exists: true, "turned off, the bar has no title")
        app.swipeUp()
        app.swipeUp()
        app.buttons["Title in page"].tap()
        XCTAssertTrue(app.buttons["Title in bar"].waitForExistence(timeout: 10), app.debugDescription)
        // Long enough for the bar to drop a title it shouldn't.
        XCTAssertFalse(barTitle(app).waitForNonExistence(timeout: 3), "turned on over a scrolled list, no title shows")
        backToTheTop(app)
        expect(barTitle(app), exists: false, "back at the top, the bar repeats the page's title")
        // Not `isHittable`: a `List` gives the heading its whole row's frame, whose middle is empty, and that is where it asks.
        let shown = heading(app).frame
        XCTAssertGreaterThanOrEqual(shown.minY, app.navigationBars.firstMatch.frame.maxY - 1, "back at the top, the heading is under the bar")
        XCTAssertTrue(app.windows.firstMatch.frame.contains(shown), "back at the top, the heading (\(shown)) isn't on screen")
    }

    /// A sheet's own header is not the page's title, though the sheet inherits the page's environment.
    func testASheetsHeaderLeavesTheTitleAlone() {
        let app = launch()
        app.swipeUp()
        expect(barTitle(app), exists: true, "scrolled, the bar has no title")
        app.swipeDown(velocity: .fast)
        app.swipeDown(velocity: .fast)
        expect(barTitle(app), exists: false, "back at the top, the bar repeats the page's title")
        app.buttons["About recipes"].tap()
        XCTAssertTrue(app.staticTexts["About recipes"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForNonExistence(timeout: 10), app.debugDescription)
        expect(barTitle(app), exists: false, "a sheet's header put the page's title in the bar")
    }

    private func walk(_ app: XCUIApplication) throws {
        let heading = heading(app), first = app.buttons["title.first"]
        XCTAssertEqual(heading.frame.minX, first.frame.minX, accuracy: 1, "the title doesn't start where the page does")
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCTAssertGreaterThan(heading.frame.minX, 100, "the column fills the window, so its place proves nothing")
        }
        XCTAssertTrue(try traits(of: heading).contains(.header), "VoiceOver doesn't read the title as a heading")
        expect(barTitle(app), exists: false, "at rest, the bar repeats the page's title")
        shoot(app, "rest")

        app.swipeUp()
        expect(barTitle(app), exists: true, "scrolled, the bar has no title")
        XCTAssertLessThanOrEqual(heading.frame.maxY, app.navigationBars.firstMatch.frame.maxY + 1, "the bar shows the title while the page still does")
        shoot(app, "scrolled")

        app.swipeDown(velocity: .fast)
        app.swipeDown(velocity: .fast)
        expect(barTitle(app), exists: false, "back at the top, the bar repeats the page's title")

        // Opened from a bar that shows no title, the next page's back button is still named by it.
        first.tap()
        let back = app.navigationBars.buttons["BackButton"]
        XCTAssertTrue(back.waitForExistence(timeout: 10), "the opened page has no back button: \(app.debugDescription)")
        XCTAssertEqual(back.label, "Recipes")
        back.tap()
        XCTAssertTrue(heading.waitForExistence(timeout: 10), app.debugDescription)
        expect(barTitle(app), exists: false, "back on the page, the bar repeats its title")
    }

    private func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-titleInPage", "1"] + arguments
        app.launch()
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
        XCTAssertTrue(heading(app).waitForExistence(timeout: 30), app.debugDescription)
        if UIDevice.current.userInterfaceIdiom == .pad {
            let turned = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in app.frame.width > app.frame.height }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [turned], timeout: 10), .completed, "the iPad didn't turn on its side")
        }
        return app
    }

    private func backToTheTop(_ app: XCUIApplication) {
        for _ in 0..<3 { app.swipeDown(velocity: .fast) }
    }

    /// The page's own, in its `ScrollView` or its `List`.
    private func heading(_ app: XCUIApplication) -> XCUIElement {
        let page = app.launchArguments.contains("-inList") ? app.collectionViews : app.scrollViews
        return page.staticTexts["Recipes"].firstMatch
    }

    private func barTitle(_ app: XCUIApplication) -> XCUIElement { app.navigationBars.staticTexts["Recipes"].firstMatch }

    private func expect(_ element: XCUIElement, exists: Bool, _ message: String, line: UInt = #line) {
        let came = exists ? element.waitForExistence(timeout: 10) : element.waitForNonExistence(timeout: 10)
        XCTAssertTrue(came, message, line: line)
    }

    /// The traits VoiceOver reads, which a snapshot keeps and XCUIElement has no property for (as in `SameTreeTests`).
    private func traits(of element: XCUIElement) throws -> UIAccessibilityTraits {
        let snapshot = try XCTUnwrap(try element.snapshot() as? NSObject)
        return UIAccessibilityTraits(rawValue: try XCTUnwrap(snapshot.value(forKey: "traits") as? NSNumber).uint64Value)
    }

    private func shoot(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "title-in-page-\(name)"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
