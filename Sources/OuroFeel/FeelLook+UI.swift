#if canImport(XCTest) && (os(iOS) || os(macOS) || os(visionOS))
public import OuroFeelCore

extension OuroFeel {
    /// Every check that needs only a look at the screen as it is, for each screen an app's walk stops on: content keeps
    /// clear of the chrome, words are whole, words keep a margin from the sides, words are for people and, with a sheet open,
    /// the sheet shows a way out and sits even.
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
        var results = if let panel {
            [clearOfChrome(on: panel, ignoring: floating), wordsAreWhole(on: panel), wordsKeepMargin(on: panel), wordsAreForPeople(on: panel)]
        } else {
            [clearOfChrome(ignoring: floating), wordsAreWhole(), wordsKeepMargin(), wordsAreForPeople()]
        }
        #if os(iOS)
        if let sheet = openSheetShowsAWayOut() { results.append(sheet) }
        if let sheet = openSheetSitsEven() { results.append(sheet) }
        #endif
        return results
    }

    /// Records every result and fails the test for each that failed, so one failure never hides the next.
    public func expect(_ results: [FeelResult], file: StaticString = #filePath, line: UInt = #line) {
        for result in results { expect(result, file: file, line: line) }
    }
}
#endif
