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
    public func savePages() -> FeelResult {
        Self.screenRead.startCheck()
        let bar = app.tabBars.firstMatch
        let tabs = bar.waitForExistence(timeout: timeout) ? bar.buttons.allElementsBoundByIndex.map(\.label) : []
        guard !tabs.isEmpty else { return saved(0, [.couldNotCheck("there is no tab bar to go through: open each page and call savePage(_:)")]) }
        var findings: [FeelFinding] = []
        // By place: iOS can rename a tab's button after a tap.
        for (place, name) in tabs.enumerated() {
            let tab = bar.buttons.element(boundBy: place)
            guard tab.waitForExistence(timeout: timeout) else { findings.append(.couldNotCheck("the \(name) tab went away")); continue }
            tab.tap()
            guard tab.wait(for: \.isSelected, toEqual: true, timeout: timeout) else { findings.append(.couldNotCheck("the \(name) tab did not open")); continue }
            findings += savePage(name).findings
        }
        return saved(tabs.count, findings)
    }

    /// Saves the page on screen as `name`, from its top to its end, and goes back to its top. See ``savePages()``.
    public func savePage(_ name: String) -> FeelResult {
        let window = app.windows.firstMatch
        // Along the side, where a drag scrolls the page and lands on nothing it could turn or slide.
        func drag(from: CGFloat, to: CGFloat) {
            let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: from))
            start.press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: to)), withVelocity: .default, thenHoldForDuration: 0.1)
        }
        let top = whereItSettles()
        var place = top, looks = 0, atEnd = false
        while !atEnd, looks < 40 {
            attach(name, looks)
            looks += 1
            drag(from: 0.75, to: 0.3)
            let now = whereItSettles()
            atEnd = FeelPageScroll.isSame(now, place)
            place = now
        }
        // No further than the top: one more drag down closes a sheet.
        for _ in 0..<looks where !FeelPageScroll.isSame(place, top) { drag(from: 0.3, to: 0.85); place = whereItSettles() }
        return saved(1, atEnd ? [] : [.couldNotCheck("\(name) was still moving after \(looks) screenfuls, so its end was not read")])
    }

    /// Where the page is once a drag is over, leaving out what goes on moving by itself.
    private func whereItSettles() -> String {
        var reads = [settled(whereThingsAre)]
        for _ in 0..<3 { pause(0.3); reads.append(whereThingsAre()) }
        return FeelPageScroll.place(reads)
    }

    /// Where everything with a name is, without what it says: a time that ticks is not a page that scrolls.
    private func whereThingsAre() -> String {
        app.debugDescription.split(separator: "\n").filter { $0.contains(", label: '") }
            .compactMap { line in line.firstRange(of: "{{").flatMap { open in line.firstRange(of: "}}").map { String(line[open.lowerBound..<$0.lowerBound]) } } }
            .joined(separator: "\n")
    }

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
