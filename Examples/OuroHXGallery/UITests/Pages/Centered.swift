import OuroHXTesting
import XCTest

final class CenteredPageClaims: GalleryPageClaims {
    override class var page: String { "centered" }

    @MainActor override class func voiceOver(_ app: XCUIApplication) {
        XCTAssertTrue(app.images["A waving hand"].exists, "centered: no picture")
        XCTAssertTrue(app.staticTexts["How would you like to be reminded to cook dinner?"].exists, "centered: no title")
        for name in ["Remind me every evening", "Only on Saturday and Sunday", "Not now"] {
            XCTAssertTrue(app.buttons[name].exists, "centered: no button named \"\(name)\"")
        }
    }
}

extension ComponentClaimTests {
    /// What is in the group has its middle in the middle of the screen in each look, and what follows it starts at the edge words
    /// are read from. Each look's picture is attached. `CenteredCaseTests` measures every line of the words.
    func testAWelcomePagesPictureTitleAndWordsAreInTheMiddle() throws {
        for (look, size, scheme, extra) in [("light", nil, "light", []), ("dark", nil, "dark", []), ("largest", Self.largest, "light", []),
                                            ("rtl", nil, "light", ["-direction", "rtl"])] as [(String, String?, String, [String])] {
            let app = launch("centered", size: size, scheme: scheme, extra: extra), isArabic = look == "rtl"
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "centered-\(look)"
            shot.lifetime = .keepAlways
            add(shot)
            let middle = app.windows.firstMatch.frame.midX
            let centred = isArabic
                ? [app.images["يد تلوّح"], app.staticTexts["كيف تحب أن نذكرك بتحضير العشاء كل يوم في البيت؟"], app.staticTexts["يمكنك تغيير هذا لاحقاً."], app.buttons["ليس الآن"]]
                : [app.images["A waving hand"], app.staticTexts["How would you like to be reminded to cook dinner?"],
                   app.staticTexts["You can change this later in Settings."], app.buttons["Not now"]]
            for part in centred {
                XCTAssertTrue(part.exists, "\(look): \(part) is missing")
                XCTAssertEqual(part.frame.midX, middle, accuracy: 1, "\(look): \(part.label) is at \(part.frame)")
            }
            let note = app.staticTexts[isArabic ? "يستغرق الأمر دقيقة." : "It takes a minute."].frame
            if isArabic { XCTAssertGreaterThan(note.minX, middle, "\(look): \(note)") } else { XCTAssertLessThan(note.minX, 40, "\(look): \(note)") }
        }
    }
}
