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
            var unread: [FeelFinding] = []
            for index in pages.indices.reversed() where !FeelWholeLines.check([pages[index]], below: below, ink: ink).detections.isEmpty {
                guard let words = FeelWholeLines.cut(pages[index], below: below).first else { continue }
                if let pull = pullUp(pages[index], to: words, on: panel, window: window) {
                    pages[index] = pull
                } else {
                    pages.remove(at: index)
                    unread.append(.couldNotCheck("the page could not be read once it was pulled up to see the rest of \"\(words.key)\""))
                }
            }
            result = FeelWholeLines.check(pages, below: below, ink: ink)
            result.findings += unread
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

    /// The page with what a pull up on it shows: how far it goes, the rows made on the way, and the cut line whole. Nil when
    /// the screen could not be read. Only a page about to fail is pulled, and it is put back.
    private func pullUp(_ page: FeelOpenPage, to words: FeelElement, on panel: String?, window: CGRect) -> FeelOpenPage? {
        let reach = min(200, page.scroll.height * 0.7)
        // Along the side, where a drag lands on nothing it could turn or slide.
        func drag(from y: CGFloat, by distance: CGFloat) {
            let x = page.scroll.minX + page.scroll.width * 0.03
            point(x, y).press(forDuration: 0.05, thenDragTo: point(x, min(y + distance, window.maxY - 20)),
                              withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        func look() -> [FeelOpenPage]? {
            guard let root = readScreen(), let front = panel.map({ Self.named($0, in: root) }) ?? frontLayer(of: root) else { return nil }
            return Self.openPages(front).pages
        }
        func line(in now: FeelOpenPage) -> FeelElement? { FeelWholeLines.again(words, from: page.words, in: now.words) }
        func putBack() {
            for _ in 0..<3 {
                guard let now = look()?.first(where: { line(in: $0) != nil }), let line = line(in: now) else { return }
                // A sheet that grew comes down first, and its page after it.
                let grew = page.scroll.minY - now.scroll.minY, away = abs(grew) > 1 ? grew : words.frame.minY - line.frame.minY
                if away <= 1 { return }
                drag(from: now.scroll.minY + 20, by: away + 10)
            }
        }
        var page = page
        // A simulator can lose a drag.
        for _ in 0..<2 {
            drag(from: page.scroll.maxY - 8, by: -reach)
            guard let pages = look() else {
                putBack()
                return nil
            }
            guard let after = pages.first(where: { $0.scroll == page.scroll }), let moved = line(in: after) else {
                // A sheet that isn't at its full height grew, or the line changed as it moved: neither says what is left.
                page.pull = FeelPull(went: 0, ink: [])
                break
            }
            let went = words.frame.minY - moved.frame.minY
            page.pull = FeelPull(went: went, ink: [])
            if went < words.frame.maxY - page.scroll.maxY - 1 { continue }
            let ink = picture().map { Self.ink(in: moved.frame, of: $0, window: window) } ?? []
            if ink.isEmpty {
                putBack()
                return nil
            }
            page.pull = FeelPull(went: went, ink: ink)
            page.everything += after.everything.map { $0.offsetBy(dx: 0, dy: went) }
            break
        }
        putBack()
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
            if let index = page, type == .other, frame.width <= 40, frame.height > frame.width, let value = node.value as? String,
               let bar = FeelWholeLines.scrollBar(value: value, label: node.label) {
                (pages[index].percent, pages[index].screens) = (bar.percent, bar.screens)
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
}
#endif
