#if canImport(XCTest) && (os(iOS) || os(macOS) || os(visionOS))
public import CoreGraphics
public import OuroFeelCore
public import XCTest

extension OuroFeel {
    /// Words keep a margin from the screen's sides (the content is the canvas): in each pose, no text on screen is
    /// closer to a side of the window than `minimum` points, 16 by default (``FeelMargins/minimum``).
    ///
    /// Left out: text in the system's bars, keyboard and menus and the title macOS draws over a window's toolbar, whose
    /// places are the system's, and text in a row that
    /// scrolls sideways, which runs off the side on purpose. So is anything whose identifier or label is in
    /// `ignoring`, such as a caption meant to run edge to edge. A frame wider than its words passes when the picture
    /// shows them keeping the margin. Accessibility doesn't say where a notch is, so in landscape text under one still passes.
    public func wordsKeepMargin(minimum: CGFloat = FeelMargins.minimum, ignoring: [String] = [],
                                poses: [FeelPose] = [.current]) -> FeelResult {
        wordsKeepMargin(onPanel: nil, minimum: minimum, ignoring: ignoring, poses: poses)
    }

    /// ``wordsKeepMargin(minimum:ignoring:poses:)`` for a panel that covers the page, named by identifier as in
    /// ``clearOfChrome(on:ignoring:poses:)``: only its words are judged, against the window's sides.
    public func wordsKeepMargin(on panel: String, minimum: CGFloat = FeelMargins.minimum, ignoring: [String] = [],
                                poses: [FeelPose] = [.current]) -> FeelResult {
        wordsKeepMargin(onPanel: panel, minimum: minimum, ignoring: ignoring, poses: poses)
    }

    private func wordsKeepMargin(onPanel panel: String?, minimum: CGFloat, ignoring: [String], poses: [FeelPose]) -> FeelResult {
        var results: [FeelResult] = []
        for pose in poses {
            pose.apply(self)
            let read = words(on: panel, ignoring: Set(ignoring))
            var result = FeelMargins.check(read.words, window: read.window, minimum: minimum, pose: pose.name)
            if !result.detections.isEmpty {
                result = FeelMargins.check(read.words, lines: readLines(window: read.window), window: read.window, minimum: minimum, pose: pose.name)
            }
            if let panel, !read.found { result.findings.append(.couldNotCheck("\"\(panel)\" was not on screen in \(pose.name)")) }
            results.append(result)
        }
        #if os(iOS)
        if poses.contains(where: { $0.orientation != nil }) { FeelPose.portrait.apply(self) }
        #endif
        var result = FeelMargins.combine(results)
        result.environment = environment
        return result
    }

    /// Words are for people (the content is the canvas): no text on screen is an error by its own name
    /// (`CancellationError`), a bridged error's domain and code, an optional printed whole, an object's address or a placeholder
    /// nothing filled in (`%@`). Nor is a link's address, as in `Text("[Privacy](\(url))")`, where a tap does nothing.
    /// Run it where an app can fail: with the network off, on a canceled load, after a refused sign-in.
    ///
    /// Name in `ignoring`, by identifier or label, text people wrote themselves, such as a chat about code.
    public func wordsAreForPeople(ignoring: [String] = []) -> FeelResult {
        wordsAreForPeople(onPanel: nil, ignoring: ignoring)
    }

    /// ``wordsAreForPeople(ignoring:)`` for a panel that covers the page, named by identifier: only its words are judged.
    public func wordsAreForPeople(on panel: String, ignoring: [String] = []) -> FeelResult {
        wordsAreForPeople(onPanel: panel, ignoring: ignoring)
    }

    private func wordsAreForPeople(onPanel panel: String?, ignoring: [String]) -> FeelResult {
        let read = words(on: panel, ignoring: Set(ignoring))
        var result = FeelWords.check(read.labels, links: read.links)
        if let panel, !read.found { result.findings.append(.couldNotCheck("\"\(panel)\" was not on screen")) }
        result.environment = environment
        return result
    }

    /// Where the system places the words.
    static let systemPlaced: Set<XCUIElement.ElementType> = [.navigationBar, .tabBar, .toolbar, .statusBar, .keyboard, .menu, .menuBar, .touchBar]

    func words(on panel: String? = nil, ignoring: Set<String>) -> (window: CGRect, words: [FeelElement], labels: [String], links: [(label: String, address: String)], found: Bool) {
        guard let root = readScreen() else { return (.zero, [], [], [], false) }
        let window = Self.mainWindow(root)
        var found: [FeelElement] = [], labels: [String] = [], links: [(label: String, address: String)] = []
        #if os(macOS)
        let titles = Self.windowTitles(root)
        #else
        let titles: [FeelElement] = []
        #endif
        func walk(_ node: any XCUIElementSnapshot, across: Bool, list: CGRect? = nil, web: Bool = false) {
            let type = node.elementType, identifier = node.identifier, label = Self.said(node), frame = node.frame
            if Self.systemPlaced.contains(type) || ignoring.contains(identifier) || ignoring.contains(label) { return }
            if type == .staticText, !label.isEmpty {
                var text = FeelElement(key: Self.key(node), type: web ? FeelMargins.webText : "text", frame: frame, scroll: list, scrollsHorizontally: across)
                if titles.contains(text) { text.type = FeelMargins.windowTitle }
                found.append(text)
                labels.append(label)
            }
            if type == .link { links.append((label, identifier)) }
            let scrolls = Self.scrollTypes.contains(type), inner = scrolls ? Self.sideways(node) : across
            for child in node.children { walk(child, across: inner, list: scrolls && !inner ? frame : list, web: web || type == .webView) }
        }
        if let panel {
            guard let on = Self.named(panel, in: root) else { return (window, [], [], [], false) }
            walk(on, across: false)
        } else {
            walk(root, across: false)
        }
        return (window, found, labels, links, true)
    }
}
#endif
