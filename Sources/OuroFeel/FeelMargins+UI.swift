#if canImport(XCTest) && (os(iOS) || os(macOS) || os(visionOS))
public import CoreGraphics
public import OuroFeelCore
public import XCTest

extension OuroFeel {
    /// Words keep a margin from the screen's sides (the content is the canvas): in each pose, no text on screen is
    /// closer to a side of the window than `minimum` points, 16 by default (``FeelMargins/minimum``).
    ///
    /// Left out: text in the system's bars, keyboard and menus, whose places are the system's, and text in a row that
    /// scrolls sideways, which runs off the side on purpose. So is anything whose identifier or label is in
    /// `ignoring`: a row read as one element that fills the window's width with its words inset, or a caption meant to
    /// run edge to edge. Accessibility doesn't say where a notch is, so in landscape text under one still passes.
    public func wordsKeepMargin(minimum: CGFloat = FeelMargins.minimum, ignoring: [String] = [],
                                poses: [FeelPose] = [.current]) -> FeelResult {
        var results: [FeelResult] = []
        for pose in poses {
            pose.apply(self)
            let read = words(ignoring: Set(ignoring))
            results.append(FeelMargins.check(read.words, window: read.window, minimum: minimum, pose: pose.name))
        }
        #if os(iOS)
        if poses.contains(where: { $0.orientation != nil }) { FeelPose.portrait.apply(self) }
        #endif
        var result = FeelMargins.combine(results)
        result.environment = environment
        return result
    }

    /// Where the system places the words.
    static let systemPlaced: Set<XCUIElement.ElementType> = [.navigationBar, .tabBar, .toolbar, .statusBar, .keyboard, .menu, .menuBar, .touchBar]

    func words(ignoring: Set<String>) -> (window: CGRect, words: [FeelElement]) {
        guard let root = try? app.snapshot() else { return (.zero, []) }
        let window = Self.mainWindow(root)
        var found: [FeelElement] = []
        func walk(_ node: any XCUIElementSnapshot, across: Bool) {
            let type = node.elementType, identifier = node.identifier, label = node.label, frame = node.frame
            if Self.systemPlaced.contains(type) || ignoring.contains(identifier) || ignoring.contains(label) { return }
            if type == .staticText, !label.isEmpty {
                found.append(FeelElement(key: Self.key(node), type: "text", frame: frame, scrollsHorizontally: across))
            }
            let inner = Self.scrollTypes.contains(type) ? Self.sideways(node) : across
            for child in node.children { walk(child, across: inner) }
        }
        walk(root, across: false)
        return (window, found)
    }
}
#endif
