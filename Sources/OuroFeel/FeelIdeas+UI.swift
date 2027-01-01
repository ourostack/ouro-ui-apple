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
        var root = first, read: [CGRect] = [], passed = false
        for _ in 0..<3 {
            let window = Self.mainWindow(root)
            var areas = Self.areas(root, in: window)
            #if os(iOS)
            // Something the app scrolls by its own means.
            if areas.isEmpty, read.isEmpty { areas = [window] }
            #endif
            guard var area = areas.first(where: { area in !read.contains { FeelIdeas.isSame($0, area) } }) else { break }
            let top = Self.rows(root, in: area, window: window)
            var boxes = Self.boxes(root, in: area, window: window)
            // Whether each look had something of the one before in it. If not, a row could have gone by unseen.
            var last = top.shown, still = 0, left = 40, whole = !top.above
            while still < 2 {
                // A drag that starts on a map or a wheel moves that and not the page, which would look like the page's end.
                guard left > 0, let from = FeelIdeas.dragStart(in: area, taken: Self.takers(root, in: area)) else { return .gaveUp }
                left -= 1
                let x = area.minX + area.width * 0.03
                #if os(macOS)
                point(x, from).scroll(byDeltaX: 0, deltaY: -area.height * 0.8)
                #else
                point(x, from).press(forDuration: 0.05, thenDragTo: point(x, max(from - area.height * 0.6, area.minY + area.height * 0.1)),
                                     withVelocity: .default, thenHoldForDuration: 0.2) // Held, so it stops with the finger.
                #endif
                pause(0.6)
                guard let next = readScreen() else { continue }
                root = next
                if there(root) { return .there }
                // A sheet that isn't at its full height grows when its page is dragged.
                let window = Self.mainWindow(root)
                area = FeelIdeas.page(area, among: Self.areas(root, in: window)) ?? area
                let now = Self.rows(root, in: area, window: window)
                still = now.shown == last ? still + 1 : 0
                let up = still > 0 ? 0 : Self.moved(last, now.shown)
                if !Self.follows(now.shown, last) { whole = false }
                last = now.shown
                // A box went off the page before anything in it was read, and the row could be in there.
                let held = Self.boxes(root, in: area, window: window)
                if FeelIdeas.lost(boxes, among: held, up: up) { passed = true }
                boxes = held
                // It holds still with more below: the scroll never reached it.
                if still == 2, now.below || !whole { return .gaveUp }
            }
            read.append(area)
        }
        return passed || Self.leaves(root, unread: read) ? .gaveUp : .end
    }

    /// The boxes that scroll inside the page in `area` and may hold more than they show.
    private static func boxes(_ root: any XCUIElementSnapshot, in area: CGRect, window: CGRect) -> [CGRect] {
        var found: [CGRect] = []
        func walk(_ node: any XCUIElementSnapshot) {
            let frame = node.frame
            if holdsMore(node), frame.intersects(area), area.minX - 1 <= frame.minX, frame.maxX <= area.maxX + 1,
               !FeelIdeas.isSame(frame.intersection(window), area) { found.append(frame) }
            for child in node.children { walk(child) }
        }
        walk(root)
        return found
    }

    /// How far up the page went between two looks, by its own words that are in each just once: two boxes can hold the
    /// same ones. Nil when none of them moved.
    private static func moved(_ last: [Row], _ now: [Row]) -> CGFloat? {
        func once(_ rows: [Row]) -> [String: CGRect] {
            Dictionary(grouping: rows.filter { !$0.boxed }, by: \.words).compactMapValues { $0.count == 1 ? $0[0].frame : nil }
        }
        let after = once(now)
        let ups = once(last).compactMap { words, frame in
            after[words].flatMap { abs($0.minX - frame.minX) <= 12 && abs($0.minY - frame.minY) > 1 ? frame.minY - $0.minY : nil }
        }.sorted()
        return ups.isEmpty ? nil : ups[ups.count / 2]
    }

    /// Whether something still on screen that holds more than it shows was never read.
    private static func leaves(_ root: any XCUIElementSnapshot, unread read: [CGRect]) -> Bool {
        let window = mainWindow(root)
        func walk(_ node: any XCUIElementSnapshot) -> Bool {
            let frame = node.frame.intersection(window)
            if holdsMore(node), !frame.isEmpty, !read.contains(where: { FeelIdeas.isSame($0, frame) }) { return true }
            return node.children.contains(where: walk)
        }
        return walk(root)
    }

    private static func holdsMore(_ node: any XCUIElementSnapshot) -> Bool {
        guard scrollTypes.contains(node.elementType), !sideways(node) else { return false }
        var inside: [CGRect] = [], ends: [CGRect] = []
        let bars = scrollBars(node)
        if let screens = bars.screens, screens > 1 { return true }
        func walk(_ node: any XCUIElementSnapshot, past bars: Range<Int> = 0..<0) {
            for (index, child) in node.children.enumerated() where !bars.contains(index) {
                inside.append(child.frame)
                if child.children.isEmpty { ends.append(child.frame) }
                if !scrollTypes.contains(child.elementType) { walk(child) }
            }
        }
        walk(node, past: bars.at)
        return FeelIdeas.holdsMore(node.frame, showing: inside, items: ends)
    }

    /// Where a scroll view's own bars are among its children, and how many screens long the upright one says it is. The one
    /// that goes across lies along the foot, like a last row, whatever the box holds. A row can say a number and a percentage
    /// too, so the upright bar is told by coming last, being about as tall as the box and lying down one side (the left, when
    /// a language reads right to left), and the other only by coming straight after it.
    private static func scrollBars(_ box: any XCUIElementSnapshot) -> (at: Range<Int>, screens: Int?) {
        let children = box.children
        for (index, child) in children.enumerated().reversed() {
            let frame = child.frame, value = child.value as? String ?? ""
            guard child.elementType == .other, child.children.isEmpty, frame.width <= 40, frame.height > frame.width, frame.height >= box.frame.height / 2,
                  min(abs(frame.maxX - box.frame.maxX), abs(frame.minX - box.frame.minX)) <= 12, let bar = FeelWholeLines.scrollBar(value: value, label: child.label) else { continue }
            guard index + 1 < children.count else { return (index..<(index + 1), bar.screens) }
            // Read before the `&&`: it captures the snapshot in a closure, which a Release build refuses.
            let next = children[index + 1], type = next.elementType, label = next.label, isLeaf = next.children.isEmpty, height = next.frame.height
            let isAcross = type == .other && isLeaf && height <= 40 && label.contains(where: \.isNumber)
            return (index..<(index + (isAcross ? 2 : 1)), bar.screens)
        }
        return (0..<0, nil)
    }

    /// What keeps a drag for itself on the page in `area`: a wheel, a map, words or a list that scroll inside it, and the bars.
    private static func takers(_ root: any XCUIElementSnapshot, in area: CGRect) -> [CGRect] {
        let types: Set<XCUIElement.ElementType> = [.picker, .pickerWheel, .datePicker, .slider, .map, .textView, .tabBar, .toolbar, .navigationBar, .keyboard]
        var found: [CGRect] = []
        func walk(_ node: any XCUIElementSnapshot) {
            let frame = node.frame
            let scrolls = scrollTypes.contains(node.elementType) && !sideways(node) && area.insetBy(dx: -1, dy: -1).contains(frame)
                && !FeelIdeas.isSame(frame, area)
            if types.contains(node.elementType) || scrolls, frame.intersects(area) { found.append(frame) }
            for child in node.children { walk(child) }
        }
        walk(root)
        return found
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

    /// `boxed` words are in something that scrolls inside the page, or in nothing that scrolls.
    private struct Row: Equatable { var words: String, frame: CGRect, boxed: Bool }

    /// Whether `now` is `last` scrolled by less than a screenful: a row in both that moved. A title that stays put says nothing.
    private static func follows(_ now: [Row], _ last: [Row]) -> Bool {
        last.isEmpty || now == last || now.contains { row in
            last.contains { $0.words == row.words && abs($0.frame.minX - row.frame.minX) <= 12 && $0.frame.minY != row.frame.minY }
        }
    }

    /// The words in `area` and where they are, and whether any wait above or below it.
    private static func rows(_ root: any XCUIElementSnapshot, in area: CGRect, window: CGRect) -> (shown: [Row], above: Bool, below: Bool) {
        var shown: [Row] = [], above = false, below = false
        func walk(_ node: any XCUIElementSnapshot, _ scrolls: Bool) {
            if node.elementType == .statusBar { return }
            let frame = node.frame, words = said(node)
            // Only the page's own words: what waits in a box that scrolls inside it isn't further down the page.
            let inside = scrollTypes.contains(node.elementType) ? FeelIdeas.isSame(frame.intersection(window), area) : scrolls
            if !words.isEmpty, !frame.isEmpty {
                if frame.intersects(area) { shown.append(Row(words: words, frame: frame, boxed: !inside)) }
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
