import OuroFeel
import XCTest

@MainActor final class KnownTests: XCTestCase {
    private let hold = "/tmp/ouro-hold"
    private func holdAnswers(_ on: Bool) {
        if on { XCTAssertTrue(FileManager.default.createFile(atPath: hold, contents: nil)) } else { try? FileManager.default.removeItem(atPath: hold) }
    }

    private func look(_ app: XCUIApplication, _ arguments: [String], at sign: String, when: String) {
        holdAnswers(true)
        app.launchArguments = arguments
        app.launch()
        guard app.wait(for: .runningForeground, timeout: 60) else { return XCTFail("it opened, on \(when)") }
        sleep(4)
        let feel = OuroFeel(app)
        feel.record(feel.saysOnlyWhatItKnows(when: when) {
            holdAnswers(false)
            let came = app.descendants(matching: .any)[sign].firstMatch.waitForExistence(timeout: 60)
            sleep(3)
            return came
        })
        app.terminate()
    }

    func testTheShelfSaysOnlyWhatItKnows() {
        continueAfterFailure = true
        let path = hold
        addTeardownBlock { try? FileManager.default.removeItem(atPath: path) }
        let app = XCUIApplication()
        let place = ["-GatefoldUITest", "YES", "-GatefoldFakeCloud", "YES", "-GatefoldNoLatency", "YES", "-GatefoldSkipWelcome", "YES", "-GatefoldSignedIn", "YES"]
        look(app, place + ["-GatefoldReset", "YES"], at: "library.grid", when: "a first launch on the shelf")
        look(app, place, at: "library.grid", when: "a second launch on the shelf")
        look(app, place + ["-GatefoldReset", "YES", "-GatefoldFakeScenario", "empty"], at: "library.empty", when: "a first launch with no books")
    }
}
