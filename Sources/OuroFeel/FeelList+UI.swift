#if canImport(XCTest) && os(iOS)
import CoreGraphics
public import Foundation
public import OuroFeelCore
public import XCTest

extension OuroFeel {
    /// A list stays filled (the content is the canvas): from `action` on, the list named by identifier or label shows its
    /// rows for `seconds`, and never rests past its last one. Run it as the list opens, after a jump to its end, and as
    /// the keyboard comes up.
    public func listStaysFilled(_ list: String, for seconds: TimeInterval = 2, during action: (() -> Void)? = nil) -> FeelResult {
        action?()
        let start = Date()
        var looks: [FeelListLook] = []
        repeat {
            let t = Date().timeIntervalSince(start)
            if let read = readList(list) { looks.append(FeelListLook(t: t, shown: read.shown, rows: read.rows)) }
        } while Date().timeIntervalSince(start) < seconds
        var result = FeelList.check(looks, list: list)
        result.environment = environment
        return result
    }

    /// A list reaches both sides (the content is the canvas): the list named by identifier or label runs as
    /// wide as the bar over it (or the window, with none), unless something else is drawn beside it.
    public func listReachesTheSides(_ list: String) -> FeelResult {
        let read = readList(list)
        // Level with what shows of the list: a tab bar or a message box under it is no reason to be narrow.
        let beside = read.map { read in read.beside.filter { $0.maxY > read.shown.minY && $0.minY < read.shown.maxY } }
        var result = FeelList.reaches(read?.frame ?? .zero, beside: beside ?? [], window: read?.across ?? .zero, name: list)
        result.environment = environment
        return result
    }

    /// The keyboard has a way down (your intent is the unit). Call it with the keyboard up. It presses a button named for
    /// the keyboard when there is one, then drags down inside the list named by identifier or label, and passes when either
    /// puts the keyboard away.
    public func keyboardHasAWayDown(in list: String) -> FeelResult {
        Self.screenRead.startCheck()
        var ways: [(name: String, worked: Bool)] = []
        let keyboard = app.keyboards.firstMatch
        if keyboard.waitForExistence(timeout: 5) {
            let button = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'keyboard' AND NOT label CONTAINS[c] 'next'")).firstMatch
            if button.exists, button.isHittable, button.frame.maxY <= keyboard.frame.minY + 1 {
                let name = button.label // Read first: the button goes with the keyboard.
                button.tap()
                ways.append(("pressing \"\(name)\"", keyboard.waitForNonExistence(timeout: 3)))
            }
            if !ways.contains(where: \.worked), let shown = readList(list)?.shown, shown.height > 20 {
                let window = app.windows.firstMatch, origin = window.coordinate(withNormalizedOffset: .zero), top = window.frame.origin
                func at(_ y: CGFloat) -> XCUICoordinate { origin.withOffset(CGVector(dx: shown.midX - top.x, dy: y - top.y)) }
                at(shown.minY + shown.height * 0.2).press(forDuration: 0.05, thenDragTo: at(shown.maxY - 4))
                // A drag that closes the sheet takes the keyboard too, and is no way to put it down.
                let gone = keyboard.waitForNonExistence(timeout: 3)
                ways.append(("a drag down \"\(list)\"", gone && readList(list) != nil))
            }
        }
        var result = FeelList.keyboard(ways)
        result.environment = environment
        return result
    }

    struct ListRead { var across, frame, shown: CGRect, rows, beside: [CGRect] }

    /// The list from one snapshot: its frame, the part of it a person can see, its rows, and what is drawn beside it.
    /// With no name, the biggest list on screen. `across` is the bar over it, which a sheet holds in from the window's
    /// sides, or the window.
    func readList(_ list: String?) -> ListRead? {
        guard let root = readScreen() else { return nil }
        var found: (any XCUIElementSnapshot)?
        func find(_ node: any XCUIElementSnapshot, named: Bool) {
            guard found == nil else { return }
            // Read before the `||`: Xcode 26.6 refuses to read a node inside one.
            let identifier = node.identifier, label = node.label, named = named || identifier == list || label == list
            if named, Self.scrollTypes.contains(node.elementType) { found = node; return }
            for child in node.children { find(child, named: named) }
        }
        func biggest(_ node: any XCUIElementSnapshot) {
            if Self.scrollTypes.contains(node.elementType), node.frame.width * node.frame.height > (found?.frame ?? .zero).width * (found?.frame ?? .zero).height { found = node }
            for child in node.children { biggest(child) }
        }
        if list == nil { biggest(root) } else { find(root, named: false) }
        guard let found else { return nil }
        let frame = found.frame
        var across = Self.mainWindow(root), shown = frame, box: CGRect?, rows: [CGRect] = [], beside: [CGRect] = []
        func inside(_ node: any XCUIElementSnapshot) {
            let type = node.elementType, said = Self.said(node)
            if (type == .staticText && !said.isEmpty) || Self.controlTypes.contains(type) { rows.append(node.frame) }
            for child in node.children { inside(child) }
        }
        inside(found)
        func around(_ node: any XCUIElementSnapshot) {
            let type = node.elementType, at = node.frame, said = Self.said(node)
            if Self.scrollTypes.contains(type), at == frame { return }
            if type == .tabBar || type == .toolbar { return }
            if type == .keyboard, at.height > 0 { shown.size.height = min(shown.maxY, at.minY) - shown.minY; return }
            if type == .navigationBar, at.minY <= frame.midY, at.maxY > shown.minY {
                across = at
                shown = CGRect(x: shown.minX, y: at.maxY, width: shown.width, height: max(0, shown.maxY - at.maxY))
                return
            }
            if [.textField, .textView].contains(type), at.minY > shown.minY, at.minY < shown.maxY { box = at }
            if (type == .staticText && !said.isEmpty) || Self.controlTypes.contains(type), at.minY < shown.maxY { beside.append(at) }
            for child in node.children { around(child) }
        }
        around(root)
        if let box { shown.size.height = min(shown.maxY, FeelList.top(ofBox: box, beside: beside) - 8) - shown.minY }
        shown.size.height = max(0, shown.height)
        return ListRead(across: across, frame: frame, shown: shown, rows: rows, beside: beside)
    }
}
#endif
