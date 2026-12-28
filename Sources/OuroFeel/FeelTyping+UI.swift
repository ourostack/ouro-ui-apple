#if canImport(XCTest) && (os(iOS) || os(macOS) || os(visionOS))
import CoreGraphics
import Foundation
public import OuroFeelCore
public import XCTest

extension FeelPlaceStep {
    #if os(iOS)
    /// Turned on its side, then upright again, as two changes for ``OuroFeel/typingSurvives(_:in:typing:appHasKeys:)``.
    public static let turns = [
        FeelPlaceStep("turning to landscape") { _ in XCUIDevice.shared.orientation = .landscapeLeft },
        FeelPlaceStep("turning back to portrait") { _ in XCUIDevice.shared.orientation = .portrait },
    ]
    #else
    /// Nothing turns here: give the check a change of your own, such as a new window size.
    public static let turns: [FeelPlaceStep] = []
    #endif
}

extension OuroFeel {
    /// What you're typing survives a new shape (your place is yours): through each of `changes`, the app keeps running, the
    /// field keeps its words, and what you type next lands where the caret was.
    ///
    /// It goes through `changes` twice: with the caret in the field as it is, then with `typing` in it. `field` is the
    /// field's identifier or label; without one it's the field that has the caret when you call. The words stay in the
    /// field at the end, so choose one that sends nothing as you type.
    ///
    /// Without `changes` the device turns on its side and back. On an iPhone Duo, give it the folds, each named for the
    /// report by what it does, and a way to tell whether iOS kept the keys for itself (#460), which is not the app's doing:
    ///
    /// ```swift
    /// let hinge = try OuroDuoHinge()
    /// try hinge.set(.closed)
    /// feel.expect(feel.typingSurvives([
    ///     FeelPlaceStep("opening the Duo") { _ in try? hinge.set(.open) },
    ///     FeelPlaceStep("shutting the Duo") { _ in try? hinge.set(.closed) },
    /// ], in: "search.field", appHasKeys: { try? hinge.appHasKeys("com.example.app") }))
    /// ```
    ///
    /// It puts the caret mid-word with arrow keys. Where they do nothing (an iPhone Duo's simulator) the caret stays at the
    /// end, and the report notes that a caret put back at the end would not show.
    public func typingSurvives(_ changes: [FeelPlaceStep] = FeelPlaceStep.turns, in field: String? = nil, typing: String = "2468",
                               appHasKeys: (() -> Bool?)? = nil) -> FeelResult {
        Self.screenRead.startCheck()
        #if os(iOS)
        let onItsSide = XCUIDevice.shared.orientation.isLandscape
        // An app that quit on its side leaves the device there.
        defer { if !onItsSide, XCUIDevice.shared.orientation.isLandscape { XCUIDevice.shared.orientation = .portrait } }
        #endif
        var reads: [FeelTypingRead] = [], problems: [String] = [], notes: [String] = []
        rounds: for typed in [false, true] {
            guard takeCaret(field) else {
                problems.append("\(field.map { "\"\($0)\"" } ?? "the field") never took the caret\(typed ? " to type in it" : "")")
                break
            }
            var caret: Int?
            if typed {
                guard let at = placeCaret(field, typing: typing) else {
                    problems.append("the field never showed what was typed in it, so what it keeps can't be read")
                    break
                }
                caret = at
                if at == caretField(field).map(words)?.count {
                    notes.append("the caret was at the end of the words, so one put back at the end would not show")
                }
            }
            for change in changes {
                guard let before = caretField(field).map(words) else {
                    if !typed { break }
                    break rounds
                }
                let read = readTyping(through: change, field: field, before: before, caret: caret, appHasKeys: appHasKeys)
                reads.append(read)
                if read.quit { break rounds }
                caret = nil
                if let next = read.typed, let after = read.after {
                    caret = FeelTyping.caret(before: before, after: after, typed: next).map { $0 + 1 }
                }
            }
        }
        var result = FeelTyping.judge(reads, problems: problems, notes: notes)
        result.environment = environment
        return result
    }

    private func readTyping(through change: FeelPlaceStep, field: String?, before: String, caret: Int?,
                            appHasKeys: (() -> Bool?)?) -> FeelTypingRead {
        var read = FeelTypingRead(change: change.name, before: before, caret: caret)
        let shape = windowFrame.size
        change.run(self)
        // Asking an app that has quit for anything fails the test on its own, so its state is always read first. A crash
        // shows only once iOS has written its report.
        func gone() -> Bool { app.state == .notRunning }
        func size() -> CGSize { (try? app.snapshot()).map { Self.mainWindow($0).size } ?? shape }
        func reshaped() -> Bool {
            let now = size()
            return abs(now.width - shape.width) > FeelCover.tolerance || abs(now.height - shape.height) > FeelCover.tolerance
        }
        wait(5) { gone() || reshaped() }
        if app.wait(for: .notRunning, timeout: 3) {
            read.quit = true
            return read
        }
        read.shapeChanged = reshaped()
        wait(10) { gone() || caretField(field).map(words) == before }
        guard !gone() else {
            read.quit = true
            return read
        }
        guard let holder = caretField(field) else {
            read.fields = fields(field).map { FeelTypingField(words: words($0), hasCaret: false) }
            read.appHasKeys = appHasKeys?()
            return read
        }
        let held = words(holder)
        read.fields = fields(field).map { FeelTypingField(words: words($0), hasCaret: false) }.filter { $0.words != held }
            + [FeelTypingField(words: held, hasCaret: true)]
        guard caret != nil, held == before, let next = FeelTyping.character(notIn: before) else { return read }
        holder.typeText(String(next))
        wait(5) { gone() || words(holder) != before }
        guard !gone() else {
            read.quit = true
            return read
        }
        read.typed = next
        read.after = words(holder)
        if read.after == before { read.appHasKeys = appHasKeys?() }
        return read
    }

    /// Types `typing`, moves the caret into the middle of it and types one more character, whose place is the caret's: how
    /// many characters in it is then. Nil when the field never showed them.
    private func placeCaret(_ name: String?, typing: String) -> Int? {
        guard let field = caretField(name) else { return nil }
        let start = words(field)
        field.typeText(typing)
        guard wait(20, until: { words(field).count == start.count + typing.count }) else { return nil }
        for _ in 0..<(typing.count / 2) { field.typeKey(.leftArrow, modifierFlags: []) }
        let typed = words(field)
        guard let next = FeelTyping.character(notIn: typed) else { return nil }
        field.typeText(String(next))
        wait(10) { words(field) != typed }
        return FeelTyping.caret(before: typed, after: words(field), typed: next).map { $0 + 1 }
    }

    /// Taps the field unless one has the caret already.
    private func takeCaret(_ name: String?) -> Bool {
        if caretField(name) != nil { return true }
        let field = matching(name, "").firstMatch
        guard field.waitForExistence(timeout: timeout) else { return false }
        for _ in 0..<3 {
            field.tap()
            if wait(5, until: { caretField(name) != nil }) { return true }
        }
        return false
    }

    /// The field with the caret: the one named, or any.
    private func caretField(_ name: String?) -> XCUIElement? {
        let field = matching(name, " AND hasKeyboardFocus == true").firstMatch
        return field.exists ? field : nil
    }

    private func fields(_ name: String?) -> [XCUIElement] { matching(name, "").allElementsBoundByIndex }

    private func matching(_ name: String?, _ more: String) -> XCUIElementQuery {
        let types: [XCUIElement.ElementType] = [.textField, .secureTextField, .searchField, .textView]
        let kinds = "elementType IN {\(types.map { String($0.rawValue) }.joined(separator: ", "))}" + more
        let fields = app.descendants(matching: .any)
        guard let name else { return fields.matching(NSPredicate(format: kinds)) }
        return fields.matching(NSPredicate(format: kinds + " AND (identifier == %@ OR label == %@)", name, name))
    }

    /// An empty field reads as its placeholder.
    private func words(_ field: XCUIElement) -> String {
        let value = field.value as? String ?? ""
        return value == field.placeholderValue ? "" : value
    }
}
#endif
