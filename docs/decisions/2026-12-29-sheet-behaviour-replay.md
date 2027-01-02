# 2026-12-29: core's sheet cases run too, its drag on the iPhone simulator

Status: accepted. Adds Sheet to [the Mac's behaviour replay](2026-12-27-mac-behaviour-replay.md) (#820).

## Context

Core gave Sheet three behaviour cases ([ourostack/ouro-ui-core#342](https://github.com/ourostack/ouro-ui-core/pull/342)): a finger pulls the sheet down by its scrolling content, Escape, and an assistive dismiss. A Mac has no touch, so it can't do the first. And an app couldn't hear how a sheet closed, on any platform.

Ari, on 2026-11-05: "backwards nav must always be easy! we must fix all these genres of jank :)". The list he was answering has a sheet's swipe down plus its close button among them.

## Decision

1. **The drag runs on the iPhone simulator, in the gallery's UI tests** (`SheetReplayTests`), with XCUITest's touch, and prints core's line in that job's log. Escape and the dismiss run on the Mac with the other cases. The Mac says the drag isn't done there, in words the grid doesn't take for a result.
2. **The gallery compiles the unit tests' `BehaviourReplay.swift` and reads their `sheet.spec.json`**, so there is one comparison and one copy of the case.
3. **An app hears how its sheet closed: `onClose` with an `OuroSheetCloseReason`,** in core's words. It is a type of its own, because a dialog has no drag. It doesn't run when the app closes the sheet itself (but for one case in 5), and it runs once the sheet has gone, just before `onDismiss`.
4. **A drag is told from a tap outside by what the system's sheet is doing as it leaves:** a finger's pan under way means a drag. SwiftUI says only that the sheet closed. It says so for an app's own `dismiss()` too, but that is what makes the sheet leave, so it comes before the sheet starts to, and is nobody's close, whatever a finger or the list is doing. If the app calls it while a person is already pulling the sheet away, the finger still holding it, or the pull UIKit says was cancelled, tells the two apart.
5. **On a Mac, Escape is told from Close by the key the app is answering, however late it gets to it.** A key counts until the app's run loop next waits for something to do, or until a sheet or dialog has closed for it: so a slow app's Escape is still Escape, and a press on Close, or an app's `dismiss()`, just after one isn't. An app's own handler for Escape that calls `dismiss()` still reads as Escape; one that sets `isPresented` says nothing.
6. **A sheet closed in a layout that is fading out tells the next layout how,** because the next one tells the app.
7. **On a Mac a sheet now does what its dialog does:** its title is announced and names it, focus starts on its content, and Tab reaches Close last.

## Prior art

Checked 2026-12-29.

| Prior art | Verdict | What we take |
|---|---|---|
| Core's sheet cases and comparison ([ourostack/ouro-ui-core#342](https://github.com/ourostack/ouro-ui-core/pull/342)) | adopt | The steps, the fixture's sizes and the words of each problem |
| XCUITest's [`press(forDuration:thenDragTo:withVelocity:thenHoldForDuration:)`](https://developer.apple.com/documentation/xctest/xcuicoordinate/press(forduration:thendragto:withvelocity:thenholdforduration:)) | adopt | A drag with a set speed that lets go while moving |
| UIKit's [`UIAdaptivePresentationControllerDelegate`](https://developer.apple.com/documentation/uikit/uiadaptivepresentationcontrollerdelegate) | ignore | It hears that a person dismissed the sheet but not how, and SwiftUI already is the sheet's delegate |
| `OuroDialog`'s `onClose` and unseen focus stops | adopt | The same shape for a sheet |

## Consequences

- A kit's lines now come from two jobs, so the grid has to read both.
- A new case with a drag fails here until the gallery has its page, unless it is the sheet's `scrolling-cookbooks`.
