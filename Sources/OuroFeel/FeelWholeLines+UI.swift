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
                let (pulled, isBack) = pullUp(pages[index], at: index, to: words, on: panel, window: window)
                if let pulled {
                    pages[index] = pulled
                } else {
                    pages.remove(at: index)
                    unread.append(.couldNotCheck("the page could not be read once it was pulled up to see the rest of \"\(words.key)\""))
                }
                if !isBack {
                    unread.append(.couldNotCheck("the page was pulled up to see the rest of \"\(words.key)\" and did not go back, "
                        + "so what is checked after this may start further down"))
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

    /// The page, the `index`th in front, with what a pull up on it shows: how far it goes, the rows made on the way, and
    /// the cut line whole. Nil when the screen could not be read. Only a page about to fail is pulled; `isBack` says
    /// whether it is where it was.
    private func pullUp(_ page: FeelOpenPage, at index: Int, to words: FeelElement, on panel: String?,
                        window: CGRect) -> (page: FeelOpenPage?, isBack: Bool) {
        // Along the side, where a drag lands on nothing it could turn or slide.
        func drag(from y: CGFloat, by distance: CGFloat) {
            let x = page.scroll.minX + page.scroll.width * 0.03
            point(x, y).press(forDuration: 0.05, thenDragTo: point(x, min(y + distance, window.maxY - 20)),
                              withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        func look() -> FeelOpenPage? {
            guard let root = readScreen(), let front = panel.map({ Self.named($0, in: root) }) ?? frontLayer(of: root) else { return nil }
            let pages = Self.openPages(front).pages
            return index < pages.count ? pages[index] : nil
        }
        /// How far the words went up; nil when none of them can be told again.
        func went(_ now: FeelOpenPage) -> CGFloat? {
            for one in [words] + page.words {
                if let again = FeelWholeLines.again(one, from: page.words, in: now.words) { return one.frame.minY - again.frame.minY }
            }
            return nil
        }
        func putBack() -> Bool {
            for tries in 0...3 {
                guard let now = look() else { return false }
                // A sheet that grew comes down first, and its page after it.
                let grew = page.scroll.minY - now.scroll.minY
                guard let away = abs(grew) > 1 ? grew : went(now) else { return false }
                if abs(away) <= 1 { return true }
                // No further than the top: one more drag down closes a sheet. From the middle, since a page can start
                // under the clock.
                if away < 0 || tries == 3 { return false }
                drag(from: now.scroll.intersection(window).midY, by: away + 10)
            }
            return false
        }
        var pulled = page
        // A simulator can lose a drag.
        for _ in 0..<2 {
            drag(from: page.scroll.maxY - 8, by: -min(200, page.scroll.height * 0.7))
            guard let after = look() else { return (nil, putBack()) }
            guard after.scroll == page.scroll, let line = FeelWholeLines.again(words, from: page.words, in: after.words) else {
                // A sheet that isn't at its full height grew, or the line changed as it moved: neither says what is left.
                pulled.pull = FeelPull(went: 0, ink: [])
                break
            }
            let went = words.frame.minY - line.frame.minY
            pulled.pull = FeelPull(went: went, ink: [])
            if went < words.frame.maxY - page.scroll.maxY - 1 { continue }
            let ink = picture().map { Self.ink(in: line.frame, of: $0, window: window) } ?? []
            if ink.isEmpty { return (nil, putBack()) }
            pulled.pull = FeelPull(went: went, ink: ink)
            pulled.everything += after.everything.map { $0.offsetBy(dx: 0, dy: went) }
            break
        }
        return (pulled, putBack())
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
            // Read before the `&&` and `||` below: they capture `node` in a closure, which a Release build refuses.
            let said = type == .staticText ? Self.said(node) : "", isLeaf = node.children.isEmpty
            let shows = isControl || type == .image || !said.isEmpty
            if let page {
                // A map or a chart is no text, control or picture, and is still something left to see.
                if !frame.isEmpty, shows || isLeaf { pages[page].everything.append(frame) }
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
