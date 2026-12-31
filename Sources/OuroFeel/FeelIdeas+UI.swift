#if canImport(XCTest) && (os(iOS) || os(macOS) || os(visionOS))
import Foundation
public import OuroFeelCore
public import XCTest

extension OuroFeel {
    /// There's a way to send an idea (your intent is the unit). Call it where the app opens: it presses each button in
    /// `through`, looks for "Got an idea?" on the page that opens, anywhere down it, and leaves that page open. It says so when
    /// there is none, and when it's more than one press away. When it can't press a button or see the whole page, it says that instead.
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
            let buttons = app.buttons.matching(identifier: name)
            guard buttons.firstMatch.waitForExistence(timeout: 10) else { return .noButton(name) }
            // XCTest fails the test itself when a tap can't land, so only a button that can be pressed is.
            func press() -> Bool {
                guard let button = buttons.allElementsBoundByIndex.first(where: { $0.isHittable && $0.isEnabled }) else { return false }
                button.tap()
                return true
            }
            guard goDown(until: { _ in press() }) == .there else { return .cannotPress(name) }
        }
        switch goDown(until: { holds(called, $0) }) {
        case .there: return .found
        case .end: return .missing
        case .gaveUp: return .notAllSeen
        case .unreadable: return .unreadable
        }
    }

    private enum Way { case there, end, gaveUp, unreadable }

    /// Waits for the page to open, then goes down everything on it that scrolls, until `there` or nothing is left to see. A list
    /// builds a row only as it comes near.
    private func goDown(until there: (any XCUIElementSnapshot) -> Bool) -> Way {
        let opened = Date(timeIntervalSinceNow: 5)
        var first: (any XCUIElementSnapshot)?
        while true {
            if let root = readScreen() {
                if there(root) { return .there }
                first = root
            }
            guard Date() < opened else { break }
            pause(0.5)
        }
        guard let first else { return .unreadable }
        let window = Self.mainWindow(first)
        var areas = Self.areas(first, in: window)
        #if os(iOS)
        // Something the app scrolls by its own means.
        if areas.isEmpty { areas = [window] }
        #endif
        for area in areas {
            let top = Self.rows(first, in: area)
            // Whether each look had something of the one before in it. If not, a row could have gone by unseen.
            var last = top.shown, still = 0, left = 40, whole = !top.above
            while still < 2 {
                guard left > 0 else { return .gaveUp }
                left -= 1
                #if os(macOS)
                point(area.midX, area.midY).scroll(byDeltaX: 0, deltaY: -area.height * 0.8)
                #else
                point(area.midX, area.minY + area.height * 0.75)
                    .press(forDuration: 0.05, thenDragTo: point(area.midX, area.minY + area.height * 0.15),
                           withVelocity: .default, thenHoldForDuration: 0.2) // Held, so it stops with the finger.
                #endif
                pause(0.6)
                guard let root = readScreen() else { continue }
                if there(root) { return .there }
                let now = Self.rows(root, in: area)
                still = now.shown == last ? still + 1 : 0
                if !Self.follows(now.shown, last) { whole = false }
                last = now.shown
                // It holds still with more below: the scroll never reached it.
                if still == 2, now.below || !whole { return .gaveUp }
            }
        }
        return .end
    }

    /// What scrolls up and down on screen, largest first: an iPad's Settings has two columns.
    private static func areas(_ root: any XCUIElementSnapshot, in window: CGRect) -> [CGRect] {
        var found: [CGRect] = []
        func walk(_ node: any XCUIElementSnapshot) {
            if scrollTypes.contains(node.elementType), !sideways(node) {
                let frame = node.frame.intersection(window)
                if !frame.isNull, frame.width >= 100, frame.height >= 100, !found.contains(frame) { found.append(frame) }
            }
            for child in node.children { walk(child) }
        }
        walk(root)
        return Array(found.sorted { $0.width * $0.height > $1.width * $1.height }.prefix(3))
    }

    private struct Row: Equatable { var words: String, frame: CGRect }

    /// Whether `now` is `last` scrolled by less than a screenful: a row in both that moved. A title that stays put says nothing.
    private static func follows(_ now: [Row], _ last: [Row]) -> Bool {
        last.isEmpty || now == last || now.contains { row in
            last.contains { $0.words == row.words && $0.frame.minX == row.frame.minX && $0.frame.minY != row.frame.minY }
        }
    }

    /// The words in `area` and where they are, and whether any wait above or below it.
    private static func rows(_ root: any XCUIElementSnapshot, in area: CGRect) -> (shown: [Row], above: Bool, below: Bool) {
        var shown: [Row] = [], above = false, below = false
        func walk(_ node: any XCUIElementSnapshot, _ scrolls: Bool) {
            if node.elementType == .statusBar { return }
            let frame = node.frame, words = said(node)
            let inside = scrolls || (scrollTypes.contains(node.elementType) && frame.intersects(area))
            if !words.isEmpty, !frame.isEmpty {
                if frame.intersects(area) { shown.append(Row(words: words, frame: frame)) }
                if inside, frame.midX > area.minX, frame.midX < area.maxX {
                    if frame.minY >= area.maxY { below = true }
                    if frame.maxY <= area.minY { above = true }
                }
            }
            for child in node.children { walk(child, inside) }
        }
        walk(root, false)
        return (shown, above, below)
    }

    /// A line under the control is read with it: "Got an idea?, There's an answer".
    private func holds(_ called: String, _ node: any XCUIElementSnapshot) -> Bool {
        if Self.controlTypes.contains(node.elementType), node.isEnabled, Self.said(node).localizedCaseInsensitiveContains(called) { return true }
        return node.children.contains { holds(called, $0) }
    }
}
#endif
