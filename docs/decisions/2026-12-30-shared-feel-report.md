# Ouro Feel on Apple writes the shared report

Date: 2026-12-30. Issue: [#16](https://github.com/ourostack/ouro-ui-apple/issues/16).

Core's Ouro Feel spec 0.1.0 names scenarios, measures, launch marks, a seed and a report file. The web driver writes them. Apple had its own checks and its own results, so nothing could be compared.

## Decided

1. **The shared report sits beside the checks.** A `FeelCheck` says whether an app feels right and what to fix. A `FeelReportEntry` says what a named scenario measured, in the web's units. No check changes.
2. **`history-prepend` first,** because the web runs it and it has limits: the reader's message may move 1 px at most, with no shift, jump or blank frame. `FeelFilm.readersPlace` follows the message nearest the middle of the list, as the web's probe does. The recorder's film has every frame the app drew. Its first run found that `OuroMessageList` loses the reader's place on iOS 26.5 ([#874](https://github.com/ourostack/ouro-ui-apple/issues/874)), so the test expects that failure until it's fixed.
3. **The same words.** `FeelMessage.conversation` ports the web's generator, and a test holds its output to a hash of what the web's own made, for both pages of the scenario.
4. **Launch marks come from the app.** `FeelLaunch` times them from the kernel's process start, and `.feelMark` marks a view two display frames after it appears. They are written for a test only when the test asked, and each is an `OSSignposter` event.
5. **What can't be measured isn't 0.** It fails its limit and says why. `longestFrameMs` is left out of the film, since the recorder's own reading of 400 rows would be counted. `firstRowMs` is left out of launches: the web counts it from the page's navigation, which an app doesn't have.
6. **`engine` is `swiftui`,** with SwiftUI's bundle version, or the system's when that can't be read.

## Prior art

- **Adopt:** core's [`standard/feel`](https://github.com/ourostack/ouro-ui-core/tree/main/standard/feel), its spec vendored and pinned for the tests.
- **Adopt:** the web driver in [ourostack/ouro-ui](https://github.com/ourostack/ouro-ui/tree/main/feel): its generator, its judging of the reader's row and its rules for runs and limits.
- **Borrow:** Apple's [`OSSignposter`](https://developer.apple.com/documentation/os/ossignposter), so marks show in Instruments.
- **Watch:** Apple's [`XCTApplicationLaunchMetric`](https://developer.apple.com/documentation/xctest/xctapplicationlaunchmetric). It times a launch, but not to an app's own first row.
