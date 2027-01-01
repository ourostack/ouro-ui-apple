/// The genres of jank Ouro Feel first checked, each with what good feels like. A check's ``FeelResult/check`` is its
/// genre's name, so a report groups by genre. This list is closed (a public enum gains no case without breaking the
/// apps that switch over it); every genre is also a ``FeelCheck``, and a check added since lives only there, under the
/// ``FeelPrinciple`` it holds (docs/ouro-feel/README.md, "Add a check").
///
/// Where they came from. The first ten are the genres Ari named (2026-11-05: "backwards nav must always be easy! we
/// must fix all these genres of jank"); flicker, stray input and navigation that fights you are the ones Gatefold
/// build 20 showed (Ari, 2026-11-07: "literally spazzes! and fucked my location with accidental navigation"); hitches
/// is a measure beside them. Gatefold build 39 widened inside the window to what you read (Ari, 2026-11-15: the running
/// header over the first line, the text column off the side, controls over the status bar).
public enum FeelGenre: String, CaseIterable, Codable, Sendable {
    case wayBack = "the way back"
    case overlayDismissal = "overlay dismissal"
    case insideWindow = "inside the window"
    case tapLanding = "tap landing"
    case doubleDraw = "double-draw"
    case jumpAfterLanding = "jump after landing"
    case chrome = "late or lingering chrome"
    case snap = "snap with no transition"
    case settleTime = "settle time"
    case placeStability = "place stability"
    case flicker
    case strayInput = "place kept through stray input"
    case navigationFight = "navigation that fights you"
    case hitches

    /// One line: what good feels like.
    public var good: String {
        switch self {
        case .wayBack: "Every screen you reach has a visible way back and a gesture back, and both return you where you were."
        case .overlayDismissal: "Every sidebar, popover and menu goes away with a tap outside it, and once you pick something in it."
        case .insideWindow: "Every control and what you read sits wholly inside the window, in every orientation and after turning the device and back; no header, bar or control covers the text or sits under the status bar."
        case .tapLanding: "One tap anywhere on a control works, every time, with no second try."
        case .doubleDraw: "Each piece of content is on screen once; nothing shows a ghost copy mid-transition."
        case .jumpAfterLanding: "Once something lands it stays put; nothing nudges it afterwards."
        case .chrome: "Bars and controls hand over in one beat: never two states at once, never a blank between them."
        case .snap: "Things that move travel there; nothing teleports across the screen."
        case .settleTime: "The screen comes to rest promptly after you act."
        case .placeStability: "Reopen, relaunch or turn the device and you are exactly where you were."
        case .flicker: "Each thing changes once on its way to where it ends; nothing flips back and forth before it settles, and with no input nothing changes at all."
        case .strayInput: "A stray tap (the middle, the top edge), an edge swipe that goes nowhere, a swipe across and back, dismissing a sheet or leaving the app never moves your place."
        case .navigationFight: "After you move, your place stays where you put it: no late restore, re-sent jump or sync landing moves it again."
        case .hitches: "Motion runs at the display's pace with no visible stall."
        }
    }

    /// The principle this genre holds.
    public var principle: FeelPrinciple {
        switch self {
        case .wayBack, .overlayDismissal, .tapLanding: .intent
        case .placeStability, .strayInput, .navigationFight: .place
        case .insideWindow: .canvas
        case .doubleDraw, .jumpAfterLanding, .chrome, .snap, .settleTime, .flicker, .hitches: .motion
        }
    }

    /// The calls that run this genre's checks, as a test writes them.
    public var calls: [String] {
        switch self {
        case .wayBack: ["feel.wayBack(from:follow:depth:)"]
        case .overlayDismissal: ["feel.overlays(_:)"]
        case .insideWindow: ["feel.insideWindow(poses:also:)", "feel.uncovered(by:content:within:poses:)"]
        case .tapLanding: ["feel.tapLanding(on:trials:spots:title:rowToggles:baseline:rapid:rapidBaseline:)", "feel.osBaseline(rapid:)"]
        case .doubleDraw: ["film.doubleDraws(of:)"]
        case .jumpAfterLanding: ["film.jumps(of:rest:limit:)", "feel.screenFilm(...).revealHolds(cover:until:)"]
        case .chrome: ["film.chrome(from:to:grace:)"]
        case .snap: ["film.snaps(of:distance:appearing:)"]
        case .settleTime: ["film.settles(_:within:)"]
        case .placeStability: ["feel.place(across:read:)"]
        case .flicker: ["film.flickers(of:within:changes:)", "feel.screenFilm(...).flickers(within:states:)", "feel.stillWhileIdle(for:watch:poses:)"]
        case .strayInput: ["feel.placeHeld(across:reads:between:read:)"]
        case .navigationFight: ["feel.placeFights(_:reads:hold:between:read:)"]
        case .hitches: ["FeelHitches.analyze(timestamps:refresh:)", "film.hitches()", "feel.measureHitches(in:)"]
        }
    }
}

/// One of the few promises every Ouro Feel check holds an app to. A principle is the reason; its checks are how it is
/// held, and the set under each grows whenever a report shows jank no check caught. A new check names the principle
/// it serves; a principle is added only when a report breaks a promise none of these make.
public struct FeelPrinciple: Hashable, Codable, Sendable {
    /// A short, stable name for code and data ("intent").
    public let id: String
    /// The principle, in a few words.
    public let name: String
    /// One line: the promise.
    public let promise: String

    public init(id: String, name: String, promise: String) {
        self.id = id
        self.name = name
        self.promise = promise
    }

    public static let intent = FeelPrinciple(
        id: "intent", name: "your intent is the unit",
        promise: "What you meant takes one go: one tap lands, one tap finishes what it started, and every way in has a way back out.")
    public static let place = FeelPrinciple(
        id: "place", name: "your place is yours",
        promise: "Where you are reading or working stays put through relaunches, turns, stray touches and late replies.")
    public static let canvas = FeelPrinciple(
        id: "canvas", name: "the content is the canvas",
        promise: "What you read fills its space and stays there: inside the window, still on every axis it doesn't scroll, and never covered or crowded out by chrome.")
    /// Posture changes re-lay out in place. From the Gatefold jank hunt, 2026-11-27 (ourostack/gatefold#646, #647,
    /// #649): a Duo held like a book laid out as tabletop, and a layout outlived the posture that made it. A turn that
    /// loses the place breaks place's promise, which already names turns.
    public static let posture = FeelPrinciple(
        id: "posture", name: "posture changes re-lay out in place",
        promise: "When the device turns, folds or unfolds, the screen lays out as if it had launched that way: nothing lingers from the old shape, and nothing runs across the fold.")
    public static let motion = FeelPrinciple(
        id: "motion", name: "motion and chrome never surprise",
        promise: "Nothing moves unbidden: things move once, on purpose, at the display's pace, and the screen only ever shows where it was or where it is going. No ghost, no jump, no snap, no flicker, no stall.")

    /// Every principle, in the order the guide gives them.
    public static let all: [FeelPrinciple] = [intent, place, canvas, posture, motion]

    /// This principle's checks, in ``FeelCheck/all`` order.
    public var checks: [FeelCheck] { FeelCheck.all.filter { $0.principle == self } }

    /// Principles are the same when their ids are, so rewording a promise never splits one in two.
    public static func == (a: FeelPrinciple, b: FeelPrinciple) -> Bool { a.id == b.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// One check Ouro Feel runs: its name (the ``FeelResult/check`` its reports carry), what good feels like, the
/// principle it holds and the calls that run it. The set is open: adding a check is a `static let` here, a line in
/// ``all`` and the rest of the guide's "Add a check", never a breaking change.
public struct FeelCheck: Hashable, Codable, Sendable {
    public let name: String
    public let good: String
    public let principle: FeelPrinciple
    public let calls: [String]
    /// For a check every app should run that ``OuroFeel/look(on:floating:)`` can't run for it: where the call goes, and the
    /// line. Ouro UI's daily sweep names each app whose tests lack the call and gives it this.
    public let everyApp: String?

    public init(name: String, good: String, principle: FeelPrinciple, calls: [String]) {
        self.init(name: name, good: good, principle: principle, calls: calls, everyApp: nil)
    }

    public init(name: String, good: String, principle: FeelPrinciple, calls: [String], everyApp: String?) {
        self.name = name
        self.good = good
        self.principle = principle
        self.calls = calls
        self.everyApp = everyApp
    }

    public init(_ genre: FeelGenre) {
        self.init(name: genre.rawValue, good: genre.good, principle: genre.principle, calls: genre.calls)
    }

    /// Checks are the same when their names are (the name every report carries), whatever their wording.
    public static func == (a: FeelCheck, b: FeelCheck) -> Bool { a.name == b.name }
    public func hash(into hasher: inout Hasher) { hasher.combine(name) }

    /// Viewport holds still. From Gatefold, 2026-11-27: the reading page could be dragged sideways, cutting off the
    /// text's left edge (Ari: "being able to mess with viewport is very much something ouro feel should be catching").
    public static let viewportHolds = FeelCheck(
        name: "viewport holds still",
        good: "Nothing pans on an axis it doesn't scroll, and no content is wider or taller than its viewport on an axis that is fixed, in every pose.",
        principle: .canvas, calls: ["feel.viewportHolds(scrolling:poses:)"])

    /// Chrome floats over content. From Gatefold, 2026-11-27: a Liquid Glass "start from the beginning" pill shrank
    /// the reading area and hid its last lines, instead of floating over the text.
    public static let chromeFloats = FeelCheck(
        name: "chrome floats over content",
        good: "Glass and overlays float over the content: it runs underneath them, never shrinks or is cropped to make room, and its end can always be brought clear of them.",
        principle: .canvas, calls: ["feel.chromeFloats(_:over:content:toEnd:poses:)"])

    /// One action finishes the intent. From Gatefold, 2026-11-27: opening a book that was not downloaded downloaded
    /// it and stopped; it took a second tap to open.
    public static let finishesIntent = FeelCheck(
        name: "one action finishes the intent",
        good: "A tap that starts slow work (a download, a load, a sign-in) finishes what you asked for when the work is done; you never tap it twice.",
        principle: .intent, calls: ["feel.finishesIntent(_:opens:within:quiet:)", "feel.finishesIntent(_:named:within:quiet:done:)"])

    /// Content clears the fold. From Gatefold, 2026-11-27 (ourostack/gatefold#646): a Duo half-open like a book laid
    /// the page out as one column straight across the fold.
    public static let clearsTheFold = FeelCheck(
        name: "content clears the fold",
        good: "In every fold posture nothing you read runs across the fold, and a device held open like a book shows a page on each side of it.",
        principle: .posture, calls: ["feel.clearsTheFold(_:content:within:spread:posture:)", "feel.clearsTheFold(at:content:within:spread:posture:)"])

    /// A turn lays out like a fresh launch. From Gatefold, 2026-11-27 (ourostack/gatefold#647): opening a Duo flat
    /// after book posture kept the tabletop layout for 10 s and more.
    public static let laysOutFresh = FeelCheck(
        name: "a turn lays out like a fresh launch",
        good: "A few seconds after the device turns, folds or unfolds, the screen is laid out as a fresh launch in that posture lays it out: nothing lingers, nothing is missing.",
        principle: .posture, calls: ["feel.laysOutFresh(after:within:keys:ignoring:reopen:)", "feel.laysOutFresh(named:within:keys:ignoring:reopen:change:)"])

    /// Your place survives a turn. From Gatefold, 2026-11-27 (ourostack/gatefold#650): in scroll mode, a turn after a
    /// scroll went back to the previous turn's place.
    public static let placeSurvivesTurns = FeelCheck(
        name: "your place survives a turn",
        good: "After a turn, the first words on screen are within a line of the first words before it, however you scrolled since the last turn.",
        principle: .place, calls: ["feel.placeSurvivesTurns(_:within:line:between:read:)"])

    /// What you asked for lands in clear view. From Gatefold, 2026-11-27 (ourostack/gatefold#652): a search hit landed
    /// under the "Back to where you were" pill.
    public static let landsInClearView = FeelCheck(
        name: "what you asked for lands in clear view",
        good: "A jump's target (a search hit, a linked passage, a chosen chapter) lands wholly inside the window and under no chrome.",
        principle: .canvas, calls: ["feel.landsInClearView(_:chrome:over:within:jump:)"])

    /// A notice gets out of the way. From Gatefold, 2026-11-27 (ourostack/gatefold#654): the re-sign-in notice
    /// covered the first line of every page, through page turns.
    public static let noticeGivesWay = FeelCheck(
        name: "a notice gets out of the way",
        good: "A banner or notice never stays over what you read: the content makes room for it, or it goes once you act or wait.",
        principle: .canvas, calls: ["feel.noticeGivesWay(_:content:within:after:then:)"])

    /// A jump lands on its own, on time. From Gatefold, 2026-11-27 (ourostack/gatefold#651): Contents, search and
    /// scrubber jumps held the old page for 4 to 8 s, and on the iPhone and the Duo's cover landed only at the next tap.
    public static let landsOnItsOwn = FeelCheck(
        name: "a jump lands on its own, on time",
        good: "A jump (a contents entry, a search hit, a scrubber drop) lands on its target within its budget, with no further tap.",
        principle: .intent, calls: ["feel.landsOnItsOwn(_:on:budget:within:nudge:)", "feel.landsOnItsOwn(named:budget:within:nudge:jump:landed:)"])

    /// Every target is big enough to hit. From the Gatefold jank hunt's notes, 2026-11-27: a dump of the Duo's reader
    /// showed its close button 14 by 14 points, not confirmed as a real tap-size problem.
    public static let targetsBigEnough = FeelCheck(
        name: "every target is big enough to hit",
        good: "Every button, link and tab is at least the platform's default control size (44 by 44 points on iOS), so a tap lands where you aim.",
        principle: .intent, calls: ["feel.targetsBigEnough(minimum:ignoring:poses:)"])

    /// Words keep a margin from the screen's sides. From a page of Ari's, 2026-12-22 (ourostack/ouro-ui#6922): its text
    /// ran along the edge of the phone.
    public static let wordsKeepMargin = FeelCheck(
        name: "words keep a margin from the sides",
        good: "Text never runs along the edge of the screen: it keeps at least 16 points from each side, in every orientation.",
        principle: .canvas, calls: ["feel.wordsKeepMargin(on:minimum:ignoring:poses:)"])

    /// Words are for people, never a value the program meant for itself. A miss Ari spotted by eye: a screen that said
    /// `CancellationError`.
    public static let wordsAreForPeople = FeelCheck(
        name: "words are for people",
        good: "No screen shows what the program calls something: an error reads as what went wrong and what to do, never CancellationError or Error Domain.",
        principle: .canvas, calls: ["feel.wordsAreForPeople(on:ignoring:)"])

    /// The screen shows only the before, the after or a veil. From Gatefold, 2026-11-27 (ourostack/gatefold#648,
    /// #649): turns went through stretched, tiny and doubled frames.
    public static let beforeAfterOrVeil = FeelCheck(
        name: "the screen shows only the before, the after or a veil",
        good: "Through a turn or a jump the screen rests only on the old view, the new one or a veil (a blank, or the old view dimmed): never a stretched, squeezed, shrunken or blended picture, a band, or another page.",
        principle: .motion, calls: ["feel.beforeAfterOrVeil(_:veils:settle:)", "film.beforeAfterOrVeil(veils:later:uniform:stable:merge:run:)"])

    /// Content keeps clear of the chrome. From Poopalz on an iPhone Duo's cover screen, 2026-12-22: the clock over the
    /// title bar, rows under the rail of tabs, and the + on a heading, all in the pictures of a tour that passed.
    public static let clearOfChrome = FeelCheck(
        name: "content keeps clear of the chrome",
        good: "No words and no control sit under the clock, a Mac window's close button, a rail of tabs or a floating button, on any screen shape; the check finds the chrome itself.",
        principle: .canvas, calls: ["feel.clearOfChrome(on:ignoring:poses:)"])

    /// Words are whole. From the same report, 2026-12-22: Ouro Feel had no check for text cut short.
    public static let wordsAreWhole = FeelCheck(
        name: "words are whole",
        good: "No text on screen is cut short with an ellipsis its own words don't have.",
        principle: .canvas, calls: ["feel.wordsAreWhole(on:ignoring:poses:)"])

    /// A page opens on whole lines. From Poopalz's send page on a shut iPhone Duo (2026-12-27, ouro-ui-apple#562).
    public static let opensOnWholeLines = FeelCheck(
        name: "a page opens on whole lines",
        good: "A page that all but fits above a button that stays put never opens with its last line sliced through its letters.",
        principle: .canvas, calls: ["feel.opensOnWholeLines(on:)"])

    /// An app says only what it knows. From Housesitter, 2026-12-27 (ouro-ui-apple#666): until a Mac answered, its owner read
    /// that only its owner could see its screen.
    public static let saysOnlyWhatItKnows = FeelCheck(
        name: "an app says only what it knows",
        good: "Until something from outside has answered, the screen says it is still finding out, or what was last known and when: never a \"no\", a \"none\" or a button that the answer takes back.",
        principle: .canvas, calls: ["feel.saysOnlyWhatItKnows(when:ignoring:answers:)"],
        everyApp: "On a screen opened with its answers held back: `feel.record(feel.saysOnlyWhatItKnows(when: \"a first launch\") { letTheAnswersIn() })`")

    /// Rows keep one rhythm. From a recipe of Spoonjoy's, 2026-10-11: an ingredient that wrapped sat closer to its
    /// neighbours than the rest.
    public static let rowsKeepRhythm = FeelCheck(
        name: "rows keep one rhythm",
        good: "From one row's words to the next is the same distance all the way down a list, whether they wrap or not.",
        principle: .canvas, calls: ["feel.rowsKeepRhythm(prefix:)"])

    /// What you send shows. From Tandem, 2026-11-25: a long message left its room in the list blank.
    public static let sentWordsShow = FeelCheck(
        name: "what you send shows",
        good: "Words you just sent or saved are drawn on screen within a second, top to bottom, not only given room.",
        principle: .canvas, calls: ["feel.sentWordsShow(_:within:)"])

    /// No loose letters in a bar. From Anyhoo's reader, 2026-12-27: bits of the book's words showed between the pieces of
    /// its bar in scroll mode.
    public static let noLooseLetters = FeelCheck(
        name: "no loose letters in a bar",
        good: "Words that scroll behind a floating bar never show in bits between its pieces.",
        principle: .canvas, calls: ["feel.noLooseLetters(between:)"])

    /// A list shows its rows, never a blank. From Ari's recording of a chat that opened blank (2026-12-24).
    public static let listStaysFilled = FeelCheck(
        name: "a list stays filled",
        good: "A list opens showing its rows and never rests past the last of them, on opening, after a jump and as the keyboard comes and goes.",
        principle: .canvas, calls: ["feel.listStaysFilled(_:for:during:)"])

    /// What scrolls under a bar runs to both sides. From the same recording: the bar's blur stopped short of the clock.
    public static let listReachesTheSides = FeelCheck(
        name: "a list reaches both sides",
        good: "What scrolls under a bar runs as wide as the bar, so the bar's blur never stops partway across.",
        principle: .canvas, calls: ["feel.listReachesTheSides(_:)"])

    /// The keyboard can be put away. From the same recording: dragging the messages moved the sheet, not the keyboard.
    public static let keyboardHasAWayDown = FeelCheck(
        name: "the keyboard has a way down",
        good: "Once the keyboard is up, a button you can see or a drag down what you are reading puts it away.",
        principle: .intent, calls: ["feel.keyboardHasAWayDown(in:)"])

    /// The clock and battery can be read. From Ari's recording of Poopalz's clock turning black on brown (2026-12-24).
    public static let clockStaysReadable = FeelCheck(
        name: "the clock stays readable",
        good: "The clock and battery stand out from what the app paints behind them, at rest and while the page scrolls.",
        principle: .motion, calls: ["feel.clockStaysReadable(scrolling:swipes:)"])

    /// Curves meet smoothly. From Poopalz's teardrop, with a corner where its sides left its circle (Ari, 2026-12-25).
    public static let curvesMeetSmoothly = FeelCheck(
        name: "curves meet smoothly",
        good: "Where a shape the app draws runs into or out of a curve, it carries straight on or turns a corner anyone can see was meant.",
        principle: .canvas, calls: ["FeelOutline.check(_:named:)"])

    /// Nothing opens unasked. From the news sheet Poopalz showed at launch (Ari, 2026-12-25).
    public static let nothingOpensUnasked = FeelCheck(
        name: "nothing opens unasked",
        good: "Until you do something, nothing opens over your screen: no sheet, alert, card or iOS question at launch, after an update or on a timer.",
        principle: .intent, calls: ["feel.nothingOpensUnasked(for:ignoring:)"],
        everyApp: "Straight after `app.launch()`: `feel.expect(feel.nothingOpensUnasked())`")

    /// A page stays until you close it. From Poopalz's "How was it?", which closed itself after one answer (Ari, 2026-12-26).
    public static let pageStaysOpen = FeelCheck(
        name: "a page stays until you close it",
        good: "Picking an answer never closes the page it is on or moves you to another: it stays until you close it or press something that finishes it.",
        principle: .intent, calls: ["feel.staysOpen(afterPicking:with:for:)"])

    /// A sheet sits even. From Poopalz's news sheet on a shut iPhone Duo (2026-12-25, ouro-ui-apple#498).
    public static let sheetSitsEven = FeelCheck(
        name: "a sheet sits even",
        good: "A sheet below the clock leaves the same room on both sides of what is in it, on a shut iPhone Duo too.",
        principle: .canvas, calls: ["feel.sheetSitsEven()"])

    /// A sheet shows a way out. From Poopalz's send sheet (2026-12-25).
    public static let sheetShowsAWayOut = FeelCheck(
        name: "a sheet shows a way out",
        good: "With a sheet open you can see how to leave it: a grabber, or a button that says Close, Cancel or Done.",
        principle: .intent, calls: ["feel.sheetShowsAWayOut()"])

    /// A tapped notification opens what it is about. From Housesitter, which iOS 27 closed on the tap (2026-12-27, ouro-ui-apple#664).
    public static let notificationOpens = FeelCheck(
        name: "a tapped notification opens what it is about",
        good: "Tapping a notification opens the app on what it told you about, whether the app was closed or in the background, and the app stays open.",
        principle: .intent, calls: ["feel.notificationOpens(in:payload:landing:leave:)"])

    /// A movement carries on when interrupted. From Ari, 2026-12-27, about Smooth's motion tests.
    public static let movementCarriesOn = FeelCheck(
        name: "a movement carries on when interrupted",
        good: "Change your mind halfway and what is moving goes on from where it is: it never jumps, or stops and starts again.",
        principle: .motion, calls: ["feel.keepsMoving(_:whenPressing:_:)"],
        everyApp: "For each panel, drawer or card that moves: `feel.expect(feel.keepsMoving(\"drawer\", whenPressing: \"drawer.close\") { app.buttons[\"drawer.open\"].tap() })`")

    /// Nothing jumps and comes back. From Poopalz (2026-12-27, ouro-ui-apple#631).
    public static let nothingJumpsAndComesBack = FeelCheck(
        name: "nothing jumps and comes back",
        good: "While a tap is handled, what you didn't touch stays where it is: nothing makes room for a moment and takes it back.",
        principle: .motion, calls: ["feel.nothingJumpsAndComesBack(for:ignoring:during:)", "film.nothingJumpsAndComesBack(limit:ignoring:tabs:)"])

    /// One picture moves on to the next. From the poo in Poopalz's wheel, who hard cut to another (2026-12-29).
    public static let picturesMoveOn = FeelCheck(
        name: "one picture moves on to the next",
        good: "Change what a picture shows and it moves or fades into the next: it never is one thing in this frame and another in the next.",
        principle: .motion, calls: ["feel.picturesMoveOn(for:takes:during:)", "feel.picturesMoveOn()"],
        everyApp: "Where a picture becomes another and the page stays, with the recorder in the app: `feel.expect(feel.picturesMoveOn())` turns a wheel, a picker or a set of pages, and `feel.expect(feel.picturesMoveOn(takes: 3) { app.buttons[\"Next\"].tap() })` watches a tap. The first passes without judging anything where nothing can be turned. If the app has no such picture, write `// No feel.picturesMoveOn: <reason>` instead")

    /// What you're typing survives a new shape. From Spoonjoy, 2026-12-28 (ouro-ui-apple#694): opening an iPhone Duo with the
    /// caret in Search quit the app.
    public static let typingSurvives = FeelCheck(
        name: "what you're typing survives a new shape",
        good: "Open, shut or turn the device in the middle of a word and the app is still running, with your words, and the caret where it was.",
        principle: .place, calls: ["feel.typingSurvives(_:in:typing:appHasKeys:)"])

    /// There's a way to send an idea. From Spoonjoy and Anyhoo, 2026-12-28 (ouro-ui-apple#661).
    public static let hasAWayToSendAnIdea = FeelCheck(
        name: "there's a way to send an idea",
        good: "Where the app keeps its help or settings, one press from where it opens, you can send an idea.",
        principle: .intent, calls: ["feel.hasAWayToSendAnIdea(through:called:)"],
        everyApp: "Where the app opens, naming what you press to reach its help or settings: `feel.record(feel.hasAWayToSendAnIdea(through: [\"Settings\"]))`")

    /// Every check: the genres first, then each added since, in the order they came.
    public static let all: [FeelCheck] = FeelGenre.allCases.map(FeelCheck.init) + [
        viewportHolds, chromeFloats, finishesIntent,
        clearsTheFold, laysOutFresh, placeSurvivesTurns, landsInClearView, noticeGivesWay, landsOnItsOwn, targetsBigEnough,
        beforeAfterOrVeil, wordsKeepMargin, wordsAreForPeople, clearOfChrome, wordsAreWhole,
        rowsKeepRhythm, sentWordsShow, noLooseLetters,
        listStaysFilled, listReachesTheSides, keyboardHasAWayDown, clockStaysReadable,
        curvesMeetSmoothly, nothingOpensUnasked, sheetSitsEven, sheetShowsAWayOut, pageStaysOpen, opensOnWholeLines,
        movementCarriesOn,
        nothingJumpsAndComesBack, typingSurvives, saysOnlyWhatItKnows, notificationOpens, picturesMoveOn,
        hasAWayToSendAnIdea,
    ]
}
