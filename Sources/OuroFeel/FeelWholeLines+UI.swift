#if canImport(XCTest) && os(iOS)
import CoreGraphics
public import OuroFeelCore
public import XCTest

extension OuroFeel {
    /// A page opens on whole lines (the content is the canvas): call it as a page or a sheet opens, before anything
    /// scrolls. When the page all but fits above a button that stays put, its last line is not sliced through its letters.
    /// ``look(on:floating:)`` runs it.
    ///
    /// It judges what is in front: the open sheet, or the page. With `panel`, by identifier, only what is on it.
    public func opensOnWholeLines(on panel: String? = nil) -> FeelResult {
        Self.screenRead.startCheck()
        var result: FeelResult
        if let root = readScreen() {
            let window = Self.mainWindow(root), front = panel.map { Self.named($0, in: root) } ?? frontLayer(of: root)
            // With the keyboard up somebody is writing, not opening a page.
            var (pages, below) = Self.keyboardTop(root) == nil ? front.map(Self.openPages) ?? ([], []) : ([], [])
            let picture = pages.contains { !FeelWholeLines.cut($0, below: below).isEmpty } ? picture() : nil
            // A drawer waiting off the screen is not below the page.
            below.removeAll { !$0.intersects(window) }
            func ink(_ strip: CGRect) -> [Bool] { picture.map { Self.ink(in: strip, of: $0, window: window) } ?? [] }
            for index in pages.indices where !FeelWholeLines.check([pages[index]], below: below, ink: ink).detections.isEmpty {
                pages[index] = pulledUp(pages[index], on: panel)
            }
            result = FeelWholeLines.check(pages, below: below, ink: ink)
            if let panel, front == nil { result.findings.append(.couldNotCheck("\"\(panel)\" was not on screen")) }
        } else {
            result = FeelWholeLines.check([], below: []) { _ in [] }
            result.findings.append(.couldNotCheck("the screen could not be read"))
        }
        // Judged again, so a finding added here decides the result.
        result = FeelResult.judged(check: result.check, passing: result.summary, failing: { _ in result.summary },
                                   measures: result.measures, findings: result.findings, environment: environment)
        return result
    }

    /// The page with what a pull up on it shows: how far it goes, and the rows made on the way. Only a page about to fail is
    /// pulled, and it is put back.
    private func pulledUp(_ page: FeelOpenPage, on panel: String?) -> FeelOpenPage {
        guard let words = page.words.last(where: { $0.frame.maxY > page.scroll.maxY }) else { return page }
        let reach = min(200, page.scroll.height * 0.7), start = CGPoint(x: page.scroll.midX, y: page.scroll.maxY - 8)
        func drag(from: CGPoint, by distance: CGFloat) {
            point(from.x, from.y).press(forDuration: 0.05, thenDragTo: point(from.x, from.y + distance),
                                        withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        drag(from: start, by: -reach)
        let held = CGPoint(x: start.x, y: start.y - reach)
        guard let root = readScreen() else {
            drag(from: held, by: reach)
            return page
        }
        var page = page
        guard let front = panel.map({ Self.named($0, in: root) }) ?? frontLayer(of: root),
              let after = Self.openPages(front).pages.first(where: { $0.scroll == page.scroll }),
              let moved = after.words.first(where: { $0.key == words.key }) else {
            // A sheet that isn't at its full height grows instead, so the pull did show more.
            drag(from: held, by: reach)
            page.pulled = .greatestFiniteMagnitude
            return page
        }
        let went = words.frame.minY - moved.frame.minY
        if went > 1 { drag(from: held, by: went + 10) }
        page.pulled = went
        page.everything += after.everything.map { $0.offsetBy(dx: 0, dy: went) }
        return page
    }

    private func frontLayer(of root: any XCUIElementSnapshot) -> (any XCUIElementSnapshot)? {
        FeelLayers.titles(app.debugDescription)?.count ?? 0 > 1 ? Self.layers(in: root).last ?? root : root
    }

    /// Every page that scrolls up and down, and what stays put around them. A web page is left out (its frames can stand
    /// for words on another page), and so is a page inside another page.
    static func openPages(_ front: any XCUIElementSnapshot) -> (pages: [FeelOpenPage], below: [CGRect]) {
        var pages: [FeelOpenPage] = [], below: [CGRect] = []
        // `page` is the index of the page around the node.
        func walk(_ node: any XCUIElementSnapshot, page: Int?, inControl: Bool) {
            let type = node.elementType, frame = node.frame, isControl = controlTypes.contains(type)
            if systemPlaced.contains(type) || [.webView, .alert, .sheet, .popover].contains(type) { return }
            var page = page
            if let bar = scrollBar(node) {
                if let page, frame.width <= 40, frame.height > frame.width { (pages[page].percent, pages[page].screens) = bar }
                return
            }
            let shows = isControl || type == .image || (type == .staticText && !said(node).isEmpty)
            if let page {
                // A map or a chart is no text, control or picture, and is still something left to see.
                if !frame.isEmpty, shows || node.children.isEmpty { pages[page].everything.append(frame) }
                if !frame.isEmpty, type == .staticText, shows, !inControl {
                    pages[page].words.append(FeelElement(key: key(node), type: "text", frame: frame, scroll: pages[page].scroll))
                }
            } else if !frame.isEmpty, shows {
                below.append(frame)
            }
            if scrollTypes.contains(type) {
                // What a page within a page holds is its own.
                if let page { return pages[page].everything.append(frame) }
                pages.append(FeelOpenPage(scroll: frame, words: [], everything: [], percent: nil, screens: nil))
                page = pages.count - 1
            }
            for child in node.children { walk(child, page: page, inControl: inControl || isControl) }
        }
        walk(front, page: nil, inControl: false)
        return (pages, below)
    }

    /// What a scroll bar, which holds its knob, tells VoiceOver: "Vertical scroll bar, 2 pages", at "0%". By its numbers, since iOS says the words
    /// in the phone's language.
    private static func scrollBar(_ node: any XCUIElementSnapshot) -> (percent: Int?, screens: Int?)? {
        func number(_ text: String) -> Int? {
            let digits = text.compactMap(\.wholeNumberValue)
            return digits.isEmpty ? nil : digits.reduce(0) { $0 * 10 + $1 }
        }
        guard node.elementType == .other, let value = node.value as? String,
              value.contains(where: { "%٪".contains($0) }),
              let percent = number(value), let screens = number(node.label) else { return nil }
        return (percent, screens)
    }
}
#endif
