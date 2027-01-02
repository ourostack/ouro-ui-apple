import XCTest

final class ReactionRingPageClaims: GalleryPageClaims {
    override class var page: String { "reactions" }

    @MainActor override class func voiceOver(_ app: XCUIApplication) {
        app.buttons["React"].tap()
        let reaction = app.buttons["Raised hands"]
        XCTAssertTrue(reaction.waitForExistence(timeout: 5))
        reaction.tap()
        XCTAssertTrue(app.staticTexts["Raised hands sent."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Reaction presses: 1"].exists)
    }
}

@MainActor final class ReactionRingInteractionTests: XCTestCase {
    func testTheDiscAndWrappedPanelInBothSchemesAndAtLargestText() {
        for scheme in ["light", "dark"] {
            for largest in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-page", "reactions", "-theme", "pearl", "-scheme", scheme]
                if largest {
                    app.launchArguments += ["-UIPreferredContentSizeCategoryName", ComponentClaimTests.largest]
                }
                app.launch()
                let opener = app.buttons["React"]
                XCTAssertTrue(opener.waitForExistence(timeout: 30))
                opener.tap()
                let close = app.buttons["Close reactions"]
                XCTAssertTrue(close.waitForExistence(timeout: 5))
                let disc = XCTAttachment(screenshot: app.screenshot())
                disc.name = "Reaction ring \(scheme) \(largest ? "largest" : "default")"
                disc.lifetime = .keepAlways
                add(disc)
                close.tap()
                XCTAssertTrue(opener.waitForExistence(timeout: 5))
                app.switches["Show all reactions"].tap()
                opener.tap()
                XCTAssertTrue(close.waitForExistence(timeout: 5))
                let panel = XCTAttachment(screenshot: app.screenshot())
                panel.name = "Reaction panel \(scheme) \(largest ? "largest" : "default")"
                panel.lifetime = .keepAlways
                add(panel)
                let first = app.buttons["Raised hands"]
                XCTAssertTrue(first.isHittable)
                first.tap()
                XCTAssertTrue(app.staticTexts["Reaction presses: 1"].waitForExistence(timeout: 5))
                app.terminate()
            }
        }
    }
}
