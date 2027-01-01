import OuroFeel
import OuroHXTesting
import XCTest

/// The idea board from every side, in the gallery's pretend recipe app (`-ideas <side>`, `IdeasScene`): what each person
/// reads, and that nothing opens by itself, nobody is named and no count shows before you want something. Each scene's
/// screenshot is kept in the result bundle.
@MainActor
final class IdeasSceneTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = true }

    private func launch(_ side: String, crowd: String = "three", signal: String = "on", size: String? = nil, scheme: String = "light", reduceMotion: Bool = false, isLong: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-scheme", scheme, "-ideas", side, "-crowd", crowd, "-signal", signal, "-long", isLong ? "1" : "0"]
        if let size { app.launchArguments += ["-UIPreferredContentSizeCategoryName", size] }
        if reduceMotion { app.launchArguments += ["-reduceMotion", "1"] }
        app.launch()
        XCTAssertTrue(row(app).waitForExistence(timeout: 20), "\(side): no \"Got an idea?\"")
        return app
    }

    private func row(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Got an idea?'")).firstMatch
    }

    private func reading(_ app: XCUIApplication, _ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    /// Presses a button wherever it is on the page.
    private func press(_ app: XCUIApplication, _ name: String) {
        let button = app.buttons[name].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "no \"\(name)\"")
        for _ in 0..<6 where !button.isHittable { app.swipeUp(velocity: .slow) }
        button.tap()
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "ideas-\(name)"
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func write(_ app: XCUIApplication, _ words: String) {
        // The field grows, so it is a text view on some versions and a text field on others.
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Your idea' AND elementType IN %@", [XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue])).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "nothing to write on")
        field.tap()
        field.typeText(words)
    }

    /// Everything the screen says, for the words that must never come back.
    private func says(_ app: XCUIApplication) throws -> [String] {
        var all: [String] = []
        // XCUITest also lists the texts inside an element VoiceOver reads as one, so a parent that says it counts once.
        func walk(_ element: any XCUIElementSnapshot, _ said: String) {
            if !said.contains(element.label) { all.append(element.label) }
            element.children.forEach { walk($0, element.label.isEmpty ? said : element.label) }
        }
        walk(try app.snapshot(), "")
        return all
    }

    func testNothingOpensByItself() {
        for side in ["asked", "arrived", "wanted", "no", "meets"] {
            let app = launch(side)
            let feel = OuroFeel(app)
            feel.expect(feel.nothingOpensUnasked(for: 4))
            XCTAssertTrue(app.staticTexts["Garlic noodles"].exists, "\(side): the app isn't where it opened")
            XCTAssertFalse(app.buttons["Send"].exists, "\(side): the board opened by itself")
            XCTAssertFalse(app.staticTexts["Your idea"].exists, "\(side): a frame showed with nobody having asked")
            XCTAssertFalse(reading(app, "You wanted this too").exists, "\(side): a line showed with nobody having asked")
        }
    }

    /// What the row says, then what one press of it shows.
    func testEverySideReadsAsItShould() throws {
        let sides: [(side: String, crowd: String, row: String?, reads: String)] = [
            ("sends", "three", nil, "No answer yet."),
            ("asked", "three", "There's a drawing of your idea", "Is this what you meant?"),
            ("asked-line", "three", "There's an answer", "You'd get a nudge an hour before you start cooking."),
            ("arrived", "three", "It's in: a timer on each step", "Your idea"),
            ("wants", "one", nil, "We'll tell you when it's in the app."),
            ("wants", "three", nil, "You and 1 other want this."),
            ("wants", "lots", nil, "You and 212 others want this."),
            ("wanted", "three", "It's in: can the steps have a timer", "You wanted this too"),
            ("reads", "one", nil, "halve a recipe"),
            ("reads", "three", nil, "Being built"),
            ("reads", "lots", nil, "Being built"),
            ("no", "three", "There's an answer", "The heart already keeps"),
            ("kept", "three", "There's an answer", "This one isn't going on the board"),
            ("wanted-no", "three", "There's news on one you wanted", "Somebody would have to come last"),
            // On its row at once, with nothing to press.
            ("wanted-answer", "three", "There's news on one you wanted", "It's after cups to grams."),
            ("taken-back", "three", nil, "The list would sort itself by aisle."),
            ("shut", "three", nil, "We're behind, so this is shut for now."),
        ]
        for (side, crowd, news, reads) in sides {
            let name = "\(side)-\(crowd)"
            let app = launch(side, crowd: crowd)
            if let news {
                XCTAssertTrue(reading(app, news).waitForExistence(timeout: 10), "\(name): the row doesn't say \"\(news)\"")
            } else {
                XCTAssertEqual(row(app).label, "Got an idea?", "\(name): the row has news, and nothing has happened")
            }
            row(app).tap()
            XCTAssertTrue(reading(app, reads).waitForExistence(timeout: 10), "\(name): \"\(reads)\" isn't there")
            sleep(1)
            keep(app, name)
            let feel = OuroFeel(app)
            feel.expect(feel.wordsAreForPeople())
            let all = try says(app)
            for words in all {
                for never in ["somebody asked", "asked for by", "sent by", "slugger", "0 other", "the people who make"] {
                    XCTAssertFalse(words.localizedCaseInsensitiveContains(never), "\(name): says \"\(words)\"")
                }
                if !["wants", "taken-back"].contains(side) {
                    XCTAssertNil(words.range(of: #"\d+ (others?|people|votes?)|You and \d"#, options: .regularExpression), "\(name): a count before anybody wanted it, \"\(words)\"")
                }
            }
            // An idea is on the page once.
            let mine = all.filter { $0.contains("a timer on each step") }
            XCTAssertLessThanOrEqual(mine.count, 1, "\(name): the idea reads more than once, \(mine)")
        }
    }

    func testANewThingGetsOneLineUnderItAndNothingOverIt() {
        let app = launch("meets")
        let line = app.staticTexts["New: the timer"], timer = reading(app, "Kitchen timer")
        XCTAssertTrue(line.waitForExistence(timeout: 10))
        XCTAssertGreaterThanOrEqual(line.frame.minY, timer.frame.maxY - 1, "the line is over the timer")
        keep(app, "meets")
    }

    func testAnIdeaIsSentAndStaysAtTheTop() {
        let app = launch("sends")
        row(app).tap()
        write(app, "sort my list by aisle")
        XCTAssertTrue(app.staticTexts["Everyone can see your idea, without your name. Cloudflare's AI reads it first."].waitForExistence(timeout: 5))
        keep(app, "writing")
        app.buttons["Send"].tap()
        XCTAssertTrue(reading(app, "You'll usually get an answer in a few minutes.").waitForExistence(timeout: 10))
        let new = reading(app, "sort my list by aisle"), old = reading(app, "a timer on each step")
        XCTAssertTrue(new.exists && old.exists, "one of their ideas isn't there")
        XCTAssertLessThan(new.frame.minY, old.frame.minY, "the new one isn't first")
        XCTAssertLessThan(app.staticTexts["Yours"].frame.minY, new.frame.minY, "it isn't under Yours")
        sleep(1)
        keep(app, "sent")
    }

    func testWithNoSignalNothingWrittenIsLost() {
        let app = launch("reads", signal: "none")
        row(app).tap()
        XCTAssertTrue(app.staticTexts["This didn't load. Check your connection."].waitForExistence(timeout: 10))
        write(app, "sort my list by aisle")
        app.buttons["Send"].tap()
        XCTAssertTrue(app.staticTexts["That didn't send. Check your connection and send it again."].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "value == 'sort my list by aisle'")).firstMatch.exists, "the words went")
        XCTAssertFalse(app.staticTexts["This didn't load. Check your connection."].exists, "two lines say to check the connection")
        keep(app, "no-signal")
    }

    func testWantingShowsTheCountOnTheSameRowAndUndoes() {
        let app = launch("reads", crowd: "lots")
        row(app).tap()
        write(app, "read the steps")
        let want = app.buttons["Tell me when it's in: read the steps out loud, my hands are always covered in flour"]
        XCTAssertTrue(want.waitForExistence(timeout: 10), "writing doesn't find it")
        let words = reading(app, "read the steps out loud"), before = words.frame.minY
        for _ in 0..<4 where !want.isHittable { app.swipeUp(velocity: .slow) }
        let start = words.frame.minY
        XCTAssertFalse(reading(app, "others want this").exists, "a count before it was wanted (it was at \(before))")
        want.tap()
        XCTAssertTrue(reading(app, "You and 212 others want this.").waitForExistence(timeout: 10))
        XCTAssertEqual(words.frame.minY, start, accuracy: 2, "the row moved")
        keep(app, "wanting")
        want.tap()
        XCTAssertTrue(reading(app, "others want this").waitForNonExistence(timeout: 10), "a second tap doesn't undo it")
    }

    func testALostSignalPutsAWantBack() {
        let app = launch("reads", crowd: "one", signal: "lost")
        row(app).tap()
        press(app, "I want this: halve a recipe")
        XCTAssertTrue(app.staticTexts["That didn't go through. Check your connection and try again."].waitForExistence(timeout: 10))
        XCTAssertFalse(reading(app, "We'll tell you").exists)
        keep(app, "lost-signal")
    }

    func testAReportedIdeaGoesAtOnceAndOursHasNoReport() {
        let app = launch("reads")
        row(app).tap()
        let idea = app.buttons["cups to grams please"]
        XCTAssertTrue(idea.waitForExistence(timeout: 10))
        for _ in 0..<6 where !idea.isHittable { app.swipeUp(velocity: .slow) }
        idea.tap()
        press(app, "Report this")
        XCTAssertTrue(idea.waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.buttons["halve a recipe, One tap, and every amount changes."].exists, "the app's own idea can be reported")
    }

    func testTheQuestionIsAnsweredInOnePress() {
        let app = launch("asked")
        row(app).tap()
        press(app, "Yes, that!")
        XCTAssertTrue(reading(app, "Yes! We'll tell you when it's in the app.").waitForExistence(timeout: 10))
        keep(app, "yes")
    }

    func testChangingYourWordsHandsThemBack() {
        let app = launch("asked")
        row(app).tap()
        press(app, "Change my words")
        XCTAssertTrue(app.staticTexts["This replaces what you sent."].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Your idea' AND value == 'a timer on each step so i stop burning the garlic'")).firstMatch.exists, "their words aren't on the paper")
        keep(app, "rewording")
        app.buttons["Leave it as it was"].tap()
        XCTAssertTrue(app.staticTexts["Yours"].waitForExistence(timeout: 10))
    }

    /// Six ideas are still waiting above the one with the answer, more than a phone shows at once.
    func testTheBoardOpensWhereTheAnswerIsAndAtTheTopWithNoNews() {
        let app = launch("answered-last")
        XCTAssertTrue(reading(app, "There's an answer").waitForExistence(timeout: 10))
        row(app).tap()
        let answer = app.staticTexts["No. The heart already keeps the ones you like."]
        XCTAssertTrue(answer.waitForExistence(timeout: 10))
        sleep(1)
        XCTAssertTrue(app.windows.firstMatch.frame.contains(answer.frame) && answer.isHittable, "the answer is off the screen, at \(answer.frame)")
        keep(app, "answered-last")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(row(app).waitForExistence(timeout: 10))
        XCTAssertEqual(row(app).label, "Got an idea?", "the row still has news")
        row(app).tap()
        let first = app.staticTexts["Yours"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        sleep(1)
        XCTAssertTrue(first.isHittable, "with no news the board didn't open at the top")
    }

    private func isOnScreen(_ app: XCUIApplication, _ words: XCUIElement) -> Bool {
        app.windows.firstMatch.frame.contains(words.frame) && words.isHittable
    }

    private func leaveBoard(_ app: XCUIApplication) {
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(row(app).waitForExistence(timeout: 10))
    }

    /// The question comes first, and the other answer is where the board goes after it.
    func testAnAnswerBehindAQuestionIsReadAfterIt() {
        let app = launch("asked-and-no")
        row(app).tap()
        XCTAssertTrue(app.buttons["Yes, that!"].waitForExistence(timeout: 10))
        sleep(1)
        press(app, "Yes, that!")
        let answer = app.staticTexts["No. The heart already keeps the ones you like."]
        XCTAssertTrue(answer.waitForExistence(timeout: 10))
        sleep(2)
        XCTAssertTrue(isOnScreen(app, answer), "the other answer is off the screen, at \(answer.frame)")
        keep(app, "asked-and-no")
        leaveBoard(app)
        XCTAssertEqual(row(app).label, "Got an idea?", "the row still has news")
    }

    /// An answer that comes while the board is open is below the screen, so nobody has read it.
    func testAnAnswerThatComesLateIsNewsUntilItIsRead() {
        let app = launch("answers-late")
        XCTAssertEqual(row(app).label, "Got an idea?", "there's news before the answer")
        row(app).tap()
        let answer = app.staticTexts["No. The heart already keeps the ones you like."]
        XCTAssertTrue(answer.waitForExistence(timeout: 10))
        sleep(2)
        XCTAssertTrue(app.staticTexts["Yours"].isHittable, "the page moved by itself")
        // An iPad has room for all of it, so there the answer is read as it comes.
        let wasRead = isOnScreen(app, answer)
        leaveBoard(app)
        XCTAssertEqual(!reading(app, "There's an answer").exists, wasRead, "an answer nobody saw isn't news")
        guard !wasRead else { return }
        row(app).tap()
        XCTAssertTrue(answer.waitForExistence(timeout: 10))
        sleep(2)
        XCTAssertTrue(isOnScreen(app, answer), "the answer is off the screen, at \(answer.frame)")
        leaveBoard(app)
        XCTAssertEqual(row(app).label, "Got an idea?", "the row still has news")
    }

    /// A tap on the status bar goes up to the paper, and the drawings that come after it leave the page there.
    func testDrawingsThatComeLateNeverPullThePageBack() throws {
        let app = launch("under-drawings")
        row(app).tap()
        let answer = app.staticTexts["It's in the newest version. Update the app to get it."]
        XCTAssertTrue(answer.waitForExistence(timeout: 10))
        sleep(1)
        XCTAssertTrue(isOnScreen(app, answer), "the board didn't start at the answer")
        let first = app.staticTexts["Yours"]
        // An iPad can show the whole board at once, with nothing to pull back.
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad && first.isHittable, "the board fits this screen")
        XCTAssertFalse(first.isHittable, "the board didn't start further down")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0)).withOffset(CGVector(dx: 0, dy: 12)).tap()
        sleep(1)
        XCTAssertTrue(first.isHittable, "a tap on the status bar didn't go to the top")
        sleep(7)
        XCTAssertTrue(first.isHittable, "a drawing pulled the page back down")
    }

    /// The drawings above it come six seconds after the board opens. One is wide and one never comes.
    func testDrawingsThatComeLateLeaveTheAnswerOnScreen() {
        defer { XCUIDevice.shared.orientation = .portrait }
        for (size, side) in [(nil, .portrait), ("UICTContentSizeCategoryAccessibilityXXXL", .portrait), (nil, .landscapeLeft)] as [(String?, UIDeviceOrientation)] {
            XCUIDevice.shared.orientation = side
            let which = size != nil ? "largest" : side == .portrait ? "default" : "sideways"
            let app = launch("under-drawings", size: size)
            for _ in 0..<6 where !row(app).isHittable { app.swipeUp(velocity: .slow) }
            row(app).tap()
            let answer = app.staticTexts["It's in the newest version. Update the app to get it."]
            XCTAssertTrue(answer.waitForExistence(timeout: 10))
            sleep(1)
            let before = answer.frame
            sleep(8)
            XCTAssertTrue(isOnScreen(app, answer), "\(which): the answer is off the screen, at \(answer.frame)")
            if size == nil { XCTAssertEqual(answer.frame.minY, before.minY, accuracy: 1, "\(which): the answer moved as the drawings came") }
            keep(app, "under-drawings-\(which)")
        }
    }

    /// A finished idea colours in from its drawing, and with Reduce Motion it's there in full from the first moment.
    func testAFinishedIdeaDoesNotColourInUnderReduceMotion() {
        /// Whether the timer lost its red at any moment in the three seconds after the row was pressed.
        func colouredIn(reduceMotion: Bool) -> Bool {
            let app = launch("arrived", reduceMotion: reduceMotion)
            defer { app.terminate() }
            let timer = reading(app, "Kitchen timer").frame
            // The middle of its red ring, which is blank paper in the drawing.
            let ring = CGPoint(x: timer.midX - min(timer.width, timer.height) * 0.385, y: timer.midY)
            XCTAssertTrue(Self.isRed(XCUIScreen.main.screenshot().image, at: ring), "the timer isn't red to begin with")
            row(app).tap()
            var lost = false
            let end = Date(timeIntervalSinceNow: 3)
            repeat { if !Self.isRed(XCUIScreen.main.screenshot().image, at: ring) { lost = true } } while Date() < end
            XCTAssertTrue(reading(app, "Your idea").waitForExistence(timeout: 10), "the frame isn't under the timer")
            XCTAssertTrue(Self.isRed(XCUIScreen.main.screenshot().image, at: ring), "the timer never got its colour back")
            return lost
        }
        XCTAssertFalse(colouredIn(reduceMotion: true), "it coloured in with Reduce Motion on")
        // Without it the drawing shows for two seconds. A slow simulator can miss that, so it gets three tries.
        XCTAssertTrue((0..<3).contains { _ in colouredIn(reduceMotion: false) }, "the drawing never shows, so this test can't see it")
    }

    private static func isRed(_ image: UIImage, at point: CGPoint) -> Bool {
        let pixel = CGRect(x: point.x * image.scale, y: point.y * image.scale, width: 1, height: 1)
        var rgba = [UInt8](repeating: 0, count: 4)
        guard let cut = image.cgImage?.cropping(to: pixel),
              let context = CGContext(data: &rgba, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        context.draw(cut, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Int(rgba[0]) - Int(rgba[1]) > 100
    }

    func testYourIdeaIsFramedOnlyWhenYouAreTakenToIt() {
        let app = launch("arrived")
        row(app).tap()
        let frame = reading(app, "a timer on each step so i stop burning the garlic, Your idea")
        XCTAssertTrue(frame.waitForExistence(timeout: 10), "the frame isn't under the timer")
        XCTAssertEqual(row(app).label, "Got an idea?", "the row still has news")
        // Time to read it, then to have left it.
        sleep(1)
        row(app).tap()
        XCTAssertTrue(app.staticTexts["New in Weeknights"].waitForExistence(timeout: 10))
        sleep(3)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(row(app).waitForExistence(timeout: 10))
        XCTAssertFalse(frame.exists, "the frame came back by itself")
        row(app).tap()
        press(app, "Show me")
        XCTAssertTrue(frame.waitForExistence(timeout: 10), "\"Show me\" doesn't show it")
    }

    /// The recipe in one tab and the row in another, as in most apps. The recipe has been open once, and isn't in front.
    private func launchBehind(_ side: String, _ more: [String] = []) -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["-theme", "pearl", "-scheme", "light", "-ideas", side, "-crowd", "three", "-tabs", "1"] + more
        app.launch()
        XCTAssertTrue(reading(app, "Kitchen timer").waitForExistence(timeout: 20), "the recipe didn't open")
        open(app, tab: "You")
        XCTAssertTrue(row(app).waitForExistence(timeout: 10), "no \"Got an idea?\"")
        return app
    }

    private func open(_ app: XCUIApplication, tab: String) { app.buttons[tab].firstMatch.tap() }

    /// On its side the page is another layout, which puts up its own caption and takes the old one away.
    private func assertStaysThroughATurn(_ app: XCUIApplication, _ words: XCUIElement, _ name: String) {
        sleep(3)
        XCTAssertTrue(words.exists, "\(name) went while somebody was looking at it")
        for side in [UIDeviceOrientation.landscapeLeft, .portrait] {
            XCUIDevice.shared.orientation = side
            sleep(4)
            XCTAssertTrue(words.exists, "\(name) went when the phone turned")
            XCTAssertTrue(app.frame.contains(words.frame), "\(name) is off the screen: \(words.frame) in \(app.frame)")
            keep(app, "\(name)-\(side == .portrait ? "upright" : "on-its-side")")
        }
    }

    func testShowMeLandsInATabThatIsNotInFront() {
        let app = launchBehind("arrived")
        let frame = reading(app, "a timer on each step so i stop burning the garlic, Your idea")
        XCTAssertTrue(reading(app, "It's in").waitForExistence(timeout: 10), "the row has no news")
        row(app).tap()
        XCTAssertTrue(frame.waitForExistence(timeout: 10), "the frame isn't under the timer")
        assertStaysThroughATurn(app, frame, "your-idea")
        open(app, tab: "You")
        sleep(3)
        open(app, tab: "Cook")
        XCTAssertTrue(reading(app, "Kitchen timer").waitForExistence(timeout: 10))
        XCTAssertFalse(frame.exists, "the frame came back by itself")
        open(app, tab: "You")
        row(app).tap()
        press(app, "Show me")
        XCTAssertTrue(frame.waitForExistence(timeout: 10), "\"Show me\" doesn't show it")
        sleep(3)
        XCTAssertTrue(frame.exists, "it went while somebody was looking at it")
    }

    func testANewThingWaitsInATabThatIsNotInFront() {
        // Its page comes once somebody is in the other tab.
        let app = launchBehind("meets", ["-wait", "12"])
        let line = app.staticTexts["New: the timer"]
        row(app).tap()
        XCTAssertTrue(reading(app, "can the steps have a timer").waitForExistence(timeout: 30), "the page never came")
        sleep(2)
        open(app, tab: "Cook")
        XCTAssertTrue(line.waitForExistence(timeout: 10), "nobody is told what's new")
        assertStaysThroughATurn(app, line, "new")
        open(app, tab: "You")
        sleep(3)
        open(app, tab: "Cook")
        XCTAssertTrue(reading(app, "Kitchen timer").waitForExistence(timeout: 10))
        XCTAssertFalse(line.exists, "it says so again")
    }

    func testAVeryLongIdeaIsCutToFit() {
        let app = launchBehind("arrived", ["-long", "1"])
        let frame = reading(app, "Your idea")
        XCTAssertTrue(reading(app, "It's in").waitForExistence(timeout: 10), "the row has no news")
        row(app).tap()
        XCTAssertTrue(frame.waitForExistence(timeout: 10), "the frame isn't under the timer")
        assertStaysThroughATurn(app, frame, "long-idea")
        XCTAssertLessThan(frame.frame.height, 300, "the frame isn't cut")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(4)
        if UIDevice.current.userInterfaceIdiom == .phone { XCTAssertLessThanOrEqual(frame.frame.height, 60, "it doesn't fit a short page") }
    }

    /// A page that scrolls has room for anything, so only the cut keeps it short.
    func testAVeryLongIdeaIsCutOnAPageThatScrolls() {
        let app = launch("arrived", isLong: true)
        row(app).tap()
        let frame = reading(app, "Your idea")
        XCTAssertTrue(frame.waitForExistence(timeout: 10), "the frame isn't under the timer")
        sleep(2)
        XCTAssertLessThan(frame.frame.height, 300, "the frame isn't cut")
        keep(app, "long-idea-scrolling")
    }

    func testTakingEverythingBackAsksOnceMoreAndEmptiesIt() {
        let app = launch("sends")
        row(app).tap()
        press(app, "Take back my ideas")
        press(app, "Take them back")
        XCTAssertTrue(app.staticTexts["Yours"].waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Take back my ideas"].exists)
    }

    /// Each kind of page, at the default size and the largest, in light and dark.
    func testEveryPagePassesTheAccessibilityAudit() throws {
        for side in ["asked", "wants", "arrived", "no"] {
            for (size, scheme) in [(nil, "light"), ("UICTContentSizeCategoryAccessibilityXXXL", "dark")] as [(String?, String)] {
                let name = "\(side)-\(size == nil ? "default" : "largest")-\(scheme)"
                let app = launch(side, size: size, scheme: scheme)
                row(app).tap()
                // Past the colouring in, so nothing is read half faded.
                sleep(4)
                keep(app, "audit-\(name)")
                ComponentClaimTests.auditing(name) { try app.ouroAccessibilityAudit(excuse: { Self.isLegibleRow($0) }) }
                let feel = OuroFeel(app)
                // At the largest size the new thing fills the page, with no button on screen to measure.
                if size == nil || side != "arrived" { feel.expect(feel.targetsBigEnough()) }
                if size == nil { feel.expect(feel.look()) }
            }
        }
    }

    /// On an iPad the audit takes the row's near-black words, a few letters in 992 points of white, for faint ones. They
    /// are let off only when their own picture measures 4.5:1 or more, and only at the default text size: at the largest,
    /// the light bulb would fall in the part measured.
    private static func isLegibleRow(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
        guard issue.auditType == .contrast, let row = issue.element, row.label == "Got an idea?", row.frame.width > 600, row.frame.height <= 50 else { return false }
        let picture = row.screenshot().image
        // Past the light bulb and short of the chevron, which are grey: what's left is the words.
        let contrast = ComponentClaimTests.inkContrast(picture, in: CGRect(x: 24, y: 0, width: 160, height: picture.size.height))
        print("[ideas-row] \"\(row.label)\" measures \(contrast):1")
        return contrast >= 4.5
    }
}
