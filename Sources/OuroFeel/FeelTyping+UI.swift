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
    /// It goes through `changes` twice: with the caret in the field as it is, then with `typing` in it. The first time it
    /// types one character before the changes and after each, and deletes it again. `field` is the field's identifier or
    /// label; without one it's the field that has the caret when you call. The words stay in the field at the end, so
    /// choose one that sends nothing as you type.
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
    /// A field that neither a tap nor scrolling can reach ends the check there. The answer is "could not check", or what the
    /// app had already lost.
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
        var reads: [FeelTypingRead] = [], problems: [String] = [], undeleted = false
        var caret: Int?, tookTyping = false
        // An app that quit has no keys either, which is its own doing and not iOS's.
        func quit(on words: String?) -> Bool {
            guard app.wait(for: .notRunning, timeout: 3) else { return false }
            reads.append(FeelTypingRead(change: "typing", before: words ?? "", quit: true))
            return true
        }
        rounds: for typed in [false, true] {
            // A field that ended the first round taking nothing has been judged, and can't be given words.
            if typed, let last = reads.last, last.typed != nil, last.after == last.before { break }
            for (i, change) in changes.enumerated() {
                // The caret a change lost is taken back, so that the changes after it are still tried.
                if let instead = takeCaret(field) {
                    if !quit(on: reads.last?.after ?? reads.last?.before) {
                        problems.append("\(field.map { "\"\($0)\"" } ?? "the field") \(instead), before \(change.name)")
                    }
                    break rounds
                }
                // Only a field that took typing before can be blamed for taking none after a change (#802). One that lost the
                // caret in a change, to iOS perhaps, is tried here once it has it back.
                if caret == nil, tookTyping || (!typed && i == 0), let start = caretField(field) {
                    caret = tryCaret(field)
                    if caret == nil, quit(on: start.words) { break rounds }
                    if caret != nil {
                        tookTyping = true
                        if (typed && i > 0) || !erase(field, to: start.words) {
                            caret = caret.map { $0 + 1 }
                            undeleted = undeleted || !typed || i == 0
                        }
                    } else if caretField(field)?.words != start.words {
                        undeleted = !erase(field, to: start.words) || undeleted
                    } else if let last = reads.last {
                        // Where the tap put the caret in words isn't known, so the next change isn't judged by its place.
                        caret = start.words.isEmpty ? 0 : nil
                        reads.append(FeelTypingRead(change: last.change, before: start.words, caret: caret,
                                                    fields: [FeelTypingField(words: start.words, hasCaret: true)],
                                                    typed: FeelTyping.character(notIn: start.words), after: start.words,
                                                    keys: FeelTypingKeys(asking: appHasKeys)))
                        if typed, i == 0 { break rounds }
                    }
                }
                if typed, i == 0 {
                    let start = caretField(field)?.words
                    caret = placeCaret(field, typing: typing)
                    guard caret != nil else {
                        if !quit(on: start) {
                            problems.append(FeelTyping.neverShowed(before: start, after: caretField(field)?.words, appHasKeys: appHasKeys))
                        }
                        break rounds
                    }
                    tookTyping = true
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
                    // A field that took nothing is tried again after the next change.
                    caret = after == before.words ? read.caret : FeelTyping.caret(before: before.words, after: after, typed: next)
                    if after != before.words, typed || !erase(field, to: before.words) {
                        caret = caret.map { $0 + 1 }
                        undeleted = undeleted || !typed
                    }
                } else if read.typed != nil, !typed {
                    undeleted = true
                }
            }
        }
        var result = FeelTyping.judge(reads, problems: problems)
        if undeleted { result.findings.append(.note("a character typed to try the field couldn't be deleted, so not every change was tried with the field as it came")) }
        result.environment = environment
        return result
    }

    /// A field with the caret, its words, and what it's called.
    private typealias Caret = (field: XCUIElement, words: String, name: String)

    /// Asking an app that has quit for anything fails the test on its own, so its state is always read first. A crash
    /// shows only once iOS has written its report.
    private func gone() -> Bool { app.state == .notRunning }

    private func readTyping(through change: FeelPlaceStep, field: String?, before: Caret, caret: Int?,
                            appHasKeys: (() -> Bool?)?) -> FeelTypingRead {
        var read = FeelTypingRead(change: change.name, before: before.words, caret: caret)
        let shape = windowFrame.size
        change.run(self)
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

    /// Types one character, whose place is the caret's: how many characters in it is. Nil when the field didn't take it as typed.
    private func tryCaret(_ name: String?) -> Int? {
        guard let start = caretField(name), let one = FeelTyping.character(notIn: start.words) else { return nil }
        withoutAnimationWait { start.field.typeText(String(one)) }
        wait(20) { gone() || caretField(name).map { $0.words != start.words } ?? false }
        guard !gone() else { return nil }
        return caretField(name).flatMap { FeelTyping.caret(before: start.words, after: $0.words, typed: one) }
    }

    /// Deletes the character just typed, and says whether the field has `words` again.
    private func erase(_ name: String?, to words: String) -> Bool {
        guard !gone(), let now = caretField(name) else { return false }
        if now.words == words { return true }
        withoutAnimationWait { now.field.typeText(XCUIKeyboardKey.delete.rawValue) }
        wait(5) { gone() || caretField(name)?.words == words }
        return !gone() && caretField(name)?.words == words
    }

    /// Types `typing`, moves the caret into the middle of it and types one more character, whose place is the caret's: how
    /// many characters in it is then. Nil when the field never showed them.
    private func placeCaret(_ name: String?, typing: String) -> Int? {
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

    /// Taps the field unless one has the caret already. XCTest stops a test that taps what it can't reach, as a field was once
    /// iOS had kept the keys (#860), so this looks first. Nil once it has the caret, else what the field did instead.
    private func takeCaret(_ name: String?) -> String? {
        let never = "never took the caret"
        guard !gone() else { return never }
        if caretField(name) != nil { return nil }
        let field = matching(name, "").firstMatch
        guard field.waitForExistence(timeout: timeout) else { return never }
        for _ in 0..<3 {
            wait(5) { gone() || caretField(name) != nil || (field.exists && field.isHittable) }
            guard !gone() else { return never }
            if caretField(name) != nil { return nil }
            guard field.exists else { return never }
            if !field.isHittable {
                guard let screen = try? app.snapshot() else { return "couldn't be tapped, and the screen couldn't be read to say why" }
                guard scrollReaches(name, in: screen) == true else {
                    return "couldn't be tapped: something covers it, or it's off the screen where no scrolling brings it back"
                }
            }
            tap(field)
            if wait(5, until: { gone() || caretField(name) != nil }) { return gone() ? never : nil }
        }
        return never
    }

    /// Whether a tap would scroll to the first field of that name: it's outside what its window and scroll areas show, every one
    /// of those areas has room, and the outermost is on the screen, since nothing scrolls that one in.
    /// One in plain sight that can't be tapped is covered. Nil where there is no such field.
    private func scrollReaches(_ name: String?, in element: XCUIElementSnapshot, shown: CGRect = .infinite, room: Bool? = nil) -> Bool? {
        let frame = element.frame
        if Self.fieldTypes.contains(element.elementType), name == nil || element.identifier == name || element.label == name {
            return room == true && !shown.contains(CGPoint(x: frame.midX, y: frame.midY))
        }
        var shown = shown, room = room
        let scrolls = [.scrollView, .table, .collectionView, .webView].contains(element.elementType)
        if scrolls { room = (room ?? shown.intersects(frame)) && frame.width >= 1 && frame.height >= 1 }
        if scrolls || element.elementType == .window { shown = shown.intersection(frame) }
        for child in element.children {
            if let reaches = scrollReaches(name, in: child, shown: shown, room: room) { return reaches }
        }
        return nil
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

    private static let fieldTypes: [XCUIElement.ElementType] = [.textField, .secureTextField, .searchField, .textView]

    private func matching(_ name: String?, _ more: String) -> XCUIElementQuery {
        let kinds = "elementType IN {\(Self.fieldTypes.map { String($0.rawValue) }.joined(separator: ", "))}" + more
        let fields = app.descendants(matching: .any)
        guard let name else { return fields.matching(NSPredicate(format: kinds)) }
        return fields.matching(NSPredicate(format: kinds + " AND (identifier == %@ OR label == %@)", name, name))
    }
}
#endif
