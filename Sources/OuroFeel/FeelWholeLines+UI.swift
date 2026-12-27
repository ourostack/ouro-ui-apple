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
            let (pages, below) = Self.keyboardTop(root) == nil ? front.map(Self.openPages) ?? ([], []) : ([], [])
            let picture = pages.contains { !FeelWholeLines.cut($0, below: below).isEmpty } ? picture() : nil
            result = FeelWholeLines.check(pages, below: below) { strip in
                picture.map { Self.ink(in: strip, of: $0, window: window) } ?? []
            }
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
                if let page, frame.height > frame.width { (pages[page].percent, pages[page].screens) = bar }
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

    /// What a scroll bar tells VoiceOver: "Vertical scroll bar, 2 pages", at "0%". By its numbers, since iOS says the words
    /// in the phone's language.
    private static func scrollBar(_ node: any XCUIElementSnapshot) -> (percent: Int?, screens: Int?)? {
        func number(_ text: String) -> Int? { Int(text.filter(\.isNumber)) }
        guard node.elementType == .other, node.children.isEmpty, let value = node.value as? String, value.contains("%"),
              let percent = number(value), let screens = number(node.label) else { return nil }
        return (percent, screens)
    }
}
#endif
