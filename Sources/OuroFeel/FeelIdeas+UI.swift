#if canImport(XCTest) && (os(iOS) || os(macOS) || os(visionOS))
import Foundation
public import OuroFeelCore
public import XCTest

extension OuroFeel {
    /// There's a way to send an idea (your intent is the unit). Call it where the app opens: it presses each button in
    /// `through`, looks for "Got an idea?" on the page that opens, anywhere down it, and leaves that page open. It says so when
    /// there is none, and when it's more than one press away.
    ///
    /// Use ``record(_:name:film:)``: it tells, and never holds an app up.
    ///
    /// - Parameters:
    ///   - through: what to press to reach the app's help or settings, by name or accessibility identifier. Empty when the
    ///     control is on the first screen.
    ///   - called: the words on the control, in an app that says it another way.
    public func hasAWayToSendAnIdea(through: [String] = [], called: String = "Got an idea?") -> FeelResult {
        Self.screenRead.startCheck()
        var result = FeelIdeas.check(lookForIt(through, called), through: through, called: called)
        result.environment = environment
        return result
    }

    private func lookForIt(_ through: [String], _ called: String) -> FeelIdeas.Look {
        for name in through {
            let button = app.buttons[name].firstMatch
            guard button.waitForExistence(timeout: 10) else { return .noButton(name) }
            button.tap()
        }
        // The page may still be opening.
        let end = Date(timeIntervalSinceNow: 5)
        var wasRead = false
        while true {
            if let root = readScreen() {
                wasRead = true
                if holds(called, root) { return .found }
            }
            guard Date() < end else { break }
            pause(0.5)
        }
        #if os(iOS)
        // A list builds a row only as it comes near, so go down the page until it stops changing.
        var last: [String] = []
        for _ in 0..<12 {
            app.swipeUp()
            pause(0.5)
            guard let root = readScreen() else { continue }
            wasRead = true
            if holds(called, root) { return .found }
            let now = words(root)
            if now == last { break }
            last = now
        }
        #endif
        return wasRead ? .missing : .unreadable
    }

    #if os(iOS)
    private func words(_ node: any XCUIElementSnapshot) -> [String] {
        if node.elementType == .statusBar { return [] }
        return ["\(Self.said(node)) \(node.frame)"] + node.children.flatMap(words)
    }
    #endif

    /// A line under the control is read with it: "Got an idea?, There's an answer".
    private func holds(_ called: String, _ node: any XCUIElementSnapshot) -> Bool {
        if Self.controlTypes.contains(node.elementType), Self.said(node).localizedCaseInsensitiveContains(called) { return true }
        return node.children.contains { holds(called, $0) }
    }
}
#endif
