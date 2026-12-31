import XCTest

@MainActor final class ProbeTests: XCTestCase {
    private let app = XCUIApplication()
    private func say(_ s: String) { for line in s.split(separator: "\n") { print("PROBE \(line)") } }
    private func picture(_ name: String) { let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }
    private func there(_ words: String) -> Bool { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch.exists }

    func testAnIdeaPastTheFirstPage() {
        for (go, typed) in ["print my shopping", "shopping list", "zebra"].enumerated() {
            app.launchArguments = ["-page", "search"]
            app.launch()
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Got an idea?'")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 30))
            row.tap()
            let paper = app.textViews.firstMatch.waitForExistence(timeout: 10) ? app.textViews.firstMatch : app.textFields.firstMatch
            XCTAssertTrue(paper.waitForExistence(timeout: 5))
            say("before typing: 'Print my shopping list' \(there("Print my shopping list"))")
            paper.tap(); paper.typeText(typed); sleep(4)
            say("typed '\(typed)': 'Print my shopping list' \(there("Print my shopping list") ? "SHOWS" : "isn't there"), 'Sort recipes' \(there("Sort recipes"))")
            picture("search \(go)")
            app.terminate()
        }
    }
    func testTheServiceStore() {
        app.launchArguments = ["-page", "service"]
        app.launch()
        let lines = app.staticTexts["lines"]
        _ = lines.waitForExistence(timeout: 20)
        let ended = expectation(for: NSPredicate(format: "label ENDSWITH 'END'"), evaluatedWith: lines)
        XCTAssertEqual(XCTWaiter.wait(for: [ended], timeout: 120), .completed)
        say(lines.label); picture("service")
    }
}
