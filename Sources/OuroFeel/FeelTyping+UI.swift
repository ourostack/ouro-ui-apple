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
        var reads: [FeelTypingRead] = [], problems: [String] = []
        rounds: for typed in [false, true] {
            var caret: Int?
            for (i, change) in changes.enumerated() {
                // The caret a change lost is taken back, so that the changes after it are still tried.
                guard takeCaret(field) else {
                    problems.append("\(field.map { "\"\($0)\"" } ?? "the field") never took the caret, before \(change.name)")
                    break rounds
                }
                if typed, i == 0 {
                    let start = caretField(field)?.words
                    caret = placeCaret(field, typing: typing)
                    guard caret != nil else {
                        // An app that quit has no keys either, which is its own doing and not iOS's.
                        if app.wait(for: .notRunning, timeout: 3) {
                            reads.append(FeelTypingRead(change: "typing", before: start ?? "", quit: true))
                        } else {
                            problems.append(FeelTyping.neverShowed(before: start, after: caretField(field)?.words, appHasKeys: appHasKeys))
                        }
                        break rounds
                    }
                }
                guard let before = caretField(field) else {
                    problems.append("the field let go of the caret before \(change.name)")
                    break rounds
                }
                let read = readTyping(through: change, field: field, before: before, caret: caret, appHasKeys: appHasKeys)
                reads.append(read)
                if read.quit { break rounds }
                caret = nil
                if let next = read.typed, let after = read.after {
                    caret = FeelTyping.caret(before: before.words, after: after, typed: next).map { $0 + 1 }
                }
            }
        }
        var result = FeelTyping.judge(reads, problems: problems)
        result.environment = environment
        return result
    }

    /// A field with the caret, its words, and what it's called.
    private typealias Caret = (field: XCUIElement, words: String, name: String)

    private func readTyping(through change: FeelPlaceStep, field: String?, before: Caret, caret: Int?,
                            appHasKeys: (() -> Bool?)?) -> FeelTypingRead {
        var read = FeelTypingRead(change: change.name, before: before.words, caret: caret)
        let shape = windowFrame.size
        change.run(self)
        // Asking an app that has quit for anything fails the test on its own, so its state is always read first. A crash
        // shows only once iOS has written its report.
        func gone() -> Bool { app.state == .notRunning }
        func reshaped() -> Bool {
            guard let now = (try? app.snapshot()).map({ Self.mainWindow($0).size }) else { return false }
            return abs(now.width - shape.width) > FeelCover.tolerance || abs(now.height - shape.height) > FeelCover.tolerance
        }
        wait(5) { gone() || reshaped() }
        if app.wait(for: .notRunning, timeout: 3) {
            read.quit = true
            return read
        }
        read.shapeChanged = reshaped()
        wait(10) { gone() || caretField(field)?.words == before.words }
        guard !gone() else {
            read.quit = true
            return read
        }
        let all = matching(field, "").allElementsBoundByIndex.compactMap(look)
        guard let holder = caretField(field) else {
            read.fields = all.map { FeelTypingField(words: $0.words, hasCaret: false) }
            read.keys = FeelTypingKeys(asking: appHasKeys)
            return read
        }
        read.fields = all.filter { $0.words != holder.words }.map { FeelTypingField(words: $0.words, hasCaret: false) }
            + [FeelTypingField(words: holder.words, hasCaret: true)]
        // A new layout may name its field differently: it's another field only while the one from before is there too.
        read.inAnotherField = holder.name != before.name && all.contains { $0.name == before.name }
        guard caret != nil, !read.inAnotherField, holder.words == before.words,
              let next = FeelTyping.character(notIn: before.words) else { return read }
        withoutAnimationWait { holder.field.typeText(String(next)) }
        wait(5) { gone() || caretField(field).map { $0.words != before.words } ?? false }
        guard !gone() else {
            read.quit = true
            return read
        }
        read.typed = next
        read.after = caretField(field)?.words
        if read.after == nil || read.after == before.words { read.keys = FeelTypingKeys(asking: appHasKeys) }
        return read
    }

    /// Types `typing`, moves the caret into the middle of it and types one more character, whose place is the caret's: how
    /// many characters in it is then. Nil when the field never showed them.
    private func placeCaret(_ name: String?, typing: String) -> Int? {
        // Asking an app that has quit for anything fails the test on its own.
        func gone() -> Bool { app.state == .notRunning }
        guard let start = caretField(name) else { return nil }
        withoutAnimationWait { start.field.typeText(typing) }
        wait(20) { gone() || caretField(name)?.words.count == start.words.count + typing.count }
        guard !gone(), let typed = caretField(name), typed.words.count == start.words.count + typing.count,
              let next = FeelTyping.character(notIn: typed.words) else { return nil }
        #if os(iOS) || os(macOS)
        for _ in 0..<(typing.count / 2) { withoutAnimationWait { typed.field.typeKey(.leftArrow, modifierFlags: []) } }
        #endif
        withoutAnimationWait { typed.field.typeText(String(next)) }
        wait(10) { gone() || caretField(name).map { $0.words != typed.words } ?? false }
        guard !gone() else { return nil }
        return caretField(name).flatMap { FeelTyping.caret(before: typed.words, after: $0.words, typed: next) }.map { $0 + 1 }
    }

    /// Taps the field unless one has the caret already.
    private func takeCaret(_ name: String?) -> Bool {
        if caretField(name) != nil { return true }
        let field = matching(name, "").firstMatch
        guard field.waitForExistence(timeout: timeout) else { return false }
        for _ in 0..<3 {
            tap(field)
            if wait(5, until: { caretField(name) != nil }) { return true }
        }
        return false
    }

    /// The field with the caret: the one named, or any.
    private func caretField(_ name: String?) -> Caret? {
        let field = matching(name, " AND hasKeyboardFocus == true").firstMatch
        return field.exists ? look(field) : nil
    }

    /// Read in one go, since reading a field that has just gone fails the test on its own. An empty field reads as its
    /// placeholder.
    private func look(_ field: XCUIElement) -> Caret? {
        guard let seen = try? field.snapshot() else { return nil }
        let value = seen.value as? String ?? ""
        return (field, value == seen.placeholderValue ? "" : value, seen.identifier.isEmpty ? seen.label : seen.identifier)
    }

    private func matching(_ name: String?, _ more: String) -> XCUIElementQuery {
        let types: [XCUIElement.ElementType] = [.textField, .secureTextField, .searchField, .textView]
        let kinds = "elementType IN {\(types.map { String($0.rawValue) }.joined(separator: ", "))}" + more
        let fields = app.descendants(matching: .any)
        guard let name else { return fields.matching(NSPredicate(format: kinds)) }
        return fields.matching(NSPredicate(format: kinds + " AND (identifier == %@ OR label == %@)", name, name))
    }
}
#endif
