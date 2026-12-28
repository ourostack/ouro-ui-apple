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

    func testEachScreenSaysOnlyWhatItKnows() {
        continueAfterFailure = true
        let path = hold
        addTeardownBlock { try? FileManager.default.removeItem(atPath: path) }
        for (tab, sign) in [("feed", "feed.react"), ("pals", "pals.addButton"), ("me", "me.count")] {
            let app = XCUIApplication()
            let place = ["-PoopalzFakeAPI", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES", "-PoopalzSeedInvites", "YES",
                         "-PoopalzSeedLog", "YES", "-PoopalzNow", "2026-12-28T12:00:00Z", "-PoopalzTab", tab]
            // Signs up. The skipped sign-up needs the service, so holding its answers here would show the welcome page to nobody real.
            app.launchArguments = place + ["-PoopalzReset", "YES"]
            app.launch()
            XCTAssertTrue(app.descendants(matching: .any)[sign].firstMatch.waitForExistence(timeout: 60), "signed up, on \(tab)")
            app.terminate()
            look(app, place, at: sign, when: "a later launch on \(tab)")
        }
    }
}
