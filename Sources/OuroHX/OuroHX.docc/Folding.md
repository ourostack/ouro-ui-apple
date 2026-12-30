# Folding

Lay out around the iPhone Duo's fold: tabletop, book, closed or one page.

## Overview

``OuroFoldPosture/resolve(size:hinge:regions:rules:)`` is pure: give it the container size, the ``OuroHinge`` and the
`.division` reserved regions, and it returns the posture with its panes and fold band.

- A **vertical** fold in a wide container opens a **book**, even when the region is inactive (iOS marks the Duo's fold
  inactive while it lies flat). An active region wins over an inactive one.
- A **horizontal** fold in a tall container stands as a **tabletop** when it is active, or, when the hinge is bent
  between 60° and 150°, even when it is inactive. With a bend and no region, the tabletop splits at the middle of the
  screen.
- Open flat and held tall, the fold is inactive and the container stays one page, which suits a reader. Set
  ``OuroFoldPosture/Rules/flatFoldSplits`` for a screen of rows and controls: the fold then splits it as a tabletop
  whatever the bend, so nothing sits on the crease.
- A pane shorter than 260 points, a region outside the container, or no hinge gives **single**.
- The fold band is at least 48 points (24 each side); a wider reported fold keeps its width.

``OuroFoldReader`` reads the regions and the hinge with iOS 27.1's `reservedRegions(kind:options:)` and `onHingeChange`,
behind `#available`; on earlier systems it always gives `.single`. ``OuroHinge/bend`` gives a spine shadow's depth.

## The keyboard

The keyboard coming or going leaves ``OuroFoldReader``'s posture as it is, also when the Duo is turned with the keyboard
up. The reader measures its space under the keyboard, so give it the bottom of the screen: with a view of the app's own
below it, iOS can't say what the keyboard took, and the posture follows what is left. A reader that first appears while
the keyboard is up can take one frame's posture from the space above it. So can one turned with the keyboard up, in an app
that ignores the keyboard around the reader in only one orientation.

The panes are where the fold is, and the content is still given the space above the keyboard. So a field in a tabletop's
lower half is under the keyboard: move it above the fold while it is typed in. A field at the foot of a book's page,
laid out by the pane's height, is under it too. A sheet on a book's page stays above the
keyboard by itself. An app that calls ``OuroFoldPosture/resolve(size:hinge:regions:rules:)`` with a size of its own has
to leave the keyboard out of that size itself.

## A web page in the app

A web page can't see the Duo's fold by itself. An app that shows one in a `WKWebView` passes the fold on, and Ouro HX
for web's `useFoldPosture` works out the page's posture from it:

```swift
PageView(webView: webView)
    .ouroReportsFold(to: webView)
    .ignoresSafeArea()
```

The page gets the hinge and the regions, in its own coordinates, on `window.ouroFoldInput` and in an `ouro-fold-input`
event: as each page opens or comes back, and again when the phone folds, bends or turns or the web view's `pageZoom`
changes. The page needs `<meta name="viewport" content="width=device-width, initial-scale=1">`; at any other scale the
fold is told in the wrong place. Pinch zoom isn't followed.

The posture can differ from the app's, because the page measures its panes in its own pixels: zoomed in, a page can be
too narrow for the two panes the app has room for.

To keep the page clear of a bar that floats over it, give the web view's `obscuredContentInsets` and its scroll view's
`contentInset` the same insets, with the scroll view's `contentInsetAdjustmentBehavior` at `.never`. With only the first,
turning the device can slide the whole page under the bar; with only the second, the page doesn't start there. Either way
the fold is told in the wrong place.

## State across the fold

An app that draws a different layout in each posture builds its pages again at the fold, and SwiftUI drops their
`@State`: an open sheet closes, and what was typed in it is gone. ``OuroKeptState`` is `@State` that survives the
switch. Use it for what a person would miss: which sheet is open, and what they have picked or typed.

```swift
@OuroKeptState private var picking = false
```

``OuroFoldReader`` keeps the values. A layout switched on something else, such as size class, needs
``SwiftUICore/View/ouroKeepsState()`` around the switch. What a sheet's content keeps is forgotten when the sheet closes.

An app with several pages marks each one with its route (``SwiftUICore/View/ouroKeptPage(_:)``). What a page keeps is
then its own, so a recipe on one tab doesn't open the sheet of a recipe on another, and is forgotten once the person
leaves it.

### Where the person was

Values are not all a new layout loses: the page is back at its top, and the keyboard goes. Three more keep them.

```swift
ScrollView { ForEach(steps) { StepCard($0).ouroScrollMark($0.id) } }
    .ouroKeepsScroll("recipe.\(recipe.id)")

TextField("Note", text: $note).focused($focused).ouroKeepsFocus($focused)
```

- ``SwiftUICore/View/ouroKeepsScroll(_:position:file:line:column:)`` keeps a scroll view's place by the marks above and below
  it, not by its offset, so it holds when a wider page wraps to fewer lines. It holds the same place while an iPad
  window is dragged wider. Give the scroll views of two layouts one name to hand a place from one to the other.
  A pane that only one layout shows keeps its place until the ``SwiftUICore/View/ouroKeptPage(_:)`` or Ouro sheet it is in is left.
- ``SwiftUICore/View/ouroKeepsLine(_:)`` keeps the line in a long text when one page becomes two panes, such as a step
  above its ingredients on a shut Duo and beside them on an open one. The scroll views need `.ouroKeepsScroll` too. Back
  on one page, it is where the person last scrolled of the two panes. Scrolling on to the marked rows below the text
  leaves the line where they last stopped to read, once none of the text shows; until then it is the line at the top. Not for a text in a lazy stack.
- `.ouroKeepsFocus` keeps the focused field focused and, on iPhone and iPad, its caret or selection where it was.
  ``OuroTextField`` does this itself.
  A field with a focus of its own (a `Bool`) that was on screen also stays in view: where the new layout would leave it
  above the screen or below it, `.ouroKeepsScroll` scrolls just far enough to show it, unless it is in a lazy stack that
  hasn't built it. Give each field on a page its own name.

All three are for a layout taking over from another, which ``OuroFoldReader`` and size class tell. A layout chosen by anything
else says so with ``SwiftUICore/View/ouroKeepsState(layout:)``: a page left and opened again starts at its top, with no keyboard.
A scroll view given another name, such as the next step's, is not taken to a place left under that name: scroll it to its top.

## The components

``OuroFoldReader`` also puts the posture in the environment (`\.ouroFoldPosture`), so the kit's components inside it
follow the fold:

- **Sheet.** Held as a tabletop, an `.ouroSheet` rests on the lower half, the part flat on the table: never taller
  than that half less the 8 points iOS 26 floats a shorter sheet above the bottom
  (``OuroSheetMetrics/floatingInset``), so its top doesn't cross the fold and what is above stays in view; its content
  scrolls when there is more (``OuroSheetMetrics/detents(_:fitted:posture:)``). In a book it rests on one page, the
  one that opened it (``OuroSheetMetrics/bookPage(_:presenter:)``; the leading page when what opened it spans both),
  never across the fold. A system sheet is centred on the whole screen and cannot be moved, so there the fold reader
  draws the sheet itself: the same header, close button and actions, floating 8 points in from the page's edges, no
  taller than the page (``OuroSheetMetrics/bookHeight(_:fitted:page:)``), with only that page dimmed. A tap on the
  dimmed page, Close or Escape closes it; it has no grabber and does not drag. Closed or on one page it is a system
  sheet with its own detents. The sheet must be inside the ``OuroFoldReader`` for any of this: an app that works
  out the posture itself and only sets `\.ouroFoldPosture` to a book gets a system sheet across the fold, and the
  kit logs a fault that says so each time such a sheet opens. The same goes for a sheet of your own, below.
- **A sheet on the shut Duo.** iOS keeps a strip clear down one side for the clock, for the sheet's whole height. A
  sheet that opens below the clock lays its content out with the same margin on both sides; one tall enough to reach
  the clock keeps clear of it, like a page. One with more than one height (`[.medium, .large]`)
  is as wide at each of them, leaving out the width of the strip even when none of them reaches the clock, so its words never wrap again as it is pulled up:
  they slide across, away from the clock, or move at once under Reduce Motion. This covers `.ouroSheet` and `.ouroFoldSheet`, on iOS 27.1 or later.
- **A sheet of your own.** `.ouroFoldSheet(isPresented:)` and `.ouroFoldSheet(item:)` take the place of SwiftUI's
  `.sheet` for a sheet with its own header and actions: a system sheet everywhere but in a book, where it rests on
  the page that opened it, at the page's height less 8 points above and below, on the theme's sheet surface (or the
  `surface` you pass). There it has a Close button of its own (pass `closeLabel: nil` when the content has
  one); a tap on the dimmed page, Escape or VoiceOver's escape gesture closes it too, and the content closes itself
  with `@Environment(\.ouroFoldSheetClose)` in place of `\.dismiss`. Folding the Duo with the sheet up builds the
  content again, so hold what was entered in ``OuroKeptState``. Held as a tabletop it
  stays a system sheet with its own detents.
- **Item and card** have no posture of their own. Place them in a pane (`split.first` or `split.second`) and they
  lay out in that pane's width, as they do in any narrow container: rows keep their actions beside the words and
  stack them only at the accessibility sizes, and a card's action moves under its title the same way.

The gallery's `FoldPostureTests` checks both on an iPhone Duo simulator whose hinge Device Hub really moves: a sheet
rests on one page of a book, where one asking for full height reaches the top half, and rests below the fold as a tabletop, and the items and
cards pages, placed in a book's leading page, keep every control left of the fold and pass the accessibility audit.
It types in a box laid out anew for each posture and checks that the keyboard coming and going never changes the posture.
With the keyboard up through a turn, it checks that the keyboard stays, that the box still takes what is typed, and that
the turn ends in the Duo's own posture by way of none that the same turn doesn't show without a keyboard. It also checks that in a book VoiceOver reads each sheet's Close last, and that a sheet open as the Duo shuts and
opens keeps what was typed and is never on screen twice. The Duo simulator ignores Escape, so that is untested there.
It needs Xcode 27.1 or later, an iPhone Duo and `ouro-devicehub serve`; elsewhere it skips.

Credit: Spoonjoy's `TabletopLayout`, `FoldBand` and `FoldRegionChoice` (the tabletop split, margins and angle bands)
and Gatefold's `ReaderLayoutResolver`, `FoldReader` and `HingeObserver` (the book spread, the inactive-region rule and
the spine shadow).
