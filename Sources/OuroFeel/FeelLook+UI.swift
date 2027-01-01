#if canImport(XCTest) && (os(iOS) || os(macOS) || os(visionOS))
import Foundation
public import OuroFeelCore

extension OuroFeel {
    /// Every check that needs no step of its own, for each screen an app's walk stops on (on iPhone and iPad two of them can
    /// pull a page a little and put it back): content keeps clear of the chrome, words are whole, words keep a margin from the sides, words are for people, a page nobody has
    /// scrolled opens on whole lines (iOS), nothing opens over the page while it is looked at (iOS) and, with a sheet open, the
    /// sheet shows a way out and sits even. What opens straight after a launch has come before this, so an app also calls
    /// ``nothingOpensUnasked(for:ignoring:)`` there.
    ///
    /// ```swift
    /// feel.expect(feel.look())
    /// ```
    ///
    /// A check of this kind added to Ouro Feel later joins it, so an app that calls this gets the check by upgrading.
    ///
    /// `on` is a panel meant to cover the page, by identifier: only what is on it is judged. `floating` names the controls
    /// meant to float over what scrolls, as `ignoring` does in ``clearOfChrome(ignoring:poses:)``; no other check skips them.
    public func look(on panel: String? = nil, floating: [String] = []) -> [FeelResult] {
        // Each result says why its own reads failed, before the next check reads.
        func read(_ result: FeelResult) -> FeelResult { Self.screenRead.explain(result) }
        #if os(iOS)
        let started = Date()
        #endif
        var results = [read(panel.map { clearOfChrome(on: $0, ignoring: floating) } ?? clearOfChrome(ignoring: floating))]
        #if os(iOS)
        // Something the test has just asked for may still be on its way.
        pause(max(0, 1.5 - Date().timeIntervalSince(started)))
        let before = popups(), watched = Date()
        midLook?()
        #endif
        let still = if let panel {
            [read(wordsAreWhole(on: panel)), read(wordsKeepMargin(on: panel)), read(wordsAreForPeople(on: panel))]
        } else {
            [read(wordsAreWhole()), read(wordsKeepMargin()), read(wordsAreForPeople())]
        }
        results += still
        #if os(iOS)
        results.append(read(opensOnWholeLines(on: panel)))
        let sheets = [openSheetShowsAWayOut().map(read), openSheetSitsEven().map(read)].compactMap { $0 }
        // Last, to watch for as long as the rest took. A screen that can't be read is already the other checks' failure.
        if let before, let now = popups() {
            var result = FeelUnasked.check(before: before, now: now, seconds: Date().timeIntervalSince(watched))
            result.environment = environment
            results.append(result)
        }
        results += sheets
        #endif
        return results
    }

    /// Records every result and fails the test for each that failed, so one failure never hides the next.
    public func expect(_ results: [FeelResult], file: StaticString = #filePath, line: UInt = #line) {
        for result in results { expect(result, file: file, line: line) }
    }
}
#endif
