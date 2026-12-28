import OuroFeel
import XCTest

@MainActor final class KnownTests: XCTestCase {
    private func sample(_ what: String) {
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: URL(string: "http://127.0.0.1:4173/sample/macs/\(what)")!) { _, _, _ in done.signal() }.resume()
        XCTAssertEqual(done.wait(timeout: .now() + 30), .success, "the sample answered \(what)")
    }

    func testAMacNotHeardFromYetSaysOnlyWhatItKnows() {
        continueAfterFailure = false
        let app = XCUIApplication(), feel = OuroFeel(app)
        let place = ["-looked", "YES", "-hour", "13", "-kvms", "(\"http://127.0.0.1:4181\")", "-tailnet", "(\"http://127.0.0.1:9\")"]
        addTeardownBlock { @MainActor in self.sample("go") }
        sample("go")
        app.launchArguments = ["-fresh", "YES"] + place
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "All is well")).firstMatch.waitForExistence(timeout: 60))
        sleep(2)
        app.terminate()
        sample("hold")
        app.launchArguments = place
        app.launch()
        let mac = app.buttons["Ada’s Mac mini"].firstMatch
        XCTAssertTrue(mac.waitForExistence(timeout: 60), "it remembers the Mac")
        mac.tap()
        // Coming back starts its patience over, so a slow simulator still sees it before the answers.
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.staticTexts["Ada’s Mac mini"].firstMatch.waitForExistence(timeout: 20))
        feel.expect(feel.saysOnlyWhatItKnows(when: "a launch that remembers the Mac") {
            sample("go")
            return app.buttons["Control Ada’s Mac mini"].firstMatch.waitForExistence(timeout: 60)
        })
    }
}
