# 2026-12-27: core's behaviour cases run on a Mac with real input

Status: accepted. Apple's side of core's behaviour replay (#315), for the grid in ourostack/ouro-ui#6207.

## Context

Core's specs say what Button, Switch, Select and Dialog do, step by step: an input goes in, and the state an agent reads, the events the app hears, where focus is and what is announced come out. Fifteen cases are vendored in `Tests/OuroHXTests/Specs`, and #646 ported core's comparison. Nothing yet did the steps on this kit's own components.

An iPhone simulator can't do them all. Its Tab moves only between text fields unless Full Keyboard Access is on, and CI's runner loses keys ([2026-12-14](2026-12-14-keyboard-and-focus.md), decision 4). A Mac window has every input the cases name, needs no simulator, and runs in a job that is already on.

## Decision

1. **The cases run in a Mac window, inside the unit tests.** `ReplayWindow` holds the component in a window nobody sees that acts as the key window of the active app, and sends it AppKit's own key and mouse events and accessibility presses. `ReplayStage` has a page for each case and reads what came of each step. `ReplayKitTests` prints one line per case, which the grid reads from the log of the job `Build, test, DocC and gallery …`.
2. **They run alone, and only when asked** (`OURO_REPLAY=1`), because the window changes how the whole process sees focus and its menus show on screen. CI's step first turns keyboard navigation on for its own runner. Never do that on a Mac someone uses.
3. **A click in an open menu is sent only on CI's runner before macOS 27.** There a menu takes only the system's own mouse events, and those move the Mac's real pointer. Anywhere else before macOS 27 that case fails and says why.
4. **A step that can't be sent is a failure,** printed on the case's line, never a skip.
5. **What the cases found is fixed in the kit, on a Mac only:**
   - Tab left an open dialog for the controls behind it. Three unseen stops (`OuroFocusEdges`) now send it round inside the panel, and focus starts on the content.
   - Focus didn't go back once a dialog closed. `OuroFocusReturn` now returns the keyboard's focus to what had it when the dialog opened. That is the button that opened it when a key pressed it; a click on a Mac's button doesn't focus it.
   - A dialog wasn't announced, and had no name an agent could read. Now it has both. Its description waits for its title to be said.
   - The app couldn't hear how a dialog closed, or hide its title. `onClose` and `hideTitle` do that, on every platform.
   - Return didn't press a focused button. A Mac's own buttons take only Space; `OuroButton` and the dialog's and sheet's Close take both, as the cases say. The kit's other buttons still take only Space.
   - A select's menu ignored Return and opened with nothing highlighted, and its symbol was a second menu button to VoiceOver. Return now opens it, it opens on the chosen option, and the symbol is drawn over the menu.
   - On macOS 26 a select's menu ignored the arrows and an assistive press, and dropped a highlight set before the menu had finished drawing. The arrows now open it, a press scrolls its box into view and clicks it unless another control lies over it, and the kit looks again until the highlight stays. Since 2026-12-31 a key opens the menu of a Mac's own pop-up button instead, over the box, which starts on the chosen option by itself. The kit had pressed Down to get there, and one of those keys could outlive the menu and open it again after a quick Return (#873).
   - An assistive press on a switch did nothing, nor on a checkbox, which is built the same way.
   - On macOS 26 an option that can't be chosen could be, from the keyboard. Now the menu passes it by.
   - A dialog with no description opened with focus on Close. It now starts on the content.
   - Since 2026-12-29 (#821, #822): focus went back to a text field with all of its text selected, so the next key replaced what the person had typed. `OuroFocusReturn` now puts the caret or selection back where it was, or the caret at the end if the text changed length meanwhile. And Escape closed the dialog underneath another; whichever surface hears it, `OuroOpenSurface` now closes the one opened last in that window, on every platform.
6. **What this kit must do that no core case says has its own tests beside the cases:** a closed option, a select scrolled away or covered, an assistive press on a plain button and on a checkbox, Tab with text fields behind a dialog, Tab with keyboard navigation off, as a Mac comes, typing on after a dialog closes, and Escape with one dialog over another. They print no line, so the grid counts only core's cases, and CI fails when one of them never ran.

## Prior art

Checked 2026-12-27.

| Prior art | Verdict | What we take |
|---|---|---|
| Core's behaviour cases and comparison ([ourostack/ouro-ui-core](https://github.com/ourostack/ouro-ui-core), `standard/hx`) | adopt | The steps, what each must do, and the words of each problem |
| Android's replay ([ourostack/ouro-ui-android#125](https://github.com/ourostack/ouro-ui-android/pull/125)) | adopt | One printed line per case, a failure for a step that can't be sent |
| The gallery's Mac press test (`.github/workflows/gallery-mac-presses.yml`) | borrow | Keyboard navigation turned on for a throwaway runner. It drives a whole app through XCUITest; the cases need none |
| Base UI's [Dialog](https://base-ui.com/react/components/dialog), which web uses | borrow | Unseen focusable stops at a panel's edges that send Tab round |
| AppKit's [`NSWindow.selectNextKeyView(_:)`](https://developer.apple.com/documentation/appkit/nswindow/selectnextkeyview(_:)) | adopt | The Mac's own order of controls, so a dialog needs no list of its own. `selectKeyView(following:)` does the same on macOS 26, but on macOS 15 it passes SwiftUI's buttons by ([run 52274238493](https://github.com/ourostack/ouro-ui-apple/actions/runs/52274238493)) |

## Consequences

- The lines say what a Mac does, not an iPhone. The gallery's UI tests still cover Escape, reading order and VoiceOver's return there.
- A component that loses one of these behaviours turns `main` red, and the grid shows which case.
- A new behaviour case in core fails here until `ReplayStage` has its page.
- The confirm dialog and a dialog inside a dialog have no case, so nothing checks Tab in them; `DialogTypingTests` checks Escape there.
- CI runs the cases on macOS 26 only. On macOS 15.8 the three dialog cases that press Tab can't start: Tab there sticks on the page's first button, before any dialog is open ([run 52283342765](https://github.com/ourostack/ouro-ui-apple/actions/runs/52283342765)). In that run the other 12 passed, and Tab never reached a field behind the dialog.
