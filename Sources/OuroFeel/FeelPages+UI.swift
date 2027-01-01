#if canImport(XCTest) && os(iOS)
import CoreGraphics
import Foundation
public import OuroFeelCore
public import XCTest

extension OuroFeel {
    /// Saves every page on the tab bar, each from its top to its end, as a picture and an element tree per screenful.
    /// `scripts/feel-too-much.py` reads them to tell a builder what grew since the last release and what gets in a
    /// newcomer's way. It judges nothing about the pages: it fails when one could not be opened or read to its end, so none
    /// is left out without anybody knowing. Save a screen that is on no tab with ``savePage(_:)``, and each step
    /// of a first run as "First run 1: …", and each step of the app's main job as "Main job 1: …", from the
    /// screen the app opens on, before any tap, then one after each tap: the report says when there are none.
    /// A test that ends on the job's last step then goes back to that first screen and saves it again, as "After the main job".
    public func savePages() -> FeelResult {
        Self.screenRead.startCheck()
        let bar = app.tabBars.firstMatch
        // Tabs shrink into one, with Search beside it if there is one, as a page scrolls or while a Search tab is open, and the
        // others would go unsaved. A tap on it brings them back, and does no harm in an app with two tabs.
        if bar.waitForExistence(timeout: timeout), bar.buttons.count <= 2 {
            if let open = selectedTab() { bar.buttons.element(boundBy: open.index).tap() } else { bringBackTheTabs(2) }
            _ = settled { bar.buttons.allElementsBoundByIndex.map(\.label).joined(separator: "\n") }
        }
        let tabs = bar.exists ? bar.buttons.allElementsBoundByIndex.map(\.label) : []
        guard !tabs.isEmpty else {
            // A shut iPhone Duo has its tabs in a toolbar down its side. The page that's open is the one that has to fit it (#736).
            let open = app.toolbars.buttons.matching(NSPredicate(format: "selected == true")).firstMatch
            if open.exists, !open.label.isEmpty { return savePage(open.label) }
            return saved(0, [.couldNotCheck("there is no tab bar to go through: open each page and call savePage(_:)")])
        }
        var findings: [FeelFinding] = []
        // By place: iOS can rename a tab's button after a tap.
        for (place, name) in tabs.enumerated() {
            bringBackTheTabs(tabs.count)
            let tab = bar.buttons.element(boundBy: place)
            guard tab.waitForExistence(timeout: timeout) else { findings.append(.couldNotCheck("the \(name) tab went away")); continue }
            tab.tap()
            guard opens(place, of: tabs.count) else { findings.append(.couldNotCheck("the \(name) tab did not open")); continue }
            findings += savePage(name).findings
        }
        return saved(tabs.count, findings)
    }

    /// Whether the tab at `place` opens after its tap: its button is selected, or it was a Search tab that turned into its
    /// field, which takes its button off the bar and shrinks the others into one (iOS 26).
    private func opens(_ place: Int, of count: Int) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        repeat {
            if app.tabBars.firstMatch.buttons.count < count {
                if app.searchFields.firstMatch.exists { return true }
            } else if selectedTab()?.index == place {
                return true
            }
            pause(0.2)
        } while Date() < end
        return false
    }

    /// Brings every tab back after a Search tab turned into its field: puts the keyboard away with the button beside the
    /// field, then taps the one the others shrank into, which the keyboard covers. Does nothing while all `count` are there.
    private func bringBackTheTabs(_ count: Int) {
        let bar = app.tabBars.firstMatch, field = app.searchFields.firstMatch
        for _ in 0..<3 where bar.buttons.count < count {
            if app.keyboards.firstMatch.exists, field.exists {
                // By place, right beside the field, since its name is in the phone's language and it's on the left in some.
                let row = field.frame
                app.buttons.allElementsBoundByIndex.first {
                    let place = $0.frame, gap = max(place.minX - row.maxX, row.minX - place.maxX)
                    return abs(place.midY - row.midY) < 10 && gap >= 0 && gap < 30 && $0.isHittable
                }?.tap()
            } else if bar.buttons.firstMatch.exists {
                bar.buttons.firstMatch.tap()
            }
            let end = Date().addingTimeInterval(3)
            while bar.buttons.count < count, Date() < end { pause(0.2) }
        }
    }

    /// Saves the page on screen as `name`, from its top to its end, and goes back to its top. See ``savePages()``.
    public func savePage(_ name: String) -> FeelResult {
        defer { follow(name) }
        let window = app.windows.firstMatch
        func tabs() -> Int { app.tabBars.firstMatch.buttons.count }
        let top = whereItSettles(), topTabs = tabs()
        var place = top, looks = 0, atEnd = false, room = true
        while !atEnd, looks < 40 {
            attach(name, looks)
            looks += 1
            guard let start = lowest(in: window) else { room = false; break }
            dragAlongTheSide(from: start, to: 0.3)
            let now = whereItSettles()
            atEnd = FeelPageScroll.isSame(now, place)
            place = now
        }
        // No further than the top: one more drag down closes a sheet. Tabs that shrank are brought back even when the page
        // never moved, or savePages() would take the ones left for all of them.
        for _ in 0..<looks where !FeelPageScroll.isSame(place, top) || tabs() < topTabs { dragAlongTheSide(from: 0.3, to: 0.85); place = whereItSettles() }
        guard room else { return saved(1, [.couldNotCheck("the keyboard leaves too little of \(name) to scroll it, so its end was not read")]) }
        return saved(1, atEnd ? [] : [.couldNotCheck("\(name) was still moving after \(looks) screenfuls, so its end was not read")])
    }

    /// Along the side, a drag scrolls the page and lands on nothing it could turn or slide.
    func dragAlongTheSide(from: CGFloat, to: CGFloat) {
        let window = app.windows.firstMatch, frame = window.frame
        let across = (FeelPageScroll.side(of: frame, in: frame) - frame.minX) / max(frame.width, 1)
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: across, dy: from))
        start.press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: across, dy: to)), withVelocity: .default, thenHoldForDuration: 0.1)
    }

    /// How far down `window` a drag up can start: above the keyboard and a search field standing on it, neither of which
    /// scrolls the page. Nil when that leaves no room for a drag.
    private func lowest(in window: XCUIElement) -> CGFloat? {
        let keyboard = app.keyboards.firstMatch, field = app.searchFields.firstMatch
        guard keyboard.exists else { return 0.75 }
        let top = keyboard.frame.minY, height = window.frame.height
        var edge = top - FeelStrip.keyboardGlass
        if field.exists {
            let row = field.frame
            if row.minY < top, top - row.maxY < 120 { edge = min(edge, row.minY) }
        }
        let start = min(0.75, (edge - 20) / max(height, 1))
        return start >= 0.4 ? start : nil
    }

    /// Where the page is once a drag is over, leaving out what goes on moving by itself.
    func whereItSettles() -> String {
        var reads = [settled(whereThingsAre)]
        for _ in 0..<3 { pause(0.3); reads.append(whereThingsAre()) }
        return FeelPageScroll.place(reads)
    }

    private func whereThingsAre() -> String { FeelPageScroll.things(app.debugDescription) }

    private func attach(_ name: String, _ look: Int) {
        let tree = XCTAttachment(string: app.debugDescription), picture = XCTAttachment(screenshot: app.screenshot())
        tree.name = "feel-page \(name) \(look).txt"
        picture.name = "feel-page \(name) \(look).png"
        XCTContext.runActivity(named: "Ouro Feel: \(name), look \(look)") { activity in
            for one in [tree, picture] { one.lifetime = .keepAlways; activity.add(one) }
        }
    }

    private func saved(_ pages: Int, _ findings: [FeelFinding]) -> FeelResult {
        FeelResult.judged(check: "every page saved", passing: "\(pages) \(pages == 1 ? "page" : "pages") saved to the end", failing: { "\($0) pages not saved" },
                          measures: ["pages": Double(pages)], findings: findings, environment: environment)
    }
}
#endif
