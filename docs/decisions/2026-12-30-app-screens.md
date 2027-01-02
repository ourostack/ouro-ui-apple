# 2026-12-30: OuroScreen, an app's own screen drawn from core's tree

Status: preview. Issue: [#777](https://github.com/ourostack/ouro-ui-apple/issues/777).

## Context

Core decided that [an app's own screens use the composed tree, with their own components and typed events](https://github.com/ourostack/ouro-ui-core/blob/main/docs/decisions/2026-12-29-screen-components.md). Its rules are in `src/screen.mts`, and its cases are vendored in `Tests/OuroA2UITests/Screen`. Ari, 30 December 2026, on the first app to use it: "this is a dogfood for getting this "build once for native everywhere" thing working so we can use it for more apps etc". This record holds only what Apple's had to settle.

## Decision

1. **Two ways in, and an app needs one.** `OuroAppParts` draws the screen when `OuroApp` runs the shared code. `OuroScreen` is for an app that runs its own, and has web's shape: a tree in, and `onEvent` returns the next. Both draw with the same views. The queue of events isn't shared, because `OuroApp`'s host has its own, which core's host cases test.
2. **`OuroScreenCatalog` is the host's rules as it stands.** An app writes no rules for a screen of Ouro's parts, and it gives the same catalog wherever a tree is checked.
3. **It lives in `OuroA2UI`, but `ComposedSurface` never draws it.** The tree, its JSON and its `Text` and `Stack` are already there. An agent's catalog with a dotted name is refused by every function that takes one.
4. **A part of yours that nothing draws is a problem, not a gap on the screen.** `OuroScreen` tells `onProblems` and keeps the last good tree. `OuroAppParts` stops a debug build, because by then the host has already accepted the tree. A release draws nothing there.
5. **Focus is put back after a redraw.** SwiftUI makes a new view when a part moves to another parent, and focus goes with the old one. The screen remembers which id had the keyboard's focus or VoiceOver's, and gives it back. An app's own part loses its `@State` in such a move, so the tree must hold what has to last.
6. **`Screen.Button` is `OuroButton`,** with nothing of its own but where the press goes and how it arrived.
7. **`Screen.Item` is `OuroItem`, and what only shows something in a pressable row gives its tap to the row.** The row's press area is behind its content, so a badge, words or a card there let a tap through, and a button keeps its own. A gesture around the row would also fire on a `Menu` in it. Only the app knows whether a part of its own takes a tap, so one that doesn't says `.allowsHitTesting(false)`.
8. **`Screen.Page` is `OuroPage`, and it owns the bar.** On iPhone and iPad it brings a `NavigationStack`, so the bar and the pull are the system's. On a Mac it draws the bar itself: Tab reaches what is in a window's toolbar last, and the refresh button has to come first. For the same reason a Mac page sets no window title; the app names its window.
9. **A refresh lasts until the app has answered it.** The host's `.answered` effect says when everything an event changed has been drawn. Ending the spinner when the tree changes would end it too soon when something else changed the tree, and never when nothing did.
10. **A reader's row is kept in place by its id.** SwiftUI's own scroll anchoring holds an offset or an edge, so rows that come in above push what is being read down. The page compares where each row was and is, and scrolls by the difference in the same frame. It needs the real height of every row, so the page isn't lazy.
11. **Two places differ from web.** On iPhone and iPad the refresh button shows only when there is a pointer, because a pull is how people refresh there. A title too long for the bar becomes the first line of the page, so it is never cut off.
12. **An app sets its own light or dark with `ouroColorScheme`.** `preferredColorScheme` makes SwiftUI's hosting controller answer for the status bar without asking the page's navigation controller, so a brown bar in light mode had a black clock. [A probe](https://github.com/ourostack/ouro-ui-apple/actions/runs/53267414898) tried seven ways around it. Only changing that controller's class while the app runs worked everywhere, and a library shouldn't do that to SwiftUI. `ouroColorScheme` sets the style on the window instead, where the clock follows the page. An app that keeps `preferredColorScheme` gets a clock that follows its scheme.
13. **`Screen.TextField` is `OuroTextField`, and the screen holds what was typed, by id.** SwiftUI makes a new field when it moves to another parent, and a `@State` in it would lose the words. The same object numbers the edits and decides when a tree's `text` may replace them, by [core's rules](https://github.com/ourostack/ouro-ui-core/blob/main/docs/decisions/2026-12-29-screen-components.md). The pause is 400 ms, as on web.
14. **A half-composed word is read from the system's own field.** SwiftUI doesn't say that a word is still being put together in Japanese, for example. A new text would throw it away, so the tree waits until it is finished, and a press finishes it first.
15. **What was typed counts after its field, or the whole screen, has gone.** `OuroScreen` checks it against the last tree that had the field. It skips words the app's tree already confirms, so a press while the app is busy doesn't tell it twice.
16. **A field numbers its next edit past the tree's, and a tree with a newer edit than its own isn't told again.** Two windows can show one host. With numbers of its own, one window's "B 1" passed for the other's "Ada 1" and was lost, and a window left alone told its old words again over newer ones.
17. **A moved field gets the person's place back with its focus.** A Mac selects all of a field that takes focus, so the next key would have replaced the text.

**Left out:** `Screen.AgentCard` and the other parts, which come one at a time from core's specs.

## How it's proved

- `ScreenCaseTests` runs each of core's cases and compares the problems' paths and words.
- `ScreenRunTests` covers what a list of cases can't: events that wait, trees published meanwhile, an answer that can't be drawn.
- `ScreenButtonReplayTests` presses the real button in a Mac window by click, Space and assistive press. It also taps twice on a button the first tap turns off, and on "Delete 3 photos" just before it says five. The rows of `item.spec.json` are tabbed through and clicked the same way.
- `ScreenTypingTests` types, composes Japanese and presses Return in the real field of a Mac window, while trees arrive early, late and after a restart. `ScreenHalfWordTests` covers the order an iPhone reports a composed word in, with a stand-in for the keyboard.
- `PageTests` adds rows above somebody halfway down a real scroll view and measures that nothing moved. `PageReplayTests` refreshes by click, Space, Command-R and assistive press in a Mac window, and the gallery's tests by touch and Command-R on an iPhone. Each asks once.
- The gallery's `screen` page types a name and presses a button straight after. It and the `page` page go through the accessibility audit in light, dark and the largest text, `page` with and without a colour of its own.

## Prior art

Core's record has the wider survey: Redwood, Crux, Elm, React Native's `TextInput`, LiveView.

| Find | Mark | Why |
| --- | --- | --- |
| [Web's `OuroScreen`](https://github.com/ourostack/ouro-ui/pull/7629) | adopt | The same names, the same order of checks and the same answers to what arrives meanwhile. |
| `ComposedSurface` here | borrow | It already draws `Text`, `Stack` and the other parts that only show something. |
