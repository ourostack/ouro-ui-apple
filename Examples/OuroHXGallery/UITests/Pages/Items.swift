import OuroHX
import OuroHXTesting
import XCTest

final class ItemsPageClaims: GalleryPageClaims {
    override class var page: String { "items" }

    @MainActor override class func voiceOver(_ app: XCUIApplication) {
        // A pressable row is one button named by its title, with its description as its value; its actions stay their own buttons, and
        // its icon tile is not spoken.
        let soup = app.buttons["Black bean soup"]
        XCTAssertTrue(soup.exists, "items: the pressable row is not a button")
        XCTAssertTrue((soup.value as? String)?.contains("40 minutes") == true, "items: the row's value is \(String(describing: soup.value))")
        XCTAssertTrue(app.buttons["Cook"].exists, "items: the row's action is not its own button")
        XCTAssertTrue(app.staticTexts["Braised short ribs"].exists || app.descendants(matching: .any)["Braised short ribs, 3 hours, serves six"].exists, "items: no title")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label == 'flame'")).firstMatch.exists, "items: the decorative icon is spoken")
    }
}

extension ComponentClaimTests {
    /// A tap anywhere on a pressable row presses it (#721): on the space above and below its words, its icon,
    /// its picture and its badge.
    /// The row's button is only its words, so each tap here lands outside it. A tap on a row's own action does only that,
    /// a menu there only opens, and an action that is off does nothing.
    func testATapAnywhereOnAPressableRowPressesIt() {
        let rows: [(row: String, toast: String, spots: [(name: String, spot: (CGRect) -> CGPoint)])] = [
            ("Pantry", "Opening the pantry", [("its icon", { CGPoint(x: $0.minX - 36, y: $0.midY) })]),
            ("Black bean soup", "Opening black bean soup", [
                ("the space above its words", { CGPoint(x: $0.midX, y: $0.minY - 7) }),
                ("the space below its words", { CGPoint(x: $0.midX, y: $0.maxY + 7) }),
            ]),
            ("Miso soup", "Opening miso soup", [("its picture", { CGPoint(x: $0.minX - 48, y: $0.midY) })]),
        ]
        for (row, toast, spots) in rows {
            for (name, spot) in spots {
                let app = launch("items")
                let button = app.buttons[row]
                scroll(to: button, in: app)
                let point = spot(button.frame)
                XCTAssertFalse(button.frame.contains(point), "\(name) is inside \(row)'s button, so this tap shows nothing")
                app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y)).tap()
                XCTAssertTrue(shows(toast, in: app), "a tap on \(name) didn't press the \(row) row")
            }
        }
        var app = launch("items")
        app.buttons["Save"].tap()
        XCTAssertTrue(shows("Saved the soup", in: app), "the row's action did nothing")
        XCTAssertFalse(shows("Opening black bean soup", in: app, within: 2), "the row's action opened the row too")
        app = launch("items")
        scroll(to: app.staticTexts["Low"], in: app)
        app.staticTexts["Low"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(shows("Opening the pantry", in: app), "a tap on the row's badge didn't press the row")
        // The same in its content: a badge opens the row, a button there does only its own.
        app = launch("items")
        app.staticTexts["Vegan"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(shows("Opening lentil soup", in: app), "a tap on the badge in the row's content didn't press the row")
        app = launch("items")
        app.buttons["Like"].tap()
        XCTAssertTrue(shows("Liked the soup", in: app), "the button in the row's content did nothing")
        XCTAssertFalse(shows("Opening lentil soup", in: app, within: 2), "the button in the row's content opened the row too")
        app = launch("items")
        app.buttons["More"].tap()
        XCTAssertTrue(app.buttons["Share"].waitForExistence(timeout: 10), "the row's menu didn't open")
        XCTAssertFalse(shows("Opening miso soup", in: app, within: 2), "opening the row's menu opened the row too")
        app = launch("items")
        scroll(to: app.buttons["Restock"], in: app)
        app.buttons["Restock"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertFalse(shows("Opening the pantry", in: app, within: 4), "an action that is off opened the row")
    }

    /// Rows in colours of the app's own (#913), attached in light, dark and the largest text size as `items-filled-<which>`.
    /// A tap presses the row, and one on its button does only that.
    func testRowsInTheAppsOwnColours() {
        for (name, scheme, size) in [("light", "light", nil), ("dark", "dark", nil), ("largest", "light", Self.largest)] as [(String, String, String?)] {
            let app = launch("items", size: size, scheme: scheme, extra: ["-demo", "filled"])
            XCTAssertTrue(app.buttons["Maya"].waitForExistence(timeout: 10), "\(name): no filled row")
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "items-filled-\(name)"
            shot.lifetime = .keepAlways
            add(shot)
            let react = app.buttons["React"]
            XCTAssertGreaterThanOrEqual(min(react.frame.width, react.frame.height), 43.5, "\(name): the row's button is too small to hit")
            react.tap()
            XCTAssertTrue(shows("Reacted to Maya", in: app), "\(name): the button on the filled row did nothing")
            XCTAssertFalse(shows("Opening Maya", in: app, within: 2), "\(name): the row's button opened the row too")
            app.buttons["Maya"].tap()
            XCTAssertTrue(shows("Opening Maya", in: app), "\(name): a tap on the filled row didn't press it")
        }
    }

    /// A tap below the screen's edge presses nothing, and the test for an action that is off would pass on it.
    private func scroll(to element: XCUIElement, in app: XCUIApplication) {
        let bottom = app.windows.firstMatch.frame.maxY - 60
        for _ in 0..<4 where element.frame.maxY > bottom { app.swipeUp(velocity: .slow) }
        XCTAssertLessThanOrEqual(element.frame.maxY, bottom, "\(element) is still below the screen")
    }

    private func shows(_ toast: String, in app: XCUIApplication, within seconds: TimeInterval = 10) -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", toast)).firstMatch.waitForExistence(timeout: seconds)
    }
}
