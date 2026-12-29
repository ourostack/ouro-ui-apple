#if canImport(XCTest) && os(iOS)
public import Foundation
public import OuroFeelCore

extension OuroFeel {
    /// Nothing jumps and comes back (motion never surprises): films every frame the app draws while `action` taps, and for
    /// `seconds` after, and fails when things nobody touched went up or down together and back, or one, at rest and keeping its width, was put 20 points or more away in a single frame.
    /// ``FeelFilm/nothingJumpsAndComesBack(limit:ignoring:tabs:)`` says what passes and when it could not check. Call it for the tap an app
    /// is opened for, on a page that stays open through it, or that another slides over: it follows what is still drawn behind that. A picture before and after can't show this.
    ///
    /// The app records the film itself, so it needs the recorder, as ``recordedFilm(_:copies:timeout:during:)`` does; without
    /// it, or on a device, the result says it could not check. Give `seconds` enough for what the tap starts to finish; a film
    /// ends at 20 s. Name in `ignoring:` what is meant to bounce, and the buttons of a tab bar
    /// you drew yourself.
    public func nothingJumpsAndComesBack(for seconds: TimeInterval = 3, ignoring: [String] = [], during action: () -> Void) -> FeelResult {
        let bar = app.tabBars.firstMatch
        let tabs = bar.exists ? bar.buttons.allElementsBoundByIndex.map(\.label) : []
        var request = FeelRecording.Request(keys: [], copies: true)
        request.covered = true
        let film = recordedFilm(request) {
            action()
            pause(seconds)
        }
        var result = film.nothingJumpsAndComesBack(ignoring: ignoring, tabs: tabs)
        if result.environment == nil { result.environment = environment }
        return result
    }
}
#endif
