import XCTest

/// Command-period, which closes what Escape closes: a simulator never delivers XCUITest's own Escape.
/// From a hardware keyboard, with one surface open over another. It records what it saw and judges nothing itself.
final class EscapeTests: XCTestCase {
    @MainActor func testEscape() {
        for (page, open, next, under, over) in [
            ("nested", "Open outer", "Open inner", "Outer done", "Inner done"),
            ("nestedroot", "Open outer", "Open inner", "Outer done", "Inner done"),
            ("insheet", "Open sheet", "", "Sheet field", "Inner done"),
            ("sheets", "Open one", "", "One field", "Two field"),
        ] {
            let app = XCUIApplication()
            app.launchArguments = ["-page", page]
            app.launch()
            func there(_ name: String) -> Bool { app.buttons[name].exists || app.textFields[name].exists }
            func wait(_ name: String) -> Bool { for _ in 0..<40 { if there(name) { return true }; usleep(250_000) }; return false }
            func check(_ what: String, _ ok: Bool) { print("CHECK \(page) \(ok ? "ok" : "WRONG"): \(what): under \(there(under)), over \(there(over))") }
            func picture(_ name: String) { let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "\(page)-\(name)"; shot.lifetime = .keepAlways; add(shot) }
            XCTAssert(wait(open))
            // After a run's first launch, the simulator drops Command from a launch's first press (#457), so that one is spent with nothing open.
            app.typeKey(".", modifierFlags: .command); sleep(2)
            app.buttons[open].tap()
            XCTAssert(wait(under), "\(page): the first never opened")
            sleep(1)
            if page == "nested" {
                app.typeKey(".", modifierFlags: .command); sleep(2)
                check("control, one dialog alone closes, so the key arrives", !there(under) && there(open))
                if !there(under) { app.buttons[open].tap(); XCTAssert(wait(under)); sleep(1) }
            }
            if next.isEmpty { app.textFields[under].tap(); app.typeText("figq") } else { app.buttons[next].tap() }
            check("the second opens", wait(over)); sleep(1); picture("both")
            app.typeKey(".", modifierFlags: .command); sleep(2)
            check("one Escape closes only the top one", there(under) && !there(over)); picture("one-escape")
            app.typeKey(".", modifierFlags: .command); sleep(2)
            check("a second Escape closes the other", !there(under) && !there(over) && there(open)); picture("two-escapes")
            app.terminate()
        }
    }
}
