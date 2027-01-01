import OuroFeel
import OuroFeelCore
import XCTest

/// The scenarios Ouro Feel's shared spec names, run on Apple, for a report that reads beside the web's.
@MainActor
final class SharedScenarioTests: XCTestCase {
    func testOlderMessagesLeaveTheReadersPlace() {
        let rows = (0..<400).map { "m\($0)" }
        func run(bug: Bool) -> (OuroFeel, FeelRun) {
            let app = XCUIApplication()
            app.launchArguments = ["-page", "history-prepend", "-bug", bug ? "1" : "0"]
            app.launchEnvironment.merge(OuroFeel.recorderEnvironment) { _, new in new }
            app.launch()
            let feel = OuroFeel(app)
            guard app.buttons["Go up"].waitForExistence(timeout: 30) else { return (feel, FeelRun(settled: false)) }
            app.buttons["Go up"].tap()
            // A finger's own scroll, so the place is the reader's and not one the app chose.
            let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -60)), withVelocity: .slow, thenHoldForDuration: 0.3)
            let film = feel.recordedFilm(["history.list"] + rows) { app.buttons["Load older"].tap() }
            var run = film.readersPlace(in: "history.list", rows: Set(rows))
            // The page has to have changed, or a list that never got its older messages would keep its place.
            if (run.measures["rowsMounted"] ?? 0) == 0 { run.settled = false }
            app.terminate()
            return (feel, run)
        }
        let broken = run(bug: true)
        let caught = broken.0.report(.historyPrepend, component: "message-list", variant: "bug", runs: [broken.1])
        XCTAssertTrue(caught.settled, caught.text)
        XCTAssertNil(caught.measures["jumps"]?.unmeasured, "the jump was not measured: \(caught.text)")
        XCTAssertEqual(caught.measures["jumps"]?.pass, false, "a list that loses the reader's place must fail: \(caught.text)")
        let runs = (0..<3).map { _ in run(bug: false) }
        let entry = runs[0].0.report(.historyPrepend, component: "message-list", runs: runs.map(\.1))
        XCTAssertTrue(entry.settled, entry.text)
        XCTAssertEqual(entry.measures["blankFrames"]?.pass, true, entry.text)
        let place = ["anchorMovePx", "shifts", "jumps"]
        for name in place { XCTAssertNil(entry.measures[name]?.unmeasured, "\(name) was not measured: \(entry.text)") }
        XCTAssertEqual(entry.measures.filter { $0.value.pass == false && !place.contains($0.key) }.keys.sorted(), [], entry.text)
        // Only the lost place is expected. Once it's fixed this fails, and the expectation goes.
        XCTExpectFailure("OuroMessageList loses the reader's place when older messages load (#874)") {
            XCTAssertTrue(place.allSatisfy { entry.measures[$0]?.pass == true }, entry.text)
        }
    }

    func testALaunchReportsItsMarks() {
        let app = XCUIApplication()
        app.launchArguments = ["-page", "launch"]
        let runs = (0..<3).map { _ in OuroFeel.launchRun(app, waitingFor: [.authReturn]) }
        let entry = OuroFeel(app).report(.launchCold, runs: runs)
        XCTAssertTrue(entry.settled, entry.text)
        for run in runs {
            guard let layout = run.measures["launchToFirstLayoutMs"], let row = run.measures["launchToFirstRowMs"],
                  let given = run.marks["fixture.rowsGiven"], let whole = run.measures["launchToRowMs"] else { XCTFail("a mark is missing: \(run)"); continue }
            XCTAssertGreaterThan(layout, 0)
            XCTAssertGreaterThanOrEqual(row, layout)
            // Not 0.3 s after the layout: a slow Mac can take that long to draw it.
            XCTAssertGreaterThan(row, given, "a row was marked before the page had one")
            XCTAssertGreaterThanOrEqual(whole, row, "the test asked for the app before its process started")
            XCTAssertGreaterThan(run.measures["launchToAuthReturnMs"] ?? 0, row, "the mark after the first row is missing: \(run)")
            XCTAssertNotNil(run.marks["fixture.synced"], "a mark nobody waited for, soon after the last, is missing: \(run)")
        }
        app.launchArguments = ["-page", "launch", "-bug", "1"]
        let missing = OuroFeel.launchRun(app, timeout: 5)
        XCTAssertFalse(missing.settled)
        XCTAssertNotNil(missing.unmeasured["launchToFirstRowMs"])
        let failed = OuroFeel(app).report(.launchCold, variant: "bug", runs: [missing])
        XCTAssertEqual(failed.settleFailures, [.init(run: 1, reason: .missingMarks, missingMarks: ["firstRow"])])
    }
}
