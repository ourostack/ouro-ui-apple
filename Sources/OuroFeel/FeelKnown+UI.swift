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
    /// then call this: it reads the words and controls on screen, calls `answers`, touches nothing, and reads them again. It
    /// reports each sentence and button that was there before the answers and gone after, each switch or other control whose
    /// value or pick changed, and each control that was dimmed with nothing saying why. It saves a picture of both.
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
        let before = settledLines(apart: 0.5, within: 5)
        keepPicture("before the answers, on \(when)")
        let answered = answers()
        let after = answered ? settledLines(apart: 1, within: 10) : nil
        keepPicture("after the answers, on \(when)")
        var result = FeelKnown.check(before: before, after: after, answered: answered, when: when, ignoring: ignoring)
        result.environment = environment
        return result
    }

    /// The words once two looks in a row find the same ones, or the last look when they never stop changing.
    private func settledLines(apart: TimeInterval, within: TimeInterval) -> [FeelKnown.Line]? {
        let start = Date()
        var last = lines()
        while Date().timeIntervalSince(start) < within {
            pause(apart)
            let now = lines()
            if let now, !now.isEmpty, now == last { return now }
            last = now
        }
        return last
    }

    /// What an element is set to, as a person would say it. Whether it is picked is ``picked(_:_:selected:)``.
    private static func value(_ type: XCUIElement.ElementType, _ raw: Any?, words: String, selected: Bool) -> String? {
        // A date picker on the Mac has a date.
        let said = raw as? String ?? (raw as? NSNumber)?.stringValue ?? (raw as? Date)?.description ?? ""
        switch type {
        case .switch, .toggle, .checkBox: return ["1": "on", "0": "off", "2": "mixed"][said] ?? (said.isEmpty ? nil : said)
        // 0 and 1 say whether AppKit's are picked, and so do UIKit's segments and tabs. A badge of 1 isn't selected.
        case .button, .tab, .radioButton: return said.isEmpty || said == "0" || said == "1" && (Self.picksByValue || selected) ? nil : said
        // On the Mac, a text's value can be its own words.
        case .staticText: return said.isEmpty || FeelKnown.plain(said) == FeelKnown.plain(words) ? nil : said
        default: return said.isEmpty ? nil : said
        }
    }

    #if os(macOS)
    private static let picksByValue = true
    #else
    private static let picksByValue = false
    #endif

    private static func picked(_ type: XCUIElement.ElementType, _ raw: Any?, selected: Bool) -> Bool? {
        guard [.button, .tab, .radioButton].contains(type) else { return nil }
        return selected || picksByValue && (raw as? String ?? (raw as? NSNumber)?.stringValue) == "1"
    }

    private func lines() -> [FeelKnown.Line]? {
        guard let root = readScreen() else { return nil }
        let window = Self.mainWindow(root)
        var found: [FeelKnown.Line] = []
        /// The name of the first spinner or loading line inside a control.
        func sign(in node: any XCUIElementSnapshot, called name: String) -> String? {
            for child in node.children {
                let words = Self.said(child)
                if child.elementType == .activityIndicator || FeelKnown.isSign(words, inside: name) { return words }
                if let words = sign(in: child, called: name) { return words }
            }
            return nil
        }
        /// What each spinner inside a control is set to. One that turns says "1" on iOS.
        func spinnerValues(in node: any XCUIElementSnapshot) -> [String] {
            node.children.flatMap { child -> [String] in
                guard child.elementType == .activityIndicator else { return spinnerValues(in: child) }
                let raw = child.value, said = raw as? String ?? (raw as? NSNumber)?.stringValue ?? ""
                return [said.isEmpty ? "1" : said]
            }
        }
        func walk(_ node: any XCUIElementSnapshot, within: CGRect, picker: String? = nil) {
            let type = node.elementType, frame = node.frame, words = Self.said(node)
            if [.keyboard, .statusBar, .textField, .secureTextField, .searchField, .textView].contains(type) { return }
            // Read before the `&&` and `||` below: they capture `node` in a closure, which a Release build refuses.
            let isLeaf = node.children.isEmpty, raw = node.value, value = raw as? String ?? "", label = node.label
            let enabled = node.isEnabled, selected = node.isSelected
            // A scroll bar says how many pages there are, which the answers change.
            if type == .other, FeelWholeLines.scrollBar(value: value, label: label) != nil { return }
            let onScreen = FeelCover.visible(frame.intersection(within), in: window)
            // A spinner says the app is still finding out, though its own name is iOS's.
            if type == .activityIndicator { found.append(FeelKnown.Line("Loading…", onScreen: onScreen)); return }
            // A wheel seldom has a name of its own.
            if type == .pickerWheel {
                let name = [words, picker ?? ""].first { !$0.isEmpty } ?? "Picker"
                found.append(FeelKnown.Line(name, isControl: true, onScreen: onScreen, value: Self.value(type, raw, words: name, selected: selected), isPicked: nil, isEnabled: enabled))
                return
            }
            // A picker is read by its wheels, or its date and time buttons, and by its own name when it has none.
            if type == .picker || type == .datePicker, !(raw is Date) {
                let count = found.count
                for child in node.children { walk(child, within: within, picker: words.isEmpty ? picker : words) }
                if found.count > count { return }
            }
            // A cell, a tab bar and a segmented control hold their own words and buttons.
            let isControl = Self.controlTypes.contains(type) && type != .cell && type != .segmentedControl
            // A row whose words are read as one, with no button in it, is a cell or a plain element with nothing inside.
            if isControl || type == .staticText || (isLeaf && (type == .other || type == .cell)) {
                var words = words, raw = raw
                // On the Mac a button's "1" says that it is picked.
                if !Self.picksByValue, isControl, let said = raw as? String ?? (raw as? NSNumber)?.stringValue {
                    let spinners = spinnerValues(in: node)
                    if !spinners.isEmpty { raw = FeelKnown.value(said, holdingSpinnersSetTo: spinners, hasOwn: type != .button && type != .link) }
                }
                if isControl, let spinner = sign(in: node, called: words) { words = FeelKnown.words(words, holdingSpinner: spinner) }
                if !words.isEmpty {
                    found.append(FeelKnown.Line(words, isControl: isControl, onScreen: onScreen, value: Self.value(type, raw, words: words, selected: selected), isPicked: Self.picked(type, raw, selected: selected), isEnabled: enabled))
                }
                return
            }
            // A progress bar, a picture or a group can carry the loading line.
            if FeelKnown.isWaiting(words) || FeelKnown.trailsOff(words) { found.append(FeelKnown.Line(words, onScreen: onScreen)) }
            let inside = Self.scrollTypes.contains(type) ? within.intersection(frame) : within
            for child in node.children { walk(child, within: inside, picker: picker) }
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
