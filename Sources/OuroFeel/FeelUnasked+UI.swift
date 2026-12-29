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
        Self.screenRead.startCheck()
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
        guard let (titles, system) = layersOpen() else { return nil }
        let page = titles.count == 1 ? readScreen().flatMap { Self.layers(in: $0).first } : nil
        return (titles.dropFirst() + system, page.map(Self.cards) ?? [])
    }

    /// The sheets, covers, alerts, dialogs, popovers and iOS questions open now, nil for one with no words yet; nil while the
    /// screen can't be read.
    func popups() -> [String?]? { FeelLayers.overPage(app.debugDescription).map { $0 + (systemQuestions() as [String?]) } }

    private func layersOpen() -> (titles: [String], system: [String])? {
        guard let titles = FeelLayers.titles(app.debugDescription), !titles.isEmpty else { return nil }
        return (titles, systemQuestions())
    }

    /// iOS's own questions are SpringBoard's, not the app's.
    private func systemQuestions() -> [String] {
        XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.allElementsBoundByIndex.map(\.label)
    }

    /// What the main window holds that has anything in it. With a sheet or the like open, that is only the front one.
    static func layers(in root: any XCUIElementSnapshot) -> [any XCUIElementSnapshot] {
        let window = root.children.filter { $0.elementType == .window }
            .max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
        return (window?.children ?? []).filter(hasSomething)
    }

    private static func hasSomething(_ node: any XCUIElementSnapshot) -> Bool {
        (node.elementType != .other && !node.label.isEmpty) || node.children.contains(where: hasSomething)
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
