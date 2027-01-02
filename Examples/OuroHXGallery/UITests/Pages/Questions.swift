import OuroHXTesting
import XCTest

final class QuestionsPageClaims: GalleryPageClaims {
    override class var page: String { "question" }

    /// Asking, and while what was confirmed runs.
    override class var auditVariants: [(suffix: String, extra: [String])] { [("", []), (" busy", ["-busy", "1"])] }

    @MainActor override class func voiceOver(_ app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["Delete Lemon orzo?"].exists, "question: its title isn't read")
        XCTAssertTrue(app.staticTexts["This can't be undone."].exists, "question: its description isn't read")
        XCTAssertTrue(app.buttons["Cancel"].exists, "question: no Cancel")
        XCTAssertTrue(app.buttons["Delete"].exists, "question: the confirm button is not named for its action")
        XCTAssertFalse(app.buttons["Lemon orzo"].exists, "question: the page behind it is read")
    }

    /// Both buttons are there to press at every size, and a picture of each is kept in the run's result bundle.
    @MainActor override class func afterAudit(_ app: XCUIApplication, _ run: GalleryAuditRun) {
        XCTContext.runActivity(named: "\(run.name) picture") { activity in
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.name = run.name
            picture.lifetime = .keepAlways
            activity.add(picture)
        }
        for name in ["Cancel", "Delete"] {
            let button = app.buttons[name]
            for _ in 0..<4 where !button.isHittable { app.swipeUp() }
            XCTAssertTrue(button.isHittable, "\(run.name): \(name) can't be reached")
        }
    }
}

extension ComponentClaimTests {
    /// No leaves the recipe. Yes stays open and busy until the recipe has gone, and a second yes changes nothing.
    func testAQuestionOverAnAppsScreenIsAnsweredByTouch() {
        let app = launch("question")
        let delete = app.buttons["Delete"], orzo = app.buttons["Lemon orzo"]
        app.buttons["Cancel"].tap()
        XCTAssertTrue(delete.waitForNonExistence(timeout: 5), "Cancel didn't close it")
        XCTAssertTrue(orzo.exists, "Cancel deleted the recipe")
        orzo.tap()
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "it didn't open again")
        waitForTheScreenToHoldStill(app)
        let width = delete.frame.width
        delete.tap()
        XCTAssertEqual(delete.value as? String, "Delete, in progress")
        XCTAssertEqual(delete.frame.width, width, accuracy: 0.5, "the button's width changed as it got busy")
        delete.tap()
        XCTAssertTrue(delete.waitForNonExistence(timeout: 15), "it never went")
        XCTAssertFalse(orzo.exists, "the recipe is still there")
        XCTAssertTrue(app.buttons["Miso squash"].exists, "a second yes deleted the next recipe")
    }

    func testEscapeAnswersNoToAQuestionOverAnAppsScreen() {
        let app = launchForKeys("question")
        app.buttons["Open the recipes"].tap()
        let plum = app.buttons["Plum cake"]
        XCTAssertTrue(plum.waitForExistence(timeout: 5), "the page didn't open")
        plum.tap()
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 5), "it didn't open")
        XCTAssertTrue(Self.pressEscape(app, closing: app.buttons["Delete"]), "Escape didn't close it")
        XCTAssertTrue(plum.exists, "Escape deleted the recipe, or closed the page under it")
    }
}
