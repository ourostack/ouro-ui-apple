#if canImport(XCTest) && os(iOS)
import CoreGraphics
public import Foundation
public import OuroFeelCore
public import XCTest

extension OuroFeel {
    /// Nothing opens unasked (your intent is the unit): call it straight after `app.launch()`, before the test touches
    /// anything. It watches for `seconds` and fails on any sheet, cover, alert, dialog, popover or iOS question that opens,
    /// and on a card that floats over what scrolls until somebody puts it away. Run it at a fresh launch, and at one with
    /// the state an updated person has. Name in `ignoring:` a title or button that is there because the person asked.
    public func nothingOpensUnasked(for seconds: TimeInterval = 6, ignoring: [String] = []) -> FeelResult {
        let start = Date()
        var looks: [FeelUnaskedLook] = []
        repeat {
            let t = Date().timeIntervalSince(start)
            if let (popups, cards) = opened() { looks.append(FeelUnaskedLook(t: t, popups: popups, cards: cards)) }
            pause(0.25)
        } while Date().timeIntervalSince(start) < seconds
        var result = FeelUnasked.check(looks, ignoring: ignoring)
        result.environment = environment
        return result
    }

    /// What is open over the page now; nil while the page itself isn't there to read.
    private func opened() -> (popups: [String], cards: [String])? {
        guard let root = try? app.snapshot() else { return nil }
        let layers = Self.layers(in: root)
        guard let page = layers.first else { return nil }
        // iOS's own questions are SpringBoard's, not the app's.
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.allElementsBoundByIndex.map(\.label)
        return (layers.dropFirst().map(\.words) + system, Self.cards(over: page.layer))
    }

    /// The page, which is the window's first layer with anything in it, then the one iOS adds for each thing open over it.
    static func layers(in root: any XCUIElementSnapshot) -> [(words: String, layer: any XCUIElementSnapshot)] {
        let window = root.children.filter { $0.elementType == .window }
            .max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
        return (window?.children ?? []).compactMap { layer in firstWords(in: layer).map { ($0, layer) } }
    }

    /// A layer's title, or the first words in it.
    private static func firstWords(in node: any XCUIElementSnapshot) -> String? {
        let type = node.elementType, label = node.label
        if [.alert, .sheet, .staticText, .button, .image, .textField, .textView].contains(type), !label.isEmpty { return label }
        for child in node.children {
            if let words = firstWords(in: child) { return words }
        }
        return nil
    }

    /// The buttons that put something away, drawn over what scrolls and not part of it or of a bar.
    private static func cards(over page: any XCUIElementSnapshot) -> [String] {
        var scrolls: [CGRect] = [], buttons: [(name: String, frame: CGRect)] = []
        func walk(_ node: any XCUIElementSnapshot) {
            let type = node.elementType, label = node.label, frame = node.frame
            if [.navigationBar, .toolbar, .tabBar].contains(type) { return }
            // What is in a scroll view goes with it.
            if scrollTypes.contains(type) { scrolls.append(frame); return }
            if type == .button, FeelUnasked.putsAway(label) { buttons.append((label, frame)) }
            for child in node.children { walk(child) }
        }
        walk(page)
        return buttons.filter { button in scrolls.contains { $0.contains(CGPoint(x: button.frame.midX, y: button.frame.midY)) } }.map(\.name)
    }
}
#endif
