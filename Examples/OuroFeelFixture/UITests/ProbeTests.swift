import OuroHXTesting
import XCTest

/// Throwaway: what iOS reports as the keyboard comes up, and whether a reader near the end is left alone. Never fails.
@MainActor final class ProbeTests: XCTestCase {
    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        (a.name, a.lifetime) = (name, .keepAlways)
        add(a)
    }
    private func say(_ line: String) {
        print("PROBE \(line)")
        guard let out = fopen("/tmp/ouro-place.txt", "a") else { return }
        fputs("\(Date().timeIntervalSince1970) ==== \(line)\n", out); fclose(out)
    }

    func testChat() {
        let hinge = try? OuroDuoHinge()
        let poses: [OuroDuoHinge.Posture?] = hinge == nil ? [nil] : [.open, .partiallyOpen]
        for pose in poses { for fix in [false, true] {
            let card = true
            let name = "\(pose?.rawValue ?? "phone") \(fix ? "with a fix" : "as it is")"
            if let pose { do { try hinge?.set(pose) } catch { say("\(name) hinge \(error)") } }
            let app = XCUIApplication()
            app.launchArguments = ["-page", "chat", "-bug", "0", "-cached", "120", "-card", card ? "1" : "0", "-roomfix", fix ? "1" : "0"]
            say("\(name) launch")
            app.launch()
            _ = app.buttons["Close"].waitForExistence(timeout: 10)
            sleep(3)
            let jump = app.buttons["Jump to latest"]
            func state(_ step: String) { say("\(name) \(step): jump \(jump.exists) keyboard \(app.keyboards.firstMatch.exists)"); shot("\(name) \(step)") }
            state("opened")
            let box = app.descendants(matching: .any).matching(NSPredicate(format: "(label == 'Message' OR placeholderValue == 'Message') AND elementType IN {49, 52}")).firstMatch
            say("\(name) taps the box"); box.tap(); sleep(3); state("keyboard up")
            let hide = app.buttons["Hide keyboard"]
            if hide.exists { say("\(name) hides the keyboard"); hide.tap(); sleep(2) }
            state("keyboard down")
            if jump.exists { jump.tap(); sleep(2); state("jumped") }
            let page = app.windows.firstMatch, x = box.frame.midX, y = box.frame.minY - 60
            func at(_ y: CGFloat) -> XCUICoordinate { page.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)) }
            for by in [30.0, 60, 100] as [CGFloat] {
                say("\(name) drags up by \(by)")
                at(y - 200).press(forDuration: 0.05, thenDragTo: at(y - 200 + by), withVelocity: .slow, thenHoldForDuration: 0.3)
                sleep(2); state("dragged \(Int(by))")
            }
            app.terminate()
        } }
    }
}
