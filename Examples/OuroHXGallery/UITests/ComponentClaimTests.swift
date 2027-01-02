import OuroHX
import OuroHXTesting
import UIKit
import XCTest

/// Core's HX component claims (`components.claims.json`), proven on the running gallery. Each test names the claims
/// it proves; `Tests/OuroHXTests/ClaimCoverageTests.swift` checks every claim has a proof.
@MainActor
final class ComponentClaimTests: XCTestCase {
    /// Every component page, each registered by its own file under `Pages/` (`GalleryPageClaims`).
    static var pages: [String] { GalleryPageClaims.all.map { $0.page } }
    static let largest = "UICTContentSizeCategoryAccessibilityXXXL"

    override func setUp() { continueAfterFailure = true }
    // Here rather than in a `defer`, which a test stopped by a missing element skips: every later test then ran sideways.
    override func tearDown() async throws { await MainActor.run { XCUIDevice.shared.orientation = .portrait } }

    func launch(_ page: String, open: Bool = true, size: String? = nil, scheme: String = "light", extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        // The gallery ends itself. Ending it is slow through a busy simulator, and once failed after 80 seconds (#383).
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName("bot.ouro.hx.gallery.quit" as CFString), nil, nil, true)
        _ = app.wait(for: .notRunning, timeout: 10)
        app.launchArguments = ["-theme", "pearl", "-page", page, "-open", open ? "1" : "0", "-scheme", scheme] + extra
        if let size { app.launchArguments += ["-UIPreferredContentSizeCategoryName", size] }
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        // Let sheets and toasts finish arriving.
        sleep(2)
        if open { GalleryPageClaims.named(page)?.settle(app) }
        waitForTheScreenToHoldStill(app)
        return app
    }

    /// The first launch on a fresh simulator can still be fading the page in after two seconds, and the audit then
    /// reads its words at part opacity as failing contrast (PR #150's shard 3, 2026-11-15: the buttons page's title and
    /// version line, default size, light, the run's first launch). So the audit waits until two screenshots half a
    /// second apart are the same, for at most `timeout` seconds: a page that never holds still (a blinking caret) is
    /// audited when the time is up, as before.
    ///
    /// It compares screenshots of the screen, not of the app's window: straight after launch on a loaded runner the
    /// window can be missing, and a missing element's screenshot fails the test with nothing to catch (#211).
    func waitForTheScreenToHoldStill(_ app: XCUIApplication, timeout: TimeInterval = 6) {
        _ = app.windows.firstMatch.waitForExistence(timeout: timeout)
        let deadline = Date().addingTimeInterval(timeout)
        var last = XCUIScreen.main.screenshot().pngRepresentation
        while Date() < deadline {
            usleep(500_000)
            let now = XCUIScreen.main.screenshot().pngRepresentation
            if now == last { return }
            last = now
        }
    }

    /// The audit ran out of time and found nothing either way: Xcode's "Audit failed to complete in time" (-56), or
    /// XCTest's own "Timed out while running accessibility audit" (XCTFuture 1000).
    static func auditTimedOut(_ error: NSError) -> Bool {
        (error.domain == "com.apple.xcode.xctest.accessibilityAudit" && error.code == -56)
            || (error.domain == "com.apple.dt.XCTest.XCTFuture" && error.code == 1000)
    }

    /// Runs `audit`, and on a timeout runs it again after a pause, up to three runs in all. A loaded runner timed out
    /// on two pages in a row, then on the sheet page twice running (main, run 43715261672), and the keyboard sheet's
    /// clipped-text audit once (run 43710948223). Every finding and every other error fails at once; only a third
    /// timeout fails as a timeout.
    static func auditing(_ name: String, _ audit: () throws -> Void) {
        for attempt in 1...3 {
            do {
                try audit()
                return
            } catch let error as NSError where auditTimedOut(error) {
                if attempt == 3 { XCTFail("\(name), audited 3 times and timed out each time: \(error)") }
                Thread.sleep(forTimeInterval: 5)
            } catch {
                XCTFail("\(name): \(error)")
                return
            }
        }
    }

    /// A system notification's banner, as SpringBoard shows it over the app, by any name SpringBoard has given it.
    static var systemBanner: XCUIElement {
        XCUIApplication(bundleIdentifier: "com.apple.springboard").descendants(matching: .any)
            .matching(NSPredicate(format: "identifier IN %@", ["NotificationShortLookView", "NotificationCell", "BannerContentView"]))
            .firstMatch
    }

    /// A system banner over the page never reaches the audit (`ouroAccessibilityAudit` waits it out): the gallery sends a
    /// notification of its own when asked (`-banner 1`), shown as a banner over the dark avatars page, where a
    /// simulator's own banner covered the title in an accessibility pass run, and the page's audit still passes. A
    /// simulator that hasn't answered iOS's notification prompt shows it first, and the banner follows the answer.
    func testTheAuditWaitsOutASystemBanner() throws {
        let app = launch("avatars", scheme: "dark", extra: ["-banner", "1"])
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName("bot.ouro.hx.gallery.banner" as CFString), nil, nil, true)
        let allow = springboard.alerts.buttons["Allow"]
        XCTAssertTrue(Self.waitUntil(60) { allow.exists || Self.systemBanner.exists }, "Neither the notification prompt nor the banner showed: \(springboard.debugDescription)")
        if allow.exists { allow.tap() }
        XCTAssertTrue(Self.systemBanner.waitForExistence(timeout: 30), "The gallery's banner never showed: \(springboard.debugDescription)")
        let claims = try XCTUnwrap(GalleryPageClaims.named("avatars"))
        Self.auditing("avatars dark, under a banner") { try app.ouroAccessibilityAudit(excuse: claims.excuse(app)) }
    }

    /// Claims target.touch, name.spoken, text.reflows and contrast.text: Xcode's accessibility audit (hit regions,
    /// descriptions, traits, clipped text, Dynamic Type, contrast) on every component page, at the default and the
    /// largest accessibility text size, in light and dark. Each page's file under `Pages/` says how its audit runs, what
    /// it excuses and why, and what it checks after the audit to prove the excuse hides nothing.
    func testEveryComponentPagePassesTheAccessibilityAudit() throws {
        // `OURO_AUDIT_PAGES=toasts,sheet` (as `TEST_RUNNER_OURO_AUDIT_PAGES` to xcodebuild) audits only those pages.
        let only = ProcessInfo.processInfo.environment["OURO_AUDIT_PAGES"].map { Set($0.split(separator: ",").map(String.init)) }
        // `OURO_AUDIT_SIZES=system` audits at the simulator's own text size only, set with `simctl ui` (the accessibility
        // pass, .github/workflows/accessibility-pass.yml, sets each size from AX1 to AX5, with and without Increase
        // Contrast). Its runs are named "system", so a check meant for the default size alone skips them.
        let system = ProcessInfo.processInfo.environment["OURO_AUDIT_SIZES"] == "system"
        for claims in GalleryPageClaims.all where only?.contains(claims.page) ?? true {
            for variant in claims.auditVariants {
                for size in system ? ["system"] : [nil, Self.largest] {
                    for scheme in ["light", "dark"] {
                        let run = GalleryAuditRun(name: "\(claims.page)\(variant.suffix) \(size ?? "default") \(scheme)", size: size, extra: variant.extra)
                        let app = launch(claims.page, size: system ? nil : size, scheme: scheme, extra: variant.extra)
                        XCTContext.runActivity(named: run.name) { _ in
                            Self.auditing(run.name) { try app.ouroAccessibilityAudit(excuse: claims.excuse(app)) }
                        }
                        claims.afterAudit(app, run)
                    }
                }
            }
        }
    }

    /// Claim target.touch: every button on every component page is at least 44 by 44 points. One accessibility
    /// snapshot per page, the gallery's own controls included; the system's sheet grabber is not ours to size.
    func testEveryControlIs44Points() throws {
        for page in Self.pages {
            let app = launch(page)
            var buttons: [XCUIElementSnapshot] = []
            func walk(_ e: XCUIElementSnapshot) {
                if e.elementType == .button { buttons.append(e) }
                e.children.forEach(walk)
            }
            walk(try app.snapshot())
            XCTAssertFalse(buttons.isEmpty, "\(page): no buttons found")
            for b in buttons where b.label != "Sheet Grabber" {
                // Frames come back in fractional points; 0.01 of slack is rounding, not a smaller target.
                XCTAssertGreaterThanOrEqual(b.frame.height, 43.99, "\(page): \"\(b.label)\" is \(b.frame.height) tall")
                XCTAssertGreaterThanOrEqual(b.frame.width, 43.99, "\(page): \"\(b.label)\" is \(b.frame.width) wide")
            }
        }
    }

    /// Claim name.spoken: VoiceOver finds each control by the name it speaks, as a button, and each title as text.
    func testVoiceOverLabels() {
        for claims in GalleryPageClaims.all {
            let app = launch(claims.page)
            claims.voiceOver(app)
        }
    }

    /// How long a close may take to be reported, on the slowest runner: a toast's own time on screen plus margin. A
    /// fixed 3 s was too short on a busy CI runner, which reported a dismissed toast gone late though its recording
    /// shows it left (#21, 2026-11-05; the rerun passed). Nothing on these pages closes by itself, so only the close
    /// can meet the wait.
    static let closeBudget = OuroToastMetrics.defaultSeconds + 5

    /// Claim dismiss.reachable: the banner, the sheet and a toast each close from their labelled control.
    func testCloseControlsClose() {
        var app = launch("banners")
        app.buttons["Dismiss"].tap()
        XCTAssertTrue(app.staticTexts["Couldn\u{2019}t save"].waitForNonExistence(timeout: Self.closeBudget))
        app = launch("sheet")
        app.buttons["Close"].tap()
        XCTAssertTrue(app.staticTexts["Pick where this recipe lives."].waitForNonExistence(timeout: Self.closeBudget))
        app = launch("toasts")
        ToastsPageClaims.expand(app)
        // Every toast on this page waits to be dismissed, so no timer can meet this wait: only the close can.
        let close = app.buttons.matching(identifier: "Dismiss").allElementsBoundByIndex.first(where: \.isHittable)
        XCTAssertNotNil(close, "a toast's close is reachable")
        close?.tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 2"), object: app.buttons.matching(identifier: "Dismiss"))
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: Self.closeBudget), .completed, "the toast's close dismissed it, and only it")
    }

    /// The contrast between the darkest and lightest pixels in `rect` (points): the words and what is under them.
    /// The 2nd and 98th percentiles, so antialiasing and a stray highlight don't decide it.
    static func inkContrast(_ image: UIImage, in rect: CGRect) -> Double {
        let rows = luminanceRows(image, in: rect)
        return rows.isEmpty ? 0 : contrast(rows.flatMap { $0 })
    }

    /// Claim contrast.text, for the example in an empty field: a field given none showed its label in iOS's own pale grey
    /// (#882), so it is measured as it shows. The kit picks a colour of at least 5:1, or 7:1 under Increase
    /// Contrast; drawing thin letters can cost a little of it.
    @MainActor static func checkPlaceholder(of field: XCUIElement, in app: XCUIApplication, _ name: String, promised: Double = 5) {
        guard field.exists else { return XCTFail("\(name): no empty field to read the placeholder of") }
        let window = app.windows.firstMatch.frame
        func shows() -> Bool { field.frame.minY > window.minY + 100 && field.frame.maxY < window.maxY - 40 }
        for _ in 0..<8 where !shows() { app.swipeUp(velocity: .slow) }
        guard shows() else { return XCTFail("\(name): \(field.label) never scrolled into view, at \(field.frame)") }
        let ratio = faintestInkContrast(app.windows.firstMatch.screenshot().image, in: field.frame)
        print("PLACEHOLDER \(name) | \(field.label) | \(String(format: "%.2f", ratio)):1")
        XCTAssertGreaterThanOrEqual(ratio, promised - 0.2, "\(name): the placeholder of \(field.label) reads at \(ratio):1")
    }

    /// Claim contrast.text: the example in every kind of empty field, in light and dark, with and without Increase Contrast.
    func testTheExampleInEveryEmptyFieldIsReadable() {
        let app = launch("textfields", open: false, extra: ["-emptyFields", "1", "-settings", "1"])
        for setting in GallerySetting.all where setting.theme == .pearl {
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(setting.notification as CFString), nil, nil, true)
            let shown = app.staticTexts.matching(NSPredicate(format: "identifier == 'gallery.drawn' AND label == %@", setting.name)).firstMatch
            guard shown.waitForExistence(timeout: 20) else { XCTFail("the gallery never showed \(setting.name)"); continue }
            waitForTheScreenToHoldStill(app)
            for label in ["Plain", "Outlined", "Large", "Secret", "Find", "Hidden", "Code", "Message"] {
                let field = emptyField(label, in: app)
                Self.checkPlaceholder(of: field, in: app, setting.name, promised: setting.increasedContrast ? 7 : 5)
                XCTAssertEqual(field.placeholderValue, ["Code": "000000", "Hidden": "Hidden"][label] ?? "Harbour", "\(label): VoiceOver and tests still find the example")
            }
            // Its label shows above it, so with no example nothing is drawn in it. Its own edge isn't a letter.
            let bare = emptyField("Bare", in: app)
            XCTAssertTrue(bare.exists, "\(setting.name): VoiceOver still names the field")
            let ink = Self.faintestInkContrast(app.windows.firstMatch.screenshot().image, in: bare.frame)
            print("PLACEHOLDER \(setting.name) | Bare | \(String(format: "%.2f", ink)):1")
            XCTAssertEqual(ink, 1, "\(setting.name): something is drawn in a field with no example, at \(ink):1")
            let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
            shot.name = "empty-fields-\(setting.name)"
            shot.lifetime = .keepAlways
            add(shot)
        }
    }

    private func emptyField(_ label: String, in app: XCUIApplication) -> XCUIElement {
        let kinds: [XCUIElement.ElementType] = [.textField, .secureTextField, .searchField, .textView]
        return app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ AND elementType IN %@", label, kinds.map(\.rawValue))).firstMatch
    }

    /// The lowest contrast of any line of ink in `rect`: rows that hold ink, split wherever a row holds none, each
    /// measured on its own. So a near-white message can never carry a faint description under it past 5:1. `lineHeight`
    /// is the tallest line the words can have, in points: a band taller than 1.3 lines (two lines run together), or
    /// fewer bands than the height holds lines (one too faint to count as ink), reads as 0.
    static func lineInkContrast(_ image: UIImage, in rect: CGRect, lineHeight: CGFloat) -> Double {
        let rows = luminanceRows(image, in: rect)
        guard !rows.isEmpty else { return 0 }
        let all = rows.flatMap { $0 }.sorted()
        let paper = all[all.count / 2]
        func ratio(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }
        let inked = rows.map { row in row.contains { ratio($0, paper) > 1.5 } }
        var lines: [[Double]] = [], heights: [Int] = [], line: [Double] = [], height = 0
        for (row, ink) in zip(rows + [[]], inked + [false]) {
            if ink { line += row; height += 1; continue }
            if height >= 4 { lines.append(line); heights.append(height) }
            line = []; height = 0
        }
        let tallest = lineHeight * image.scale
        let expected = max(1, Int((rect.height * image.scale / tallest).rounded()))
        guard lines.count >= expected, heights.allSatisfy({ CGFloat($0) <= 1.3 * tallest }) else {
            print("toast words: \(lines.count) lines of ink, heights \(heights) px; expected \(expected) of at most \(tallest) px")
            return 0
        }
        return lines.map(contrast).min() ?? 0
    }

    /// The faintest letter in `rect` against what is right behind it: the fill the words sit on, not the page past a
    /// badge's round corners. Whatever runs in from the edge (corners, a border) isn't a letter, and each letter or
    /// other separate mark is measured on its own, so darker ink beside faint words can't carry them. 1 when nothing shows.
    /// Words under 1.25:1 aren't seen as ink: alone they read 1, but beside darker words they need measuring by themselves.
    static func faintestInkContrast(_ image: UIImage, in rect: CGRect) -> Double {
        faintestInk(luminanceRows(image, in: rect), scale: image.scale)
    }

    static func faintestInk(_ rows: [[Double]], scale: CGFloat) -> Double {
        guard let width = rows.first?.count, width > 2, rows.count > 2 else { return 1 }
        let height = rows.count, lum = rows.flatMap { $0 }
        var counts: [Int: [Double]] = [:]
        for l in lum { counts[Int((log(l + 0.05) * 40).rounded()), default: []].append(l) }
        let commonest = counts.max { $0.value.count < $1.value.count }!.value
        let behind = commonest.reduce(0, +) / Double(commonest.count)
        func ratio(_ l: Double) -> Double { (max(l, behind) + 0.05) / (min(l, behind) + 0.05) }
        var left = lum.map { ratio($0) > 1.25 }
        func take(from start: Int) -> [Int] {
            guard left[start] else { return [] }
            left[start] = false
            var mark = [start], next = 0
            while next < mark.count {
                let x = mark[next] % width, y = mark[next] / width
                next += 1
                for ny in max(0, y - 1)...min(height - 1, y + 1) {
                    for nx in max(0, x - 1)...min(width - 1, x + 1) where left[ny * width + nx] {
                        left[ny * width + nx] = false
                        mark.append(ny * width + nx)
                    }
                }
            }
            return mark
        }
        for i in lum.indices where i < width || i >= lum.count - width || i % width == 0 || i % width == width - 1 { _ = take(from: i) }
        // A dot or a comma is too small to hold its full colour: a letter is at least 4 points tall and 3 square points.
        let letters = lum.indices.map(take).filter { mark in
            guard let first = mark.min(), let last = mark.max() else { return false }
            return CGFloat(last / width - first / width + 1) >= 4 * scale && CGFloat(mark.count) >= 3 * scale * scale
        }
        return letters.map { mark in
            let ink = mark.map { ratio(lum[$0]) }.sorted()
            return ink[ink.count * 95 / 100]
        }.min() ?? 1
    }

    private static func luminanceRows(_ image: UIImage, in rect: CGRect) -> [[Double]] {
        guard let cg = image.cgImage else { return [] }
        let scale = image.scale
        let r = CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale).integral
        guard let crop = cg.cropping(to: r) else { return [] }
        let w = crop.width, h = crop.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
        func lin(_ v: UInt8) -> Double { let c = Double(v) / 255; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return (0..<h).map { y in
            (0..<w).map { x in
                let i = (y * w + x) * 4
                return 0.2126 * lin(px[i]) + 0.7152 * lin(px[i + 1]) + 0.0722 * lin(px[i + 2])
            }
        }
    }

    /// The contrast between the darkest and lightest 2% of `lum`.
    private static func contrast(_ lum: [Double]) -> Double {
        let lum = lum.sorted()
        guard !lum.isEmpty else { return 0 }
        let lo = lum[lum.count * 2 / 100], hi = lum[lum.count * 98 / 100]
        return (hi + 0.05) / (lo + 0.05)
    }

    /// Claim toast.action-stays: a toast with an action is still there after the five seconds a plain one gets. The
    /// Undo toast goes first, so by the time the plain one has gone it has outlived five seconds.
    func testAToastWithAnActionWaits() {
        let app = launch("toasts", open: false)
        // Each toast is waited for, not timed: a loaded runner can drop a tap or show a toast late, and a toast that
        // never showed is a tap that didn't take, so it is tapped once more before anything is judged (#91).
        // A retap is never silent: it is logged and attached, so a dropped tap shows in the run.
        let undo = app.buttons["Undo"], saved = app.staticTexts["Recipe saved"]
        // Whether the toast showed is what the wait saw, not a later look: a plain toast leaves on its own after a few
        // seconds, and on a loaded runner the idle wait after a tap took 4.4 s, so "Recipe saved" was found and then
        // gone 50 ms later, before an `exists` check (main, run 43731240135).
        func tapUntil(_ button: String, shows toast: XCUIElement) -> Bool {
            var shown = toast.exists
            for attempt in 1...2 where !shown {
                if attempt > 1 {
                    let note = "retap: \(button) showed no toast within 10 s, so it was tapped again (#91)"
                    print("[ouro-hx] \(note)")
                    let attachment = XCTAttachment(string: note)
                    attachment.lifetime = .keepAlways
                    add(attachment)
                }
                app.buttons[button].tap()
                shown = toast.waitForExistence(timeout: 10)
            }
            return shown
        }
        XCTAssertTrue(tapUntil("Delete", shows: undo), "Delete never showed its Undo toast")
        XCTAssertTrue(tapUntil("Save", shows: saved), "Save never showed its toast")
        XCTAssertTrue(saved.waitForNonExistence(timeout: 15), "a plain toast dismisses itself")
        sleep(1)
        XCTAssertTrue(app.buttons["Undo"].exists, "the toast with Undo stays")
    }

    /// Whether the keyboard came up for the sheet's name field, which the page focuses on its own. On a freshly booted
    /// CI simulator it sometimes never came up (#81), and on a slow one iOS cut the app's keyboard connection, took the
    /// focus back and then lost the end of the next tap (run 51720981523). So a keyboard not up in 10 s gets a tap on
    /// the field, up to three, each one said.
    func keyboardUp(_ app: XCUIApplication) -> Bool {
        let keyboard = app.keyboards.firstMatch
        if keyboard.waitForExistence(timeout: 10) { return true }
        let field = app.descendants(matching: .any).matching(identifier: "sheet.name").firstMatch
        guard field.waitForExistence(timeout: 5) else { return false }
        return (1...3).contains { tap in
            let note = "the keyboard was not up 10 s after the sheet opened or its field was tapped: tap \(tap) (#81)"
            print("[ouro-hx] \(note)")
            let attachment = XCTAttachment(string: note)
            attachment.lifetime = .keepAlways
            add(attachment)
            field.tap()
            return keyboard.waitForExistence(timeout: 10)
        }
    }

    /// Claim text.reflows in a sheet with two fields, the upper one focused, at the largest size: as the keyboard comes
    /// up the whole sheet scrolls only as far toward its actions as keeps the field being typed in wholly in sight.
    /// At the default size the fitted sheet, which iOS lifts clear of the keyboard, shows everything: its title, both
    /// fields and its action (iOS 27 still insets it by the keyboard's whole height, which once squeezed its body to
    /// nothing and scrolled the fields away).
    func testASheetKeepsTheFocusedFieldInSightRatherThanItsEnd() throws {
        for size in [nil, Self.largest] as [String?] {
            for scheme in ["light", "dark"] {
                let name = "\(size ?? "default") \(scheme)"
                let app = launch("sheet", open: false, size: size, scheme: scheme, extra: ["-sheetKeyboard", "1", "-sheetNotes", "1"])
                let keyboard = app.keyboards.firstMatch
                XCTAssertTrue(keyboardUp(app), "\(name): the keyboard is not up")
                let field = app.descendants(matching: .any).matching(identifier: "sheet.name").firstMatch
                XCTAssertTrue(field.waitForExistence(timeout: 5), "\(name): no name field")
                // Settled: the field stops moving once the keyboard has arrived (unmoved over two looks).
                var last = CGRect.null, still = 0
                for _ in 0..<16 where still < 2 {
                    let now = field.frame
                    still = now == last ? still + 1 : 0
                    last = now
                    Thread.sleep(forTimeInterval: 0.3)
                }
                let sheet = app.descendants(matching: .any).matching(identifier: OuroSheetMetrics.accessibilityIdentifier).firstMatch
                let screen = app.windows.firstMatch.frame
                let inSight = CGRect(x: screen.minX, y: sheet.frame.minY, width: screen.width, height: keyboard.frame.minY - sheet.frame.minY + 1)
                XCTAssertTrue(inSight.contains(field.frame), "\(name): the focused field is out of sight at \(field.frame), keyboard at \(keyboard.frame.minY)")
                // It is the name field that has the keyboard, not the notes below it.
                XCTAssertEqual(field.value(forKey: "hasKeyboardFocus") as? Bool, true, "\(name): the name field is not focused")
                if size == nil {
                    let notes = app.descendants(matching: .any).matching(identifier: "sheet.notes").firstMatch
                    let title = app.staticTexts["New cookbook"].firstMatch
                    let action = app.buttons["Create cookbook"].firstMatch
                    for (what, element) in [("title", title), ("notes", notes), ("action", action)] {
                        XCTAssertTrue(element.exists && inSight.contains(element.frame), "\(name): the \(what) is out of sight at \(element.frame), keyboard at \(keyboard.frame.minY)")
                    }
                }
            }
        }
    }

    /// Claim text.reflows when the text size changes with the keyboard up: from the largest size to the default and back,
    /// the sheet returns the focused field to where it was, rather than staying at its top.
    func testASheetFollowsItsFieldAgainWhenTheTextSizeComesBack() {
        let app = launch("sheet", open: false, size: Self.largest, extra: ["-sheetKeyboard", "1", "-sheetNotes", "1", "-settings", "1"])
        XCTAssertTrue(keyboardUp(app), "the keyboard is not up")
        let field = app.descendants(matching: .any).matching(identifier: "sheet.name").firstMatch
        waitForTheScreenToHoldStill(app)
        let before = field.frame
        // The size the sheet itself draws at: on iPad the field is as wide at every size (#364).
        let drawn = app.staticTexts.matching(identifier: "gallery.drawn")
        for size in ["large", "accessibility5"] {
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName("bot.ouro.hx.gallery.text-size" as CFString), nil, nil, true)
            guard Self.waitUntil(15, { drawn.count > 0 && drawn.matching(NSPredicate(format: "value != %@", size)).count == 0 }) else {
                return XCTFail("the sheet never drew at \(size); it draws at \(drawn.allElementsBoundByIndex.map { $0.value ?? "" })")
            }
            waitForTheScreenToHoldStill(app)
        }
        XCTAssertTrue(Self.waitUntil(15) { abs(field.frame.minY - before.minY) < 2 }, "the field was at \(before) and came back at \(field.frame)")
        XCTAssertLessThanOrEqual(field.frame.maxY, app.keyboards.firstMatch.frame.minY, "the keyboard covers the field")
    }

    /// Claim text.reflows in a sheet with the keyboard up, at the default and the largest size: the field being typed in
    /// and the action under it stay in sight above the keyboard and nothing runs up under the status bar. At the
    /// largest size the whole sheet scrolls to keep them there, and the action's capsule grows to hold its two lines.
    /// A sheet with a detent, which the keyboard covers rather than iOS lifting it, is checked too, at the default size.
    func testASheetWithTheKeyboardUpKeepsItsFieldAndActionInSight() throws {
        for (size, detent) in [(nil, false), (nil, true), (Self.largest, false)] as [(String?, Bool)] {
            for scheme in ["light", "dark"] {
                let name = "\(size ?? "default")\(detent ? " large detent" : "") \(scheme)"
                let app = launch("sheet", open: false, size: size, scheme: scheme, extra: ["-sheetKeyboard", "1"] + (detent ? ["-sheetDetent", "large"] : []))
                let keyboard = app.keyboards.firstMatch
                XCTAssertTrue(keyboardUp(app), "\(name): the keyboard is not up")
                let action = app.buttons["Create cookbook"].firstMatch
                XCTAssertTrue(action.waitForExistence(timeout: 5), "\(name): no Create cookbook")
                let sheet = app.descendants(matching: .any).matching(identifier: OuroSheetMetrics.accessibilityIdentifier).firstMatch
                // Settled: the action and the sheet stop moving once the keyboard has arrived (unmoved over two looks). The
                // sheet was once read at a third of its size, alone, and nothing said what the rest read (#417).
                var last: [CGRect] = [], still = 0
                for _ in 0..<16 where still < 2 {
                    let now = [action.frame, sheet.frame]
                    still = now == last ? still + 1 : 0
                    last = now
                    Thread.sleep(forTimeInterval: 0.3)
                }
                let screen = app.windows.firstMatch.frame
                XCTAssertGreaterThanOrEqual(last[1].minY, screen.minY + 40, "\(name): the sheet runs up under the status bar at \(last[1]); the action is at \(last[0]), the keyboard at \(keyboard.frame), the window at \(screen)")
                let inSight = CGRect(x: screen.minX, y: sheet.frame.minY, width: screen.width, height: keyboard.frame.minY - sheet.frame.minY + 1)
                let field = app.descendants(matching: .any).matching(identifier: "sheet.name").firstMatch
                XCTAssertTrue(field.exists && inSight.contains(field.frame), "\(name): the field being typed in is out of sight at \(field.frame)")
                XCTAssertTrue(inSight.contains(action.frame), "\(name): the action is out of sight at \(action.frame), keyboard at \(keyboard.frame.minY)")
                guard size != nil else {
                    // Clipped text only: the full audit, with the keyboard's own elements in the tree, outran its time
                    // limit on CI's hosted VM twice in four runs (even retried). Everything else on this page is
                    // audited without the keyboard in testEveryComponentPagePassesTheAccessibilityAudit.
                    Self.auditing("\(name) audit") { try app.ouroAccessibilityAudit(for: .textClipped, excuse: Self.keyboardsOwn) }
                    continue
                }
                // "Create cookbook" wraps onto two lines on a phone; squeezed, its capsule stayed one line tall and the
                // words spilled out. Two lines need at least twice a line's 44 points. An iPad's form sheet is wide
                // enough to hold it on one line, so there the capsule needs only one line's 44.
                let actionHeight: CGFloat = UIDevice.current.userInterfaceIdiom == .phone ? 88 : 44
                XCTAssertGreaterThanOrEqual(action.frame.height, actionHeight, "\(name): the action's capsule is \(action.frame.height) tall, under \(actionHeight)")
                // The audit reads the title, the description and the action, scrolled to with the keyboard up, as "Text clipped",
                // though both wrap in full; it also reads the clipping where the scroll's edge cuts the title. Excused,
                // by where they are as the audit reads them: the two labels only while wholly in sight (the action
                // only while its capsule is as tall as its lines need); anything cut by the sheet's edge, outside the sheet or not
                // the sheet's own.
                // Everything else wholly in sight must pass. Clipped text and Dynamic Type only, like the default size,
                // for the audit's time limit on CI; contrast and targets are audited without the keyboard elsewhere.
                let description = app.staticTexts["Name it after what goes inside."].firstMatch
                XCTAssertTrue(inSight.contains(description.frame), "\(name): the description is out of sight at \(description.frame)")
                Self.auditing("\(name) audit") {
                    try app.ouroAccessibilityAudit(for: [.textClipped, .dynamicType], excuse: { issue in
                        if Self.keyboardsOwn(issue) { return true }
                        guard issue.compactDescription == "Text clipped", let element = issue.element else { return false }
                        let frame = element.frame, sheetNow = sheet.frame
                        let sightNow = CGRect(x: screen.minX, y: sheetNow.minY, width: screen.width,
                                              height: keyboard.frame.minY - sheetNow.minY + 1)
                        if !sheetNow.contains(frame) || !sightNow.contains(frame) { return true }
                        // The page behind the modal sheet, which iOS 27's audit reads (at the size its text-size check
                        // sets) though it is not the sheet's: only the sheet's own elements are held to this.
                        let own = sheet.descendants(matching: .any).matching(NSPredicate(format: "label == %@", element.label))
                            .allElementsBoundByIndex.map(\.frame)
                        if !own.contains(where: { abs($0.minX - frame.minX) < 1 && abs($0.minY - frame.minY) < 1 && abs($0.height - frame.height) < 1 }) { return true }
                        switch element.label {
                        // The title too, now that the sheet stops with it in sight (where its top edge falls
                        // between lines): it wraps in full (taste round 8's largest-size captures).
                        case "Name it after what goes inside.", "New cookbook": return true
                        case "Create cookbook": return frame.height >= actionHeight
                        default: return false
                        }
                    })
                }
            }
        }
    }

    /// Claim text.reflows: at the largest size, with no keyboard, a sheet shorter than its content opens at its top, its
    /// title in sight, and stays there as its height settles.
    /// The system keyboard's own parts, which the audit also reads while it is up: CI's simulator leaves the prediction
    /// bar's cells empty, and the audit flags each as having no description. They are iOS's, not the sheet's.
    private static func keyboardsOwn(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
        issue.detailedDescription.contains("TUIPredictionViewCell")
    }

    /// Claim text.reflows: a sheet that fits its content shows all of it, with the keyboard down. FoldPostureTests asks the
    /// same of a shut iPhone Duo, where the naming sheet's field was cut (#621).
    func testAFittedSheetShowsItsWholeContent() {
        expectAWholeField(launch("sheet", open: false, extra: ["-sheetKeyboard", "1", "-sheetFocus", "0"]), "opened")
    }

    func testATallSheetOpensAtItsTopAtTheLargestSize() {
        let app = launch("sheet", size: Self.largest, extra: ["-sheetDetent", "medium"])
        let sheet = app.descendants(matching: .any).matching(identifier: OuroSheetMetrics.accessibilityIdentifier).firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "no sheet")
        sleep(1)
        // The sheet's own title, not the page's button of the same name behind it.
        let title = sheet.staticTexts["Save to cookbook"].firstMatch
        XCTAssertTrue(title.exists, "no title in the sheet")
        XCTAssertGreaterThanOrEqual(title.frame.minY, sheet.frame.minY - 1, "the title is scrolled away, at \(title.frame) in a sheet at \(sheet.frame)")
        // Shorter than its content: its Save action starts below the sheet's visible bottom, so the anchor is what's tested.
        let save = sheet.buttons["Save"].firstMatch
        XCTAssertGreaterThan(save.frame.maxY, sheet.frame.maxY, "the sheet fits, at \(sheet.frame) with Save at \(save.frame), so this checks nothing")
    }

    /// Claim dismiss.reachable: a toast sent while a sheet is open shows above the sheet, where it can be read and
    /// closed from its Dismiss button.
    func testAToastShowsAboveASheet() {
        // Kept until dismissed: a busy CI runner took longer than its five seconds to reach the Dismiss tap (#14,
        // 2026-11-06), so the toast had gone by itself.
        let app = launch("sheet", open: false, extra: ["-toastSeconds", "0"])
        // A busy runner can drop the Filters tap or open the sheet late (#85): tap again once if no sheet came in 10 s.
        let remember = app.buttons["Remember these"]
        for attempt in 1...2 where !remember.exists {
            if attempt > 1 { print("[ouro-hx] retap: Filters opened no sheet within 10 s, so it was tapped again (#85)") }
            app.buttons["Filters"].tap()
            _ = remember.waitForExistence(timeout: 10)
        }
        XCTAssertTrue(remember.exists, "Filters opened no sheet")
        remember.tap()
        let toast = app.staticTexts["Filters remembered"]
        XCTAssertTrue(toast.waitForExistence(timeout: 5))
        // Hittable once its arrival has settled: a toast caught mid-arrival is not hittable yet (#85), while one behind
        // the sheet never is. `isHittable` is read only once the toast has a frame inside the window: mid-arrival, with
        // no frame there, reading it fails the test ("Activation point invalid", #194) instead of answering false.
        let window = app.windows.firstMatch.frame
        var above = false
        let deadline = Date().addingTimeInterval(5)
        repeat {
            let frame = toast.exists ? toast.frame : .null
            if !frame.isEmpty, window.contains(CGPoint(x: frame.midX, y: frame.midY)), toast.isHittable { above = true; break }
            Thread.sleep(forTimeInterval: 0.2)
        } while Date() < deadline
        XCTAssertTrue(above, "the toast is behind the sheet, at \(toast.frame)")
        app.buttons.matching(identifier: "Dismiss").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Filters remembered"].waitForNonExistence(timeout: Self.closeBudget), "its Dismiss closes it")
    }

    /// The sheet of `-sheetAsks 1`, once it and its toast show.
    private func launchAsking(_ extra: [String] = [], size: String? = nil) -> XCUIApplication {
        let app = launch("sheet", open: false, size: size, extra: ["-sheetAsks", "1"] + extra)
        XCTAssertTrue(app.staticTexts["Delete this cookbook?"].waitForExistence(timeout: 30), "the sheet never opened")
        XCTAssertTrue(app.staticTexts["Recipe moved"].waitForExistence(timeout: 10), "the toast is not on the sheet")
        return app
    }

    private func toasts(in app: XCUIApplication) -> CGRect {
        app.descendants(matching: .any).matching(identifier: OuroToastMetrics.regionIdentifier).firstMatch.frame
    }

    /// Whether all of `element` is on the screen with no toast over it, a point of rounding aside. Each toast is measured,
    /// as the region doesn't grow with a stack laid out.
    private func isClear(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        let frame = element.frame
        guard !frame.isEmpty, app.windows.firstMatch.frame.contains(frame) else { return false }
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists, !keyboard.frame.isEmpty, frame.maxY > keyboard.frame.minY + 1 { return false }
        let named = app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN %@", [OuroToastMetrics.regionIdentifier, OuroToastMetrics.toastIdentifier]))
        return named.allElementsBoundByIndex.allSatisfy { frame.intersection($0.frame.insetBy(dx: 0, dy: 1)).isEmpty }
    }

    /// Everything the sheet asks and every way to answer is clear of the toasts, at once or, when `scrolling`, somewhere
    /// on the way down the sheet.
    private func checkTheQuestionIsClear(in app: XCUIApplication, _ name: String, scrolling: Bool = false, step distance: CGFloat = 90) {
        var left = [("title", app.staticTexts["Delete this cookbook?"]), ("description", app.staticTexts["Its recipes stay in your library."]),
                    ("Close", app.buttons["Close"].firstMatch), ("Delete", app.buttons["Delete"].firstMatch)]
        for step in 0..<(scrolling ? Int(900 / distance) : 1) {
            if step > 0 {
                drag(app, by: -distance)
                XCTAssertTrue(app.staticTexts["Recipe moved"].exists, "\(name): the drag dismissed the toast instead of scrolling")
            }
            _ = Self.waitUntil(scrolling ? 1 : 10) {
                left.removeAll { isClear($0.1, in: app) }
                return left.isEmpty
            }
            let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
            shot.name = "toast-on-question-\(name)-\(step)"
            shot.lifetime = .keepAlways
            add(shot)
            if left.isEmpty { break }
        }
        XCTAssertEqual(left.map { "\($0.0) at \($0.1.frame)" }, [], "\(name): never clear of the toasts")
    }

    private func drag(_ app: XCUIApplication, by distance: CGFloat) {
        // Beside the toasts, which a drag would dismiss.
        let start = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.88)).withOffset(CGVector(dx: 16, dy: 0))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: distance)), withVelocity: .slow, thenHoldForDuration: 0.3)
    }

    /// A toast that is up when a sheet opens covers none of what the sheet asks or how to answer (#881).
    func testAToastCoversNoneOfASheetsQuestion() {
        for size in [nil, Self.largest] {
            let app = launchAsking(size: size)
            let name = size == nil ? "default" : "largest"
            checkTheQuestionIsClear(in: app, name, scrolling: size != nil)
            let toast = app.staticTexts["Recipe moved"]
            XCTAssertTrue(Self.waitUntil(5) { toast.isHittable }, "\(name): the toast can't be reached")
            app.buttons.matching(identifier: "Dismiss").firstMatch.tap()
            XCTAssertTrue(toast.waitForNonExistence(timeout: Self.closeBudget), "\(name): its Dismiss closes it")
            app.terminate()
        }
    }

    /// A sheet with no room for its question and a toast scrolls, and is as it was once the toast has gone (#881).
    func testAShortSheetScrollsClearOfItsToast() {
        let app = launchAsking(["-sheetAsksHeight", "200"])
        checkTheQuestionIsClear(in: app, "short", scrolling: true)
        drag(app, by: 60)
        app.buttons.matching(identifier: "Dismiss").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Recipe moved"].waitForNonExistence(timeout: Self.closeBudget), "its Dismiss closes it")
        checkTheQuestionIsClear(in: app, "short-toast-gone")
    }

    /// At the largest text size the toast alone would fill a short sheet, so it scrolls away with it (#881).
    func testAShortSheetScrollsClearOfItsToastAtTheLargestSize() {
        let app = launchAsking(["-sheetAsksHeight", "360"], size: Self.largest)
        checkTheQuestionIsClear(in: app, "short-largest", scrolling: true, step: 45)
    }

    /// On its side with the keyboard up a phone has little room, and a toast that arrives still leaves the field being
    /// typed in in sight, clear of the toasts and the keyboard (#881).
    func testAToastNeverHidesTheFieldBeingTypedInOnAPhoneOnItsSide() {
        // At the largest size one toast shows at a time, so one that arrives waits for the one that is up.
        let runs: [(String, String?, Bool)] = [("default", nil, false), ("largest", Self.largest, false), ("largest, none up", Self.largest, true)]
        for (name, size, dismissed) in runs {
            let app = launchAsking(["-sheetAsksName", "1"], size: size)
            if dismissed {
                app.buttons.matching(identifier: "Dismiss").firstMatch.tap()
                XCTAssertTrue(app.staticTexts["Recipe moved"].waitForNonExistence(timeout: Self.closeBudget), "\(name): its Dismiss closes it")
            }
            XCUIDevice.shared.orientation = .landscapeLeft
            let field = app.textFields["Its name"]
            XCTAssertTrue(Self.waitUntil(10) { app.windows.firstMatch.frame.width > app.windows.firstMatch.frame.height }, "\(name): the phone never turned")
            for _ in 0..<12 where !isClear(field, in: app) { dragMiddle(app, by: -45) }
            field.tap()
            field.typeText("Weeknights")
            XCTAssertTrue(Self.waitUntil(5) { isClear(field, in: app) }, "\(name): typing under a toast that was up, at \(toasts(in: app)), the field is at \(field.frame)")
            field.typeText("!")
            let arrives = size == nil || dismissed
            if arrives { XCTAssertTrue(app.staticTexts["Name checked"].waitForExistence(timeout: 5), "\(name): the sheet sent no toast") }
            XCTAssertTrue(Self.waitUntil(5) { isClear(field, in: app) }, "\(name): after a toast, at \(toasts(in: app)), the field is at \(field.frame)")
            if arrives { checkToastShows("Name checked", above: field, in: app, name) }
            let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
            shot.name = "typing-on-its-side-\(name)"
            shot.lifetime = .keepAlways
            add(shot)
            field.typeText("?")
            XCTAssertEqual(field.value as? String, "Weeknights!?", "\(name): typing went on")
            app.terminate()
            XCUIDevice.shared.orientation = .portrait
        }
    }

    /// A toast that arrives while a short sheet is scrolled down shows there, not above what is in sight (#881).
    func testAToastThatArrivesInAScrolledSheetIsSeen() {
        let app = launchAsking(["-sheetAsksHeight", "360", "-sheetAsksName", "1"], size: Self.largest)
        app.buttons.matching(identifier: "Dismiss").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Recipe moved"].waitForNonExistence(timeout: Self.closeBudget), "its Dismiss closes it")
        let copy = app.buttons["Copy the name"]
        for _ in 0..<12 where !isClear(copy, in: app) { drag(app, by: -45) }
        copy.tap()
        let toast = app.staticTexts["Name copied"], undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 5), "the sheet sent no toast")
        XCTAssertTrue(Self.waitUntil(3) { app.windows.firstMatch.frame.contains(toast.frame) && toast.isHittable && undo.isHittable },
                      "the toast is out of sight, at \(toast.frame), its Undo at \(undo.frame)")
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = "toast-in-a-scrolled-sheet"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// At the largest text size, a toast that arrives while someone types in a short sheet shows, as far as the field
    /// leaves it room (#881).
    func testAToastThatArrivesWhileTypingInAShortSheetIsSeen() {
        let app = launchAsking(["-sheetAsksHeight", "360", "-sheetAsksName", "1"], size: Self.largest)
        app.buttons.matching(identifier: "Dismiss").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Recipe moved"].waitForNonExistence(timeout: Self.closeBudget), "its Dismiss closes it")
        let field = app.textFields["Its name"]
        for _ in 0..<12 where !isClear(field, in: app) { drag(app, by: -45) }
        field.tap()
        field.typeText("Weeknights!")
        XCTAssertTrue(app.staticTexts["Name checked"].waitForExistence(timeout: 5), "the sheet sent no toast")
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(isClear(field, in: app), "the toast at \(toasts(in: app)) hides the field at \(field.frame)")
        checkToastShows("Name checked", above: field, in: app, "short, largest")
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = "typing-in-a-short-sheet"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Whether the toast with these words is wholly on the sheet, or, with less room than that above `field`, fills it
    /// down to the field's label, which stays in sight with its box where both fit.
    private func checkToastShows(_ words: String, above field: XCUIElement, in app: XCUIApplication, _ name: String) {
        // One toast alone goes by the region's name, and several by their own.
        func named(_ identifier: String) -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: identifier).containing(.staticText, identifier: words).firstMatch
        }
        let own = named(OuroToastMetrics.toastIdentifier), toast = own.exists ? own : named(OuroToastMetrics.regionIdentifier)
        let sheet = app.descendants(matching: .any).matching(identifier: OuroSheetMetrics.accessibilityIdentifier).firstMatch
        func top() -> CGFloat { max(sheet.frame.minY, app.windows.firstMatch.frame.minY) }
        XCTAssertTrue(Self.waitUntil(3) {
            let frame = toast.frame
            if frame.height + 24 <= field.frame.minY - top() { return frame.minY >= top() - 1 }
            // The label is a line of text, no taller than the box, and the gaps around it come to 24 points.
            return frame.maxY >= max(top() + 24, field.frame.minY - field.frame.height - 24)
        }, "\(name): the toast at \(toast.frame) is out of sight, with the sheet from \(top()) and the field at \(field.frame)")
    }

    /// In a note taller than its room, a toast leaves the line being typed, the last, in sight above the actions (#881).
    func testAToastLeavesTheLineBeingTypedInSight() {
        let app = launchAsking(["-sheetAsksNote", "1"])
        let note = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Its note' AND elementType IN %@", [XCUIElement.ElementType.textField, .textView].map(\.rawValue))).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5), "the sheet asks for no note")
        note.tap()
        note.typeText(String(repeating: "Simmer it slowly and stir it often. ", count: 24))
        let delete = app.buttons["Delete"].firstMatch
        func lastLineShows() -> Bool { note.frame.maxY <= delete.frame.minY + 1 && note.frame.maxY > app.windows.firstMatch.frame.minY + 60 }
        XCTAssertTrue(Self.waitUntil(5) { lastLineShows() }, "before a toast, the note ends at \(note.frame.maxY), above Delete at \(delete.frame.minY)")
        // An iPad has room for all of it.
        if UIDevice.current.userInterfaceIdiom == .phone {
            XCTAssertGreaterThan(note.frame.height, delete.frame.minY - toasts(in: app).maxY, "the note is not taller than its room")
        }
        note.typeText("!")
        XCTAssertTrue(app.staticTexts["Name checked"].waitForExistence(timeout: 5), "the sheet sent no toast")
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(lastLineShows(), "after a toast, the note ends at \(note.frame.maxY), above Delete at \(delete.frame.minY)")
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = "toast-over-a-long-note"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Scrolls a sheet on a phone on its side, which stands in from the screen's edges.
    private func dragMiddle(_ app: XCUIApplication, by distance: CGFloat) {
        let sheet = app.descendants(matching: .any).matching(identifier: OuroSheetMetrics.accessibilityIdentifier).firstMatch
        let start = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.8)).withOffset(CGVector(dx: 8, dy: 0))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: distance)), withVelocity: .slow, thenHoldForDuration: 0.3)
    }

    /// Three toasts cover none of a sheet's question either, tucked or laid out (#881).
    func testAStackOfToastsCoversNoneOfASheetsQuestion() {
        let app = launchAsking(["-sheetAsksToasts", "3"])
        checkTheQuestionIsClear(in: app, "tucked")
        app.staticTexts["Recipe moved"].tap()
        XCTAssertTrue(app.staticTexts["Soup moved"].waitForExistence(timeout: 5), "the stack didn't open")
        checkTheQuestionIsClear(in: app, "laid-out")
    }

    /// The field being typed in stays in sight beside a toast that was up already and one sent from the sheet (#881).
    func testAToastNeverHidesTheFieldBeingTypedIn() {
        let app = launchAsking(["-sheetAsksName", "1"])
        let field = app.textFields["Its name"]
        XCTAssertTrue(Self.waitUntil(10) { isClear(field, in: app) }, "the toast at \(toasts(in: app)) covers the field at \(field.frame)")
        field.tap()
        field.typeText("Weeknights")
        XCTAssertTrue(Self.waitUntil(5) { isClear(field, in: app) }, "typing, the toast at \(toasts(in: app)) covers the field at \(field.frame)")
        app.buttons["Copy the name"].tap()
        XCTAssertTrue(app.staticTexts["Name copied"].waitForExistence(timeout: 5), "the sheet sent no toast")
        XCTAssertTrue(Self.waitUntil(5) { isClear(field, in: app) && field.isHittable }, "after another toast, at \(toasts(in: app)), the field is at \(field.frame)")
        field.typeText("!")
        XCTAssertEqual(field.value as? String, "Weeknights!")
    }

    /// Claim text.reflows: at the accessibility sizes an empty state's action spans the width, so its words have room.
    func testAnEmptyStatesActionSpansTheWidthAtAccessibilitySizes() {
        let app = launch("empty", size: Self.largest)
        let action = app.buttons["Create recipe"]
        XCTAssertTrue(action.waitForExistence(timeout: 3))
        XCTAssertGreaterThan(action.frame.width, app.windows.firstMatch.frame.width * 0.7, "the action hugs its label")
    }

    /// An empty state's symbol is drawn just above its title, centred on it, once it has arrived (round 4's cascade drew
    /// it at the screen's origin, over the page title). The symbol is hidden from VoiceOver, so this reads the pixels.
    func testAnEmptyStatesSymbolSitsAboveItsTitle() throws {
        let app = launch("empty")
        let title = app.staticTexts["No recipes yet"]
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        Thread.sleep(forTimeInterval: 1.5)
        let shot = app.windows.firstMatch.screenshot().image
        let t = title.frame
        let above = CGRect(x: t.midX - 40, y: t.minY - 64, width: 80, height: 56)
        let corner = CGRect(x: 0, y: 60, width: 80, height: 56)
        let inked = Self.inkedFraction(shot, in: above)
        XCTAssertGreaterThan(inked, 0.05, "no symbol drawn above the title (\(inked))")
        let stray = Self.inkedFraction(shot, in: corner)
        let pageTitle = app.staticTexts.matching(NSPredicate(format: "label == 'Pearl'")).firstMatch
        XCTAssertTrue(pageTitle.exists)
        // The corner holds only the page title's ink, never more than the title alone draws there.
        XCTAssertLessThan(stray, 0.35, "something drawn over the page title (\(stray))")
    }

    /// The share of pixels in `rect` (points) darker than the page, on a light page.
    static func inkedFraction(_ image: UIImage, in rect: CGRect) -> Double {
        guard let cg = image.cgImage else { return 0 }
        let scale = image.scale
        let r = CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale).integral
        guard let crop = cg.cropping(to: r) else { return 0 }
        let w = crop.width, h = crop.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
        var inked = 0
        for i in stride(from: 0, to: px.count, by: 4) where Int(px[i]) + Int(px[i + 1]) + Int(px[i + 2]) < 600 { inked += 1 }
        return Double(inked) / Double(w * h)
    }
}

extension XCTestCase {
    /// The naming sheet's field, whole in the part of the sheet that scrolls. A field's frame is its words' alone, so its
    /// box is judged by the space round it: as much below the words as above them, or the box is cut (#621).
    @MainActor func expectAWholeField(_ app: XCUIApplication, _ when: String, line: UInt = #line) {
        let field = app.descendants(matching: .any).matching(identifier: "sheet.name").firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "\(when): the naming sheet did not open", line: line)
        // The whole sheet is a scroll view too; its content's is the shorter.
        let views = app.scrollViews.containing(.any, identifier: "sheet.name").allElementsBoundByIndex.map(\.frame)
        guard let content = views.min(by: { $0.height < $1.height }) else { return XCTFail("\(when): the field is in no scroll view", line: line) }
        let above = field.frame.minY - content.minY, below = content.maxY - field.frame.maxY
        print("[fitted-sheet] \(when): \(above) points above the field's words, \(below) below")
        XCTAssertGreaterThanOrEqual(below, above - 1, "\(when): the field is cut: \(below) points below its words and \(above) above", line: line)
    }
}
