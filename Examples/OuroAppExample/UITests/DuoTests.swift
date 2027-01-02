import OuroHXTesting
import XCTest

/// What an app's shared code hears about an iPhone Duo that is folded shut. Only a Duo folds, so other phones skip these.
@MainActor final class DuoTests: XCTestCase {
    private let app = XCUIApplication()
    private var hinge: OuroDuoHinge!

    override func setUp() async throws {
        continueAfterFailure = false
        try XCTSkipIf(ProcessInfo.processInfo.environment["OURO_DUO_POSTURE_DIR"] == nil, "only an iPhone Duo folds")
        hinge = try OuroDuoHinge()
        app.launchEnvironment["EXAMPLE_LIST"] = "List-\(UUID().uuidString)"
        app.launchEnvironment["EXAMPLE_PAGE"] = "device"
    }

    func testOpenedOnAShutDuoItStartsShut() throws {
        try hinge.set(.closed)
        // The hinge and the start come from different places, so once isn't enough.
        for _ in 1...5 {
            // Starts that are cut short count as bad ones, and after two of them the app's own page shows. So each has its own store.
            app.launchEnvironment["EXAMPLE_LIST"] = "List-\(UUID().uuidString)"
            app.launch()
            hears("start true")
            app.terminate()
        }
    }

    func testAPushThatOpensItOnAShutDuoWaitsForTheHingeToo() throws {
        try hinge.set(.closed)
        app.launchEnvironment["EXAMPLE_PAGE"] = "device-push"
        app.launch()
        hears("start true, push")
    }

    func testOpeningAndShuttingIsHeardWithoutAnotherStart() throws {
        try hinge.set(.open)
        app.launch()
        hears("start false")
        try hinge.set(.closed)
        app.activate()
        hears("start false, change true")
        // Half folded isn't shut.
        try hinge.set(.partiallyOpen)
        app.activate()
        hears("start false, change true, change false")
        try hinge.set(.open)
        app.activate()
        hears("start false, change true, change false")
    }

    func testANarrowWindowOnAnOpenDuoIsNotShut() throws {
        try hinge.set(.open)
        app.launchEnvironment["EXAMPLE_PAGE"] = "device-narrow"
        app.launch()
        hears("start false")
        XCTAssertEqual(app.staticTexts["width"].label, "320")
    }

    /// Waits for exactly these words, and sees that nothing follows them.
    private func hears(_ words: String, file: StaticString = #filePath, line: UInt = #line) {
        let told = app.staticTexts["told"]
        let right = NSPredicate { _, _ in told.exists && told.label == words }
        _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: right, object: nil)], timeout: 30)
        sleep(1)
        XCTAssertEqual(told.exists ? told.label : "nothing", words, file: file, line: line)
    }
}
