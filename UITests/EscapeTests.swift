import XCTest

/// Command-period, which closes what Escape closes: a simulator never delivers XCUITest's own Escape.
/// One surface is open over another, and each press is recorded. It judges nothing itself.
final class EscapeTests: XCTestCase {
    @MainActor func testEscape() {
        let beside = [("nestedroot", "Open inner"), ("confirm", "Open inner"), ("plain", "Open inner")]
        for (page, next) in beside + beside + [("nested", "Open inner"), ("insheet", ""), ("sheets", "")] {
            let (open, under, over) = switch page {
            case "insheet": ("Open sheet", "Sheet field", "Inner done")
            case "sheets": ("Open one", "One field", "Two field")
            default: ("Open outer", "Outer done", "Inner done")
            }
            let app = XCUIApplication()
            app.launchArguments = ["-page", page]
            app.launch()
            func there(_ name: String) -> Bool { app.buttons[name].exists || app.textFields[name].exists }
            func wait(_ name: String) -> Bool { for _ in 0..<40 { if there(name) { return true }; usleep(250_000) }; return false }
            func check(_ what: String, _ ok: Bool) { print("CHECK \(page) \(ok ? "ok" : "WRONG"): \(what): under \(there(under)), over \(there(over))") }
            func picture(_ name: String) { let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "\(page)-\(name)"; shot.lifetime = .keepAlways; add(shot) }
            func press() { app.typeKey(".", modifierFlags: .command); sleep(2) }
            /// A press that lost its Command is typed into the field as a period (#457), so it is pressed again.
            func pressInField() {
                let field = app.textFields[under]
                let before = field.exists ? field.value as? String : nil
                press()
                if field.exists, let now = field.value as? String, now != before { print("LOST \(page): typed as a period, \(now)"); press() }
            }
            XCTAssert(wait(open))
            press() // The launch's first press can lose its Command, so it is spent with nothing open.
            app.buttons[open].tap(); XCTAssert(wait(under)); sleep(1)
            press(); check("control: alone, one Escape closes it", !there(under))
            if !there(under) { app.buttons[open].tap(); XCTAssert(wait(under)); sleep(1) }
            if next.isEmpty { app.textFields[under].tap(); app.typeText("figq") } else { app.buttons[next].tap() }
            check("the second opens", wait(over)); sleep(1); picture("both")
            pressInField(); check("press 1 closes only the top one", there(under) && !there(over)); picture("press-1")
            pressInField(); check("press 2 closes the other", !there(under) && !there(over)); picture("press-2")
            if there(under) || there(over) {
                press(); check("press 3, because something was left open", !there(under) && !there(over))
                if there(under) {
                    app.buttons["Outer done"].tap(); sleep(1)
                    app.buttons[open].tap(); _ = wait(under); sleep(1)
                    press(); check("closed by hand and opened again, one Escape closes it", !there(under))
                }
            }
            app.terminate()
        }
    }
}
