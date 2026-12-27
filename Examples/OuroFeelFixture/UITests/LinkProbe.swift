import XCTest

final class LinkProbe: XCTestCase {
    func testWhatALinkSays() {
        for bug in ["1", "0"] {
            for tap in ["How we handle", "Get help"] {
                let app = XCUIApplication()
                app.launchArguments = ["-page", "links", "-bug", bug]
                app.launch()
                _ = app.staticTexts["links.title"].waitForExistence(timeout: 30)
                if tap == "Get help" { print("PROBE TREE bug=\(bug)\n\(app.debugDescription)\nPROBE END") }
                for l in app.links.allElementsBoundByIndex {
                    print("PROBE LINK bug=\(bug) id=[\(l.identifier)] label=[\(l.label)] value=[\(String(describing: l.value))] title=[\(l.title)] placeholder=[\(l.placeholderValue ?? "nil")] frame=\(l.frame) hittable=\(l.isHittable)")
                }
                let link = app.links.matching(NSPredicate(format: "label CONTAINS %@", tap)).firstMatch
                guard link.exists else { print("PROBE TAP bug=\(bug) \(tap): no such link"); continue }
                link.tap()
                for s in [1, 3, 8] {
                    Thread.sleep(forTimeInterval: s == 1 ? 1 : s == 3 ? 2 : 5)
                    print("PROBE TAP bug=\(bug) \(tap) after \(s)s app state=\(app.state.rawValue) safari=\(XCUIApplication(bundleIdentifier: "com.apple.mobilesafari").state.rawValue)")
                }
            }
        }
    }
}
