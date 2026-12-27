# 2026-12-27: Ouro Feel fails a page that opens with its last line sliced, and nothing else that is cut

Status: accepted ([#562](https://github.com/ourostack/ouro-ui-apple/issues/562)).

## Context

On a shut iPhone Duo, Poopalz's send page opened with only the tops of its last line's letters showing above the button.
Every Ouro Feel check passed it: `feel.wordsAreWhole` looks for an ellipsis, and leaves alone a line that is partly scrolled.

Text cut by an edge is normal while somebody scrolls, and a row half seen is a useful hint that there is more. A check that
failed either would be worse than none.

We looked for what Ari has said about cut-off text and half-seen rows. We found nothing about half-seen rows. About text
that is partly off the screen, and what to do about a report like it, he said of our reading app on 2026-11-15: "also puts
title text partially off screen. so very odd", and "why isn't ouro feel catching this stuff? fix it, but do not give a man a
fish or he'll just starve". So this is a check for every app, and it is a narrow one.

## Decision

`feel.opensOnWholeLines()` fails a page only when all of these hold:

1. Nobody has scrolled it, and the keyboard is down. iOS's scroll bar tells VoiceOver how far down a page is and how many
   screens long, and XCUITest reads it. The length counts rows that haven't been made yet, so a list longer than two
   screens is never judged as nearly fitting.
2. Something that stays put, such as a button, sits below the page's end. A page that runs to the bottom of the screen, or
   of an iPad's sheet, is cut where every page is.
3. At most 44 points of it are left below that edge. That is [iOS's default control size](https://developer.apple.com/design/human-interface-guidelines/accessibility#Mobility):
   with less than a row left, a hint to scroll leads nowhere, and the page was meant to fit. With more, a cut line is a hint.
4. What is cut is text on its own, not a row's or a button's words. Text that shares its line with other text, as an
   ingredient and its amount do, is a row.
5. The picture shows letters running into the edge and stopping there. An edge that falls between two lines slices nothing, and
   neither does one that cuts only the tails of g and y.
6. Pulled up, the page shows nothing more. The scroll bar counts in whole screens, so on a page of one or two it can't tell a
   sliver left from a screenful. So a page that is about to fail is pulled up, read again and put back; one that goes further
   than 88 points, or shows more rows, passes. So does one the pull didn't move far enough to show the whole line. No other
   page is touched, and one that didn't go back is reported as "not checked".

The 44 points in rule 3 are our judgement. `feel.look()` runs the check on iOS, so an app gets it by upgrading.

**What it can't judge:** a page that runs on under a solid bar (SwiftUI's `safeAreaInset`), because its scroll view reaches
the bottom of the screen; a page that hides its scroll bar; a page inside another scroll view; a web page; a sheet that
isn't at its full height, since a pull moves the sheet and not the page; and a last line so large that more than 44 points
of it are left. Those pass.

## Prior art

Checked 2026-12-27.

| Prior art | Verdict | What we take |
|---|---|---|
| [Nielsen Norman Group, "Carousels on Mobile Devices"](https://www.nngroup.com/articles/mobile-carousels/): images or text that look continued past the edge are a strong cue that there is more | borrow | Why a row half seen, and a page with plenty more below, pass |
| [Apple's accessibility audit](https://developer.apple.com/documentation/accessibility/performing-accessibility-audits-for-your-app) in XCUITest, whose clipped-text test looks for labels that clip at larger text sizes | watch | It judges a label in its own frame, not a page cut by its scroll view |
| [Owl Eyes](https://arxiv.org/abs/2009.01417), which finds display faults in screenshots with a trained model | ignore | Feel's checks are deterministic, and the layout says which cuts are normal |
| Feel's own `FeelDrawn` (what is drawn at each point down a strip of the picture) and `FeelLayers` (what is in front) | adopt | The picture settles whether letters are cut; only the open sheet is judged |
