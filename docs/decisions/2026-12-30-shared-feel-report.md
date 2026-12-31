# Ouro Feel on Apple writes the shared report

Date: 2026-12-30. Issue: [#16](https://github.com/ourostack/ouro-ui-apple/issues/16).

Core's Ouro Feel spec 0.2.0 names scenarios, measures, launch marks, a seed and a report file. The web driver runs `history-prepend` and writes the report; launches and their marks are planned there. Apple had its own checks and its own results, so nothing could be compared.

## Decided

1. **The shared report sits beside the checks.** A `FeelCheck` says whether an app feels right and what to fix. A `FeelReportEntry` says what a named scenario measured, in the web's units. No check changes.
2. **`history-prepend` first,** because the web runs it and it has limits: the reader's message may move 1 px at most, with no shift, jump or blank frame. `FeelFilm.readersPlace` follows the message nearest the middle of the list, as the web's probe does. The recorder's film has every frame the app drew. Its first run found that `OuroMessageList` loses the reader's place on iOS 26.5 ([#874](https://github.com/ourostack/ouro-ui-apple/issues/874)), so the test expects that failure until it's fixed.
3. **The same words.** `FeelMessage.conversation` ports the web's generator, and a test holds its output to a hash of what the web's own made, for both pages of the scenario.
4. **Launch marks come from the app.** `FeelLaunch` times them from the kernel's process start, and `.feelMark` marks a view two display frames after it appears. They are written for a test only when the test asked, and each is an `OSSignposter` event named `stage`. The spec's interval named `case` isn't there yet: it would have to end when the launch does, which only the test knows, and it is the app that writes signposts. A launch run waits for the first row and the marks it is told to, then until a second passes with no new one. A mark that comes later than that, and that the test didn't name, isn't in the report. A run whose time ran out first isn't settled, and `settleFailures` says which run, why, and every mark that never came. Core added that field for this report ([ourostack/ouro-ui-core#361](https://github.com/ourostack/ouro-ui-core/issues/361)). An entry read from an older file is written back without it, because nobody recorded why.
5. **What can't be measured isn't 0.** It fails its limit and says why. Every measure the spec gives a scenario is in the entry, but for the web's own `layoutReads`. Three have only a reason: `longestFrameMs`, since the recorder's own reading of 400 rows would be counted; `forcedLayouts`, which nothing here counts; and `firstRowMs`, which the spec counts from a page's navigation, which an app doesn't have. A list on screen with no row in it is blank.
6. **`engine` is `swiftui`,** with SwiftUI's bundle version, or the system's when that can't be read.

## Prior art

- **Adopt:** core's [`standard/feel`](https://github.com/ourostack/ouro-ui-core/tree/main/standard/feel), its spec vendored and pinned for the tests.
- **Adopt:** the web driver in [ourostack/ouro-ui](https://github.com/ourostack/ouro-ui/tree/main/feel): its generator, its judging of the reader's row and its rules for runs and limits.
- **Borrow:** Apple's [`OSSignposter`](https://developer.apple.com/documentation/os/ossignposter), so marks show in Instruments.
- **Watch:** Apple's [`XCTApplicationLaunchMetric`](https://developer.apple.com/documentation/xctest/xctapplicationlaunchmetric). It times a launch, but not to an app's own first row.
