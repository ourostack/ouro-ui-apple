#if canImport(XCTest) && os(iOS)
public import Foundation
public import OuroFeelCore
public import XCTest

extension OuroFeel {
    /// A page stays until you close it (your intent is the unit): taps `choice`, an answer on a page that has more on it,
    /// and fails if `rest`, something else on that page, has gone by the end of `seconds`. Pick a `rest` the choice
    /// doesn't scroll away or replace, such as the page's Done button. Don't use it on a menu with one choice and nothing
    /// else, which may close once the choice is made.
    public func staysOpen(afterPicking choice: XCUIElement, with rest: XCUIElement, for seconds: TimeInterval = 3) -> FeelResult {
        let before = choice.waitForExistence(timeout: 10) && rest.exists
        let names = (choice: before ? Self.name(choice) : "the choice", rest: before ? Self.name(rest) : "the rest of the page")
        var looks: [FeelStays.Look] = []
        if before {
            choice.tap()
            let start = Date()
            repeat {
                pause(0.25)
                let there = rest.exists
                looks.append(.init(t: Date().timeIntervalSince(start), there: there))
            } while Date().timeIntervalSince(start) < seconds || looks.count < 2
        }
        var result = FeelStays.check(looks, choice: names.choice, rest: names.rest, before: before)
        result.environment = environment
        return result
    }

    private static func name(_ element: XCUIElement) -> String { element.label.isEmpty ? element.identifier : element.label }
}
#endif
