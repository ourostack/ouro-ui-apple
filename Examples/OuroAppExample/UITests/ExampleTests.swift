import XCTest

final class ExampleTests: XCTestCase {
    private let app = XCUIApplication()

    @MainActor override func setUp() async throws {
        continueAfterFailure = false
        // A list of its own, so no test reads another's.
        app.launchEnvironment["EXAMPLE_LIST"] = "List-\(UUID().uuidString)"
    }

    @MainActor func testAddsDeletesAndOpensAgainAsItWas() {
        app.launch()
        XCTAssertTrue(app.staticTexts["Nothing to buy"].waitForExistence(timeout: 30))
        keep("1 empty")
        add("Milk")
        add("Bread")
        keep("2 added")

        app.buttons["Delete Milk"].tap()
        XCTAssertTrue(app.staticTexts["Delete Milk?"].waitForExistence(timeout: 10))
        keep("3 question")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.staticTexts["Delete Milk?"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Milk"].exists)

        app.buttons["Delete Milk"].tap()
        XCTAssertTrue(app.staticTexts["Delete Milk?"].waitForExistence(timeout: 10))
        app.buttons["Delete"].tap()
        XCTAssertTrue(app.staticTexts["Milk"].waitForNonExistence(timeout: 10))

        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["Bread"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.staticTexts["Milk"].exists)
        keep("4 opened again")
    }

    /// The app is killed as it saves. The list then has the new item or doesn't, and every earlier one is there.
    @MainActor func testAListSurvivesTheAppEndingAsItSaves() {
        var saved: [String] = []
        app.launch()
        for round in 1...6 {
            let name = "Thing \(round)"
            let field = app.textFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 30))
            field.tap()
            field.typeText(name)
            app.buttons["Add"].tap()
            app.terminate()
            app.launch()
            XCTAssertTrue(field.waitForExistence(timeout: 30), "the list can't be opened after round \(round)")
            for name in saved { XCTAssertTrue(app.staticTexts[name].exists, "\(name) is gone after round \(round)") }
            if app.staticTexts[name].exists { saved.append(name) }
        }
        print("saved \(saved.count) of 6 before the app ended")
    }

    @MainActor private func add(_ name: String) {
        let field = app.textFields.firstMatch
        field.tap()
        field.typeText(name)
        app.buttons["Add"].tap()
        XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 10))
    }

    @MainActor private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
