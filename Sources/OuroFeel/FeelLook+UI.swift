#if canImport(XCTest) && (os(iOS) || os(macOS) || os(visionOS))
public import OuroFeelCore

extension OuroFeel {
    /// Every check that needs no step of its own, for each screen an app's walk stops on (on iPhone and iPad two of them can
    /// pull a page a little and put it back): content keeps clear of the chrome, words are whole, words keep a margin from the sides, words are for people, a page nobody has
    /// scrolled opens on whole lines (iOS) and, with a sheet open, the sheet shows a way out and sits even.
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
        var results = if let panel {
            [read(clearOfChrome(on: panel, ignoring: floating)), read(wordsAreWhole(on: panel)), read(wordsKeepMargin(on: panel)), read(wordsAreForPeople(on: panel))]
        } else {
            [read(clearOfChrome(ignoring: floating)), read(wordsAreWhole()), read(wordsKeepMargin()), read(wordsAreForPeople())]
        }
        #if os(iOS)
        results.append(read(opensOnWholeLines(on: panel)))
        if let sheet = openSheetShowsAWayOut() { results.append(read(sheet)) }
        if let sheet = openSheetSitsEven() { results.append(read(sheet)) }
        #endif
        return results
    }

    /// Records every result and fails the test for each that failed, so one failure never hides the next.
    public func expect(_ results: [FeelResult], file: StaticString = #filePath, line: UInt = #line) {
        for result in results { expect(result, file: file, line: line) }
    }
}
#endif
