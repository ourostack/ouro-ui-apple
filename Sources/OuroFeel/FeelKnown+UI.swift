#if canImport(XCTest) && (os(iOS) || os(macOS) || os(visionOS))
import CoreGraphics
import Foundation
public import OuroFeelCore
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
public import XCTest

extension OuroFeel {
    /// An app says only what it knows (the content is the canvas). Open a screen with every answer from outside held back,
    /// then call this: it reads the words and buttons on screen, calls `answers`, touches nothing, and reads them again. It
    /// reports each sentence and button that was there before the answers and gone after, and saves a picture of both.
    ///
    /// Run it on a first launch and on one with what the last launch remembered, and use ``record(_:name:film:)``: it reports,
    /// and a person or an agent looks at the pictures to say which are real. Words that say the app is still finding out,
    /// and words that carry their time ("5 minutes ago"), pass, both known in English only. So does a sentence that ends in "…".
    ///
    /// - Parameters:
    ///   - when: what the app had to go on, such as "a first launch".
    ///   - ignoring: words that go for another reason, such as a tip that goes by itself.
    ///   - answers: lets the answers in, and returns whether they came: wait for something only an answer brings.
    public func saysOnlyWhatItKnows(when: String, ignoring: [String] = [], answers: () -> Bool) -> FeelResult {
        Self.screenRead.startCheck()
        let before = settledLines(onScreen: true, apart: 0.5, within: 5)
        keepPicture("before the answers, on \(when)")
        let answered = answers()
        let after = answered ? settledLines(onScreen: false, apart: 1, within: 10) : nil
        keepPicture("after the answers, on \(when)")
        var result = FeelKnown.check(before: before, after: after, answered: answered, when: when, ignoring: ignoring)
        result.environment = environment
        return result
    }

    /// The words once two looks in a row find the same ones, or the last look when they never stop changing.
    private func settledLines(onScreen: Bool, apart: TimeInterval, within: TimeInterval) -> [FeelKnown.Line]? {
        let start = Date()
        var last = lines(onScreen: onScreen)
        while Date().timeIntervalSince(start) < within {
            pause(apart)
            let now = lines(onScreen: onScreen)
            if let now, !now.isEmpty, now == last { return now }
            last = now
        }
        return last
    }

    private func lines(onScreen: Bool) -> [FeelKnown.Line]? {
        guard let root = readScreen() else { return nil }
        let window = Self.mainWindow(root)
        var found: [FeelKnown.Line] = []
        func walk(_ node: any XCUIElementSnapshot, within: CGRect) {
            let type = node.elementType, frame = node.frame, words = Self.said(node)
            if [.keyboard, .statusBar, .textField, .secureTextField, .searchField, .textView].contains(type) { return }
            // Read before the `&&` and `||` below: they capture `node` in a closure, which a Release build refuses.
            let isLeaf = node.children.isEmpty, value = node.value as? String ?? "", label = node.label
            // A scroll bar says how many pages there are, which the answers change.
            if type == .other, FeelWholeLines.scrollBar(value: value, label: label) != nil { return }
            // A cell and a tab bar hold their own words and buttons.
            let isControl = Self.controlTypes.contains(type) && type != .cell
            // A row whose words are read as one, with no button in it, can be any element.
            if isControl || type == .staticText || (type == .other && isLeaf) {
                if !words.isEmpty, !onScreen || FeelCover.visible(frame.intersection(within), in: window) {
                    found.append(FeelKnown.Line(words, isControl: isControl))
                }
                return
            }
            let inside = Self.scrollTypes.contains(type) ? within.intersection(frame) : within
            for child in node.children { walk(child, within: inside) }
        }
        walk(root, within: window)
        return found
    }

    private func keepPicture(_ name: String) {
        guard let picture = picture() else { return }
        #if canImport(UIKit)
        let shot = XCTAttachment(image: UIImage(cgImage: picture))
        #else
        let shot = XCTAttachment(image: NSImage(cgImage: picture, size: .zero))
        #endif
        (shot.name, shot.lifetime) = ("ouro-feel \(name)", .keepAlways)
        XCTContext.runActivity(named: "Ouro Feel: \(name)") { $0.add(shot) }
    }
}
#endif
