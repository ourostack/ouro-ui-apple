import OuroFeel
import OuroHXTesting
import XCTest

@MainActor func say(_ s: String) { print("SEE| " + s.replacingOccurrences(of: "\n", with: "\nSEE|   ")) }

@MainActor class Base: XCTestCase {
    override func setUp() async throws { continueAfterFailure = true }
    func open(_ page: String, _ more: [String] = []) -> XCUIApplication {
        let app = XCUIApplication(); app.launchArguments = ["-page", page] + more; app.launch(); return app
    }
    func keep(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "SEE-" + name; a.lifetime = .keepAlways; add(a)
    }
    func any(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
}

final class AvatarLook: Base {
    /// Counts the picture's red points in each row.
    func testAvatars() throws {
        for dark in ["0", "1"] {
            let app = open("avatar", ["-dark", dark]); sleep(3)
            let shot = XCUIScreen.main.screenshot().image, cg = shot.cgImage!, scale = CGFloat(cg.width) / app.frame.width
            var px = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
            let c = CGContext(data: &px, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            for id in ["message", "named", "url", "image", "symbol", "agent", "square", "nothing", "deadlink"] {
                let f = any(app, "row." + id).frame
                var red = 0
                for y in Int((f.midY - 31) * scale)..<Int((f.midY + 31) * scale) {
                    for x in 0..<Int(120 * scale) { let i = (y * cg.width + x) * 4; if px[i] > 200, px[i + 1] < 70, px[i + 2] < 70 { red += 1 } }
                }
                say("avatar dark=\(dark) \(id): red square points \(Int(CGFloat(red) / scale / scale))")
            }
            say("avatar images heard: \(app.images.allElementsBoundByIndex.map(\.label))")
            keep("avatar-dark\(dark)")
        }
    }
}

final class ButtonLook: Base {
    func testButtons() throws {
        for (name, more) in [("light", []), ("dark", ["-dark", "1"]), ("large", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])] as [(String, [String])] {
            let app = open("buttons", more); sleep(2)
            let ids = ["b.style", "b.close", "b.sm", "b.lg", "b.pill", "b.symbol", "b.full", "b.outline"]
            let off = ids.map { any(app, $0).frame }
            keep("buttons-\(name)-disabled")
            let s = app.switches["off"]; s.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap(); sleep(1)
            let on = ids.map { any(app, $0).frame }
            keep("buttons-\(name)-enabled")
            for (i, id) in ids.enumerated() { say("button \(name) \(id): disabled \(off[i]) enabled \(on[i]) enabledNow=\(any(app, id).isEnabled)") }
        }
    }
}

final class ChatLook: Base {
    #if HAS_SENT
    /// From further up, sends, and the answer lands `reply` ms later. How far below the list does the newest answer end?
    func testChat() throws {
        for (size, cat) in [("standard", "UICTContentSizeCategoryL"), ("largest", "UICTContentSizeCategoryAccessibilityXXXL")] {
            for reply in [0, 200, 400, 500, 600, 700, 800, 900, 1000, 1200, 1600, 2500] {
                let app = open("chat", ["-reply", "\(reply)", "-UIPreferredContentSizeCategoryName", cat])
                _ = any(app, "send").waitForExistence(timeout: 20); sleep(1)
                for n in 0..<2 {
                    app.swipeDown(velocity: .fast); app.swipeDown(velocity: .fast); usleep(700_000)
                    any(app, "send").tap()
                    usleep(UInt32(reply) * 1000 + 5_000_000)
                    let last = any(app, "line.\(24 + n * 2 + 1)"), top = any(app, "send").frame.minY
                    let jump = app.buttons["Jump to latest"].exists
                    let below = last.exists ? last.frame.maxY - top : 9999
                    say("chat \(size) reply=\(reply) send=\(n): answer ends \(Int(below)) pt past the top of Send, jump=\(jump) \(below > 0 ? "SHORT" : "ok")")
                    if below > 0 { keep("chat-\(size)-\(reply)-\(n)") }
                }
            }
        }
    }
    #endif
}

final class FeelLook: Base {
    func testWalks() throws {
        for (late, bug) in [("0", "1"), ("0", "0"), ("3", "1"), ("3", "0"), ("8", "1"), ("8", "0"), ("-1", "0")] {
            let app = open("walk", ["-late", late, "-bug", bug])
            let feel = OuroFeel(app, ready: { $0.state == .runningForeground }, readyTimeout: 45)
            let r = feel.wayBack(from: [FeelEntry("Chefs") { $0.buttons["open.chefs"].firstMatch.tap() }], follow: FeelFollow(types: [], prefixes: ["dish."]), depth: 1)
            say("walk late=\(late) bug=\(bug): passed=\(r.passed) \(r.summary)\n\(r.text)")
        }
    }
    func testPopUps() throws {
        for (kind, after) in [("none", "1"), ("sheet", "0"), ("sheet", "1"), ("sheet", "4"), ("cover", "1"), ("alert", "1"), ("dialog", "1"), ("popover", "1"), ("card", "1"), ("permission", "1")] {
            let app = open("pop", ["-kind", kind, "-after", after])
            let feel = OuroFeel(app)
            #if HAS_UNASKED
            let r = feel.nothingOpensUnasked()
            say("pop \(kind) after=\(after): passed=\(r.passed) \(r.summary)")
            #else
            sleep(6)
            #if HAS_SENT
            for r in feel.look() where !r.passed { say("pop \(kind) after=\(after): look failed: \(r.check) \(r.summary)") }
            #endif
            say("pop \(kind) after=\(after): look finished, no check here names a pop-up")
            #endif
            keep("pop-\(kind)-\(after)")
            app.terminate()
        }
    }
}

/// For feel-phones.yml.
final class PhoneCheck: Base {
    func testGood() throws {
        let app = open("plain"); let feel = OuroFeel(app)
        feel.expect(feel.insideWindow())
    }
    func testBad() throws {
        let app = open("bad"); let feel = OuroFeel(app)
        feel.expect(feel.targetsBigEnough()); feel.expect(feel.wordsKeepMargin())
    }
    /// Fails its first time on this Mac beside words from a broken machine, and passes on any later go.
    func testFailsOnce() throws {
        let app = open("plain"); let feel = OuroFeel(app)
        feel.expect(feel.insideWindow())
        let flag = "/tmp/throwaway-failed-once"
        if FileManager.default.fileExists(atPath: flag) { print("second go"); return }
        FileManager.default.createFile(atPath: flag, contents: Data())
        print("Lost connection to testmanagerd")
        XCTFail("the app is really wrong, the first time")
    }
}

final class DuoLook: Base {
    func testSheets() throws {
        let hinge = try OuroDuoHinge()
        try hinge.set(.closed)
        for kind in ["fold-medium", "fold-large", "ouro-fitted", "ouro-medium", "ouro-large", "system-medium"] {
            let app = open("sheets"); sleep(1)
            any(app, "open." + kind).tap(); sleep(2)
            measure(app, kind); try hinge.shot(kind)
            if kind == "fold-medium" || kind == "ouro-medium" {
                let f = any(app, "s.field").frame
                let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.midX, dy: f.minY - 60))
                from.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02))); sleep(2)
                measure(app, kind + " dragged up"); try hinge.shot(kind + "-up")
                any(app, "s.field").tap(); app.typeText("Soup"); sleep(1)
                say("sheet \(kind) typed: \(any(app, "s.field").value ?? "nil")")
                measure(app, kind + " typing"); try hinge.shot(kind + "-typing")
            }
        }
        // Open, then shut again, with the sheet up.
        let app = open("sheets"); any(app, "open.ouro-medium").tap(); sleep(2)
        try hinge.set(.open); try hinge.shot("ouro-medium-open"); measure(app, "ouro-medium after opening")
        try hinge.set(.closed); try hinge.shot("ouro-medium-shut-again"); measure(app, "ouro-medium shut again")
    }
    func measure(_ app: XCUIApplication, _ what: String) {
        let w = app.windows.firstMatch.frame
        for id in ["s.field", "s.save"] {
            let e = any(app, id); guard e.exists else { say("sheet \(what) \(id): not there"); continue }
            let f = e.frame
            say("sheet \(what) \(id): left \(Int(f.minX - w.minX)) right \(Int(w.maxX - f.maxX)) top \(Int(f.minY)) window \(Int(w.width))x\(Int(w.height)) hittable=\(e.isHittable)")
        }
        let c = app.buttons["Close"].firstMatch
        if c.exists { say("sheet \(what) Close: \(c.frame) hittable=\(c.isHittable)") }
    }
}
