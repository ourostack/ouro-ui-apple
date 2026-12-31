import OuroFeel
import OuroFeelCore
import OuroHXTesting
import XCTest

@MainActor private func say(_ test: String, _ text: String) {
    for line in text.split(separator: "\n") { print("PROBE \(test): \(line)") }
}

/// #631 by #814: does the check see one card jump away and back, and one behind a sheet?
@MainActor final class JumpTests: XCTestCase {
    private func look(_ kind: String) {
        for go in 1...3 {
            let app = XCUIApplication()
            app.launchArguments = ["-page", kind]
            app.launchEnvironment.merge(OuroFeel.recorderEnvironment) { $1 }
            app.launch()
            let send = app.buttons["send"]
            XCTAssertTrue(send.waitForExistence(timeout: 30))
            sleep(2)
            let result = OuroFeel(app).nothingJumpsAndComesBack { send.tap() }
            XCTAssertTrue(app.staticTexts["Sent 1"].exists || kind == "behind")
            let verdict = result.detections.isEmpty ? (result.passed ? "PASSES" : "COULD NOT CHECK") : "CATCHES"
            say("jump \(kind) \(go)", "\(verdict)\n\(result.text)")
            app.terminate()
        }
    }
    func testOne() { look("one") }
    func testTwo() { look("two") }
    func testBehindASheet() { look("behind") }
    func testGlide() { look("glide") }
    func testStill() { look("still") }
}

@MainActor final class DuoTests: XCTestCase {
    private var hinge: OuroDuoHinge!
    override func setUp() async throws { hinge = try OuroDuoHinge() }

    /// #740: the keyboard on an open Duo, in an app with a layout for each posture.
    private func types(_ name: String, turnWhileTyping: Bool = false) throws {
        executionTimeAllowance = 400
        let app = XCUIApplication()
        app.launchArguments = ["-page", "fold"]
        app.launch()
        let box = app.textFields["box"].firstMatch, posture = app.staticTexts["posture"].firstMatch, given = app.staticTexts["given"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 30))
        sleep(2)
        say(name, "before: \(posture.label), \(given.label) [\(given.value as? String ?? "")], window \(app.windows.firstMatch.frame)")
        let began = Date()
        box.tap()
        sleep(5)
        try? hinge.shot("\(name)-keyboard")
        say(name, "5 s after the tap (\(Int(Date().timeIntervalSince(began))) s in all): box \(box.exists), keyboard \(app.keyboards.firstMatch.exists)")
        say(name, "now: \(posture.exists ? posture.label : "nothing"), \(given.exists ? given.label : "") [\(given.exists ? given.value as? String ?? "" : "")]")
        if turnWhileTyping {
            try hinge.rotateRight()
            sleep(4)
            try? hinge.shot("\(name)-turned")
            say(name, "turned: \(posture.label), \(given.label) [\(given.value as? String ?? "")], keyboard \(app.keyboards.firstMatch.exists), window \(app.windows.firstMatch.frame)")
        }
        if app.keyboards.firstMatch.exists { app.typeText("soup") }
        say(name, "typed: \(box.value as? String ?? "nothing")")
        app.terminate()
        if turnWhileTyping { for _ in 0..<3 { try hinge.rotateRight() } }
    }
    func test1OpenWide() throws { try hinge.set(.open); try types("open-wide") }
    func test2OpenTall() throws {
        try hinge.set(.open); try hinge.rotateRight()
        defer { for _ in 0..<3 { try? hinge.rotateRight() } }
        try types("open-tall")
    }
    func test3Table() throws {
        try hinge.set(.open); try hinge.rotateRight(); try hinge.set(.partiallyOpen)
        defer { try? hinge.set(.open); for _ in 0..<3 { try? hinge.rotateRight() } }
        try types("table")
    }
    func test4Shut() throws { try hinge.set(.closed); defer { try? hinge.set(.open) }; try types("shut") }
    func test5TurnedToTallWhileTyping() throws { try hinge.set(.open); try types("wide-to-tall", turnWhileTyping: true) }

    #if NEW
    /// #694 and #460 by #698, and what #797 must not let off: a field that never takes what is typed.
    private func survives(_ bug: String) throws {
        executionTimeAllowance = 500
        try hinge.set(.open)
        let app = XCUIApplication()
        app.launchArguments = ["-page", "typing", "-bug", bug]
        app.launch()
        XCTAssertTrue(app.textFields["search"].waitForExistence(timeout: 30))
        sleep(2)
        let hinge = self.hinge!
        let result = OuroFeel(app).typingSurvives([
            FeelPlaceStep("shutting the Duo") { _ in try? hinge.set(.closed) },
            FeelPlaceStep("opening the Duo") { _ in try? hinge.set(.open) },
        ], in: "search", appHasKeys: { try? hinge.appHasKeys("bot.ouro.probe.Probe") })
        let verdict = result.detections.isEmpty ? (result.passed ? "PASSES" : "COULD NOT CHECK") : "CATCHES"
        say("typing \(bug)", "\(verdict)\n\(result.text)")
        app.terminate()
        try hinge.set(.open)
    }
    func test6TypingNoFault() throws { try survives("none") }
    func test7TypingQuits() throws { XCTExpectFailure("it quits on purpose", strict: false); try survives("quits") }
    func test8TypingLosesWords() throws { try survives("words") }
    func test9TypingLosesCaret() throws { try survives("caret") }
    func testZTypingDeaf() throws { try survives("deaf") }
    #endif
}
