set -eu
# Ouro UI from the branch under test, and one test that opens the reported page with three pals.
perl -0pi -e 's#(url: https://github.com/ourostack/ouro-ui-apple\n\s+)exactVersion: \S+#$1branch: arimendelow/ouro-ui-apple-562#' project.yml
grep -A2 OuroUIApple: project.yml
cat > PoopalzUITests/Probe562.swift <<'S'
import OuroFeel
import XCTest

@MainActor
final class Probe562: XCTestCase {
    func testTheSendPage() {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-PoopalzFakeAPI", "YES", "-PoopalzReset", "YES", "-PoopalzSkipOnboarding", "YES", "-PoopalzSeedPals", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["wheel.drop"].waitForExistence(timeout: 60))
        app.buttons["wheel.drop"].tap()
        XCTAssertTrue(app.buttons["picker.send"].waitForExistence(timeout: 60))
        sleep(2)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "send-page"
        shot.lifetime = .keepAlways
        add(shot)
        let feel = OuroFeel(app)
        let result = feel.opensOnWholeLines()
        print(app.debugDescription)
        print("PROBE562 \(result.passed) \(result.measures)\n\(result.text)")
        feel.expect(result)
        XCTAssertEqual(result.measures["pages"], 1)
    }
}
S
xcodegen generate
