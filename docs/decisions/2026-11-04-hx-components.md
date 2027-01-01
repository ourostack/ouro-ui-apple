# 2026-11-04: Ouro HX for Apple's first components

Status: accepted (W8 of the HX and AX native program).

## Decision

1. **Five components, web's set:** `OuroButton`, `OuroEmptyState`, `OuroBanner`, `.ouroSheet` and the toast
   (`OuroToast`, `@Environment(\.ouroToast)`, `.ouroToaster()`). Each mirrors the web component of the same job, and
   its DocC article says which.
2. **Names.** Web calls two of them `Empty` and `Alert`. This repository's AGENTS.md names them `EmptyState` and
   `Banner`, and on Apple an "alert" is SwiftUI's modal `.alert`, so they are `OuroEmptyState` and `OuroBanner`.
   `OuroEmpty` and `OuroAlert` are unavailable `renamed:` type aliases, so the compiler points web's name at ours.
3. **Behaviour is claims, proven here.** ouro-ui-core v0.3.0's `standard/hx/components.claims.json` states eight
   claims (44-point targets, Reduce Motion, VoiceOver names, reflowing text, contrast, announcement urgency, a toast
   with an action waits, a reachable close). Reduce Motion stops animated movement; a drag may still follow the
   finger, though here the toast fades in place instead. `OuroHXTesting` vendors the file by hash, and `ClaimCoverageTests` fails
   if a claim has no Swift test here. The proofs: pure tests of each component's metrics and palettes (every theme,
   light and dark, standard and increased contrast), snapshot references, and gallery UI tests running
   `performAccessibilityAudit` on every component page at the default and the largest accessibility text size.
4. **Contrast by construction.** Each component resolves its colours as a palette value (`OuroButtonPalette` and
   friends) and raises a label to 5:1 (7:1 under Increase Contrast) on what is actually behind it, rather than
   trusting a theme pair. Pearl's solid primary needs no raising; the derived increased-contrast colours sometimes do.
   The target is 5:1, not WCAG's 4.5: the audit measures antialiased pixels and read a soft warning button and a
   banner description at exactly 4.5:1 as "Contrast nearly passed". Where even white or black can't reach it on a
   solid fill, the fill moves away from the label. A toast's shadow is drawn by its surface alone and
   stays inside the gap above it: on the whole toast it shaded every glyph, and reaching the toast above it shaded
   that one's words, and the audit read both as failed contrast, even for black text.
5. **Spacing is web's metrics** until core has a spacing token: a medium button is 44 points tall with 16 at its sides
   (web's `h-11 px-4`). A spacing token is a core follow-up, web first.
6. **Touch and pointer.** On a touch screen every button is at least 44 points. With a pointer (macOS) buttons take
   web's desktop heights (28, 32, 40) and are at least 24 points wide, WCAG 2.5.8's minimum; the claim names touch.
7. **Reduce Motion.** No press scale; banners and toasts crossfade (`OuroAppearance.fade`) instead of sliding; a sheet
   appears without its slide (`disablesAnimations`) and its content fades in.
8. **Glass and pill** are a variant (`.glass`, Liquid Glass from iOS 26 and macOS 26, a material before) and a shape
   (`.pill`), from Spoonjoy's and Gatefold's buttons. Web's defaults stay: solid, rounded.
9. **The toast is an environment action**, not a binding per screen: `.ouroToaster()` once at the root owns the queue
   (`OuroToastQueue`, a value type with web Toaster's rules: three show (one at the accessibility text sizes, where
   three would cover the page and hide its text, which the audit flagged), a destructive toast waits ahead of others, an
   id replaces in place), and any view sends with `toast("Saved")`. Without the root modifier, sending logs the fix.
10. **Snapshots are kept per host macOS major** (`Tests/OuroHXTests/__Snapshots__/macOS-26`, `macOS-27`): text
    renders differently on each. Pull-request CI sets `OURO_SNAPSHOT_RECORD=never` and uploads `.actual.png` files,
    which are the source for the macOS 26 references. A change to a look deletes its macOS 27 references: `main`'s
    Xcode 27 job draws them, warns that nothing checked them and uploads them to record from (#732). `ImageRenderer` draws no Liquid Glass, no `ScrollView`
    content and nothing inside `accessibilityFocused` (the toast's snapshot turns its focus tracking off), and macOS
    has no Dynamic Type, so those are proven on iOS by the gallery tests and captures.

11. **Toasts show above sheets.** The root `.ouroToaster()` owns the queue; an open `.ouroSheet` draws the toasts
    instead of the root while it is the newest open sheet, as web portals its Toaster above dialogs.
    Changed 2026-12-30 (#881): a sheet leaves room for its toasts, because they covered its title, its question and its
    Close. They show under its header, or above it at the accessibility sizes, where the whole sheet scrolls. A fitted
    sheet grows by that room, a sheet too short for it scrolls with its toasts. One that arrives
    shows at the top of what is in sight, wherever the sheet is scrolled to. The field being typed in stays in view,
    unless someone had scrolled away from it; where it and the toast don't both fit, the toast moves partly off.
12. **A toast's countdown waits while someone is on it**: VoiceOver or Switch Control focus on any part, or a pointer
    over it, as web pauses on focus and hover; it starts over when they leave. A replacement under the same id is a
    new showing, announced and timed afresh. The model, not the view, remembers which showings were announced and
    when each goes, so a toast drawn again in another host (a sheet opening or closing) is heard once and keeps its
    time; a closing sheet hands the toasts back as it starts to close.
13. **A banner speaks once** on arrival and again only when its words change, not on every `onAppear`.
14. **From the agent-usability run** (a fresh agent building a settings screen from the docs alone, against
    v0.3.0-rc.1). Its screen compiled and used the components correctly, and its own audit run found two library
    problems: a disabled solid button at web's half opacity failed contrast, and the fitted sheet's 96% scale failed
    as "Text clipped" in an app's audit, not only in the gallery's. So a disabled button of any tone and variant is a
    muted chip with an outline and a readable label (`OuroButtonPalette(…, isEnabled: false)`; some themes' tones are
    close to their muted grey, so the outline and fill carry it, not colour alone), a loading button keeps its tone,
    and `ouroAccessibilityAudit` excuses "Text clipped" only on an element wholly inside an `.ouroSheet` (`ouro.sheet`)
    whose close button (`ouro.sheet.close`) is drawn smaller than its 46-point layout size: measured, not guessed from
    the sheet's height, so nothing is excused on macOS, before iOS 26, or in a sheet at full height
    (`OuroAuditExcuse`, unit-tested). The agent also
    had to guess how to make its own muted text read, so `OuroColor.readable(_:on:contrast:)` is public, and the
    article gains "In your own screen".

15. **Beautiful by default** (Ari, 2026-11-04: an app using the components with no options should look its best;
    "OK", "clean" and "polished" all fail). The first cut copied web, and on Apple it looked like web. Each component
    was rebuilt against a reference board of Apple's own apps and the best third-party ones (kept with the desk's
    W8 evidence), and every transition is recorded frame by frame and probed for hitches in the gallery
    (`MotionTests`). What changed, and why:
    - **Springs, not web's curves.** Core's motion tokens are CSS easings for the web; SwiftUI's springs carry
      velocity through an interruption, which a fixed curve cannot. `OuroMotion` gains `pressIn` and `pressOut`
      (0.1 s, no bounce, within 4% of web's 160 ms ease out at every 50 ms frame, 2026-11-21; first 0.15 s and 0.35 s
      with a bounce), `enter` (0.55 s, 0.25), `exit` (0.35 s, none), `settle` and `layout`. Core's
      durations still set the Reduce Motion crossfade.
    - **Capsule buttons**, 34/50/56 points drawn, every one at least 44 points to touch, semibold body type: the
      shape of iOS 26's own buttons. The ends are continuous, a squircle like every other Ouro corner. (This record
      first chose circular ends, because a continuous corner at half the height reads slightly square. Ari overruled
      that on 2026-11-20: "ABSOLUTELY NO ROUNDED CORNERS / squircle ONLY … absolutely NO regressions".) It is a capsule at every text size: the radius is half the height drawn, up to 44 points,
      so a two-line label at the accessibility sizes is a rounded rectangle, not an oval. The icon is a step smaller
      than the words; soft fills are 14% of the tone in light and 26% in dark; outlines are the tone at 40%, not the
      neutral border, so an outline row reads as its tones. Press is scale only, on touch-down; no haptic on a plain
      tap (Apple's apps keep haptics for moments, not taps).
    - **An open empty state** like `ContentUnavailableView`, not web's dashed card: boxed empty states read as a web
      page on Apple. The dashed edge stays as `.outline`, for drop zones. Standing alone, its 60-point symbol is the
      one note of the theme's primary colour; with an action it is the secondary colour, so the action is the one
      thing to look at. It grows with Dynamic Type up to 80 points; inline (`.leading`) it is 44 points and sits on
      the page's own margin.
    - **A borderless banner** that folds in place (`isPresented:`), never sliding over what is above it. An `if`
      around it made a removal transition that could not turn around: the frame captures showed it jump when hidden
      and shown again mid-way, and a stalled frame at the turn when only its frame height animated. One animatable
      fold value drives height, scale and opacity, so it retargets on the spring; its words are gone by halfway, so
      the page closing up never slides over words still showing. In dark a 15% tint washes the raised card colour.
      The words are the page's own colours (tinted descriptions read as a web alert), the neutral banner's icon is
      secondary, icons and close glyphs stop growing at the largest standard size, and at the accessibility sizes
      the words get the whole width.
    - **A glass toast at the top**, where iOS puts its own (AirPods, Silent mode, Apple Pay), hugging its words, with
      a stack that tucks behind the newest as Sonner and iOS's notification stacks do. Its countdown stays 5 s and
      its close control stays visible: the board and both taste rounds suggested 2.5 s and no close button, but
      `toast.action-stays` and `dismiss.reachable` ("every toast") win; the glyph is a quiet bold caption. An action
      is tinted semibold words after a hairline, as the system's Undo is, not a button inside the capsule.
    - **A solid close disc on the sheet**, which sits on the theme's popover colour in dark so it has an edge over the
      dimmed page. A sheet with one height has no grabber, as Apple's own don't. The sheet keeps the theme's surface on iOS 26 too: its text and the
      components in it are made readable on that surface, and the system's glass is not it (`contrast.text` wins
      over translucency). The toast's glass sits over the theme's opaque surface too, so the page never reads
      through; its words take the system's vibrant `.primary` and `.secondary`, which the gallery's audit measures in
      light and dark. Theme colours inside the glass dropped a frame on every departure (5 of 5 in the frame
      captures, against 0 of 5 for vibrant), so they go with the solid surface only.
    - **A glass toast over an opaque surface, with a shadow**: the glass alone read as a grey smudge on a white
      page, and at 55% and 85% tints the accessibility audit still measured the page's words through it, so the
      theme's surface sits wholly behind the glass and casts the shadow; the glass gives the rim light and depth.
      The shadow is light (black 8%, 12-point blur, 4 down) and the front toast's alone. Tucked toasts are solid, peek
      8 then 14 points at 95% and 90%, and draw only their surface: hidden words left in the accessibility tree were
      found by the audit as clipped, faint and under 44 points. Their words fade out as they tuck rather than
      vanishing first; a blank plate showed for two or three frames in round 2's captures, and in round 3's until
      the surface stopped switching view branches as a toast went solid. The audit helper excuses "Contrast failed"
      only on page content a toast partly covers and on an element more than half off screen (`OuroAuditExcuse`).
      Each toast's own frame counts, so in an expanded stack every toast's words still fail, and the gallery audits
      the stack expanded too. On glass, a toast's words are the system's vibrant ones only where those read on the
      theme's surface; a custom theme whose popover does not suit the colour scheme gets a solid toast.
    - **The stack under Reduce Motion** is not scaled, and toasts take their places without sliding there.
    - **The taste panel decides.** Two independent reviewers, one comparing with Apple's own apps and one with fresh
      eyes, judge each component from captures and frame sequences. Rounds 1 and 2 said no to every one; these
      changes are theirs (W8 evidence `taste/`). Declined, with reasons recorded there: a 15-20% toast tint (the
      audit read the page through 55% and 85%), white labels on core's bright dark-mode solids (they fall short of
      5:1; raised with core), the system's glass behind sheets (the theme's words are made readable on a known
      surface, and theme colours on glass dropped frames), and a zoom morph from the source button (it needs an API
      change). Round 3 said no again, and round 4 adopted: opaque tucked plates shaded 4% and 8% (fading them let
      the page show through), a hairline edge on every toast, a symbol bounce as a toast lands, a toast's own
      `systemImage`, a stronger secondary solid, outlines at 50% (full tone, two points, under increased contrast),
      icons on a label's first baseline, an empty state that cascades in (40 ms a line, from its settled look, so a
      still render shows it whole; `.drawOn` starts hidden and was declined for that), banners edged in their tone
      with 20-point corners and a Title 3 icon, and a 44-point sheet close disc with a Title 2 title. The audit of the
      expanded stack excuses two readings it gets wrong there, with the proof in the test: Undo "fails contrast" even
      drawn black on white, and the oldest toast's plain words read as an undersized target; the toasts' buttons are
      asserted at 44 points and hittable instead. Round 4 said no again and found a bug the snapshots could not:
      the keyframed cascade drew the empty state's symbol at the screen's origin on device. Round 5 drops the
      keyframes (each line is held clear for the frame before arrival, then springs in), adds a UI test that reads the
      symbol's pixels above its title, and adopts: a toast landing that visibly overshoots (0.5 s, bounce 0.32), an
      exit to 96%, a deeper shadow, an icon that grows with the words, peeks of 12 and 22 points, secondary's outline
      at 25% of the foreground, plain buttons on the margin, a 12% dark secondary step, 16-point banner corners and a
      dark sheet rim. Round 5 said yes to the sheet and the toast (both lenses). For the rest, round 6 fixes a stack
      bug the strips showed (a tucking toast took the new toast's size before it was measured, so it vanished for
      an arrival's first frames), tucks plates with a hairline and no border, clears a folding banner by 60%, grows
      banner icons as toast icons grow, makes the empty state's symbol secondary and semibold, shows the glass
      buttons first over a faint field, and lays plain buttons 24 points apart. The audit misreads words on glass
      buttons as it does Undo on the glass toast: it failed white "Primary" on near-black glass, and raising every
      glass label to 6:1 made it fail more, not fewer, so that change was undone.
      Round 6's stack first dropped one or two frames on every arrival, where round 5 dropped none: the older toast
      turned solid on the same frame the new toast's glass first drew. Measured by host video at 60 fps over 2 to 4
      runs each: keeping tucked toasts on glass (their opaque plate already hides the page) left one drop; tucking on
      the frame after the newest is measured (`stackDepth`, since removed) cleared the arrivals but left one as the
      stack emptied; fading tucked toasts out, not lifting three glass toasts at once, and one `GlassEffectContainer`
      for the stack brought light to no drops and dark to one. Removing the words' fade on tuck, or the fade out,
      made it worse. The remaining drop was the tuck itself: the front toast's first size, which tucks the stack, was
      set outside any animation, so the tuck snapped in one frame (words gone, plate resized and moved), dropped it
      in light and dark, and left a blank plate for about 130 ms before the new toast showed. That size now lands on
      the arrival's spring (`OuroToastMetrics.resizesTuckedOnMeasure`). Keeping the words mounted while hidden did not clear it.
      Round 6's panel said yes to five of six; both lenses said no to the stack. The older toast's words faded on the
      arrival's 0.5 s spring, so for a moment two sets of words shared a place. And one `GlassEffectContainer` merged
      the tucked plate and the front toast into one lumpy shape at rest. Round 7 fades a tucking toast's words in
      0.1 s on their own clock (`wordsFadeSeconds`), tucks on the arrival itself rather than the frame after the
      measurement (the tucked toast keeps its own size until then, so it never vanishes), and drops the container,
      so each plate keeps its own glass edge. Measured over three light and three dark runs, every arrival had no
      drops. It also grows the toast's close mark to Accessibility 3, as the banner's does, and gives the
      gallery's glass field real colour in dark, where dark glass read as flat grey over near-black (light stays pale:
      over a saturated warm field, glass Success and Warning measured 4.8:1, under 5:1). The toast's close frame grows
      with its mark, so the mark isn't clipped. Round 7's first pass had one no, lens B's on the empty state: its
      layered magnifier drew two-tone under hierarchical rendering and sank into a dark page, so every symbol is now
      one tone (`.monochrome`), and its one bounce on arrival was shown in a dense strip. Then both lenses said yes
      to all six. At the accessibility sizes, where one toast shows and nothing tucks, the words keep the plain fade:
      with the quick one, the stack of three becoming one left words the audit read as clipped, though none showed.
      On CI's hosted VM, which has no GPU, MotionTests are reported against the same 5 ms/s limit but not gated:
      for the same components, sheet, toast and stack passed in one run and failed all three tries in the next, and
      the press stalled 49 ms on release in every try (#25). Since 2026-12-30 the press and the toast swipe gate there
      too: timed from the touch (#728), both passed in six full runs in a row. All of them gate on a Mac's simulator and on device, and the
      host-video captures time them at 60 fps. A Feel film sampled too sparsely to judge is filmed once more. On the buttons page, contrast on a glass button is excused and
      measured instead from the screen's pixels (`glassMisreadings`, `inkContrast`). The gallery shows the components over real content (a recipe list)
      rather than on grouped card backgrounds, which would box every section.
    - **Hitches are measured, not eyeballed.** `FrameProbe` (gallery only) counts late frames with a display link and
      marks each window with an os_signpost interval; `MotionTests` fails a transition above 5 ms of hitch per second
      or any frame two refreshes late. `XCTOSSignpostMetric` reports hitches on a device only, so that test skips
      on the simulator. Frame timing on a simulator follows the Mac's load, so the gate runs on CI's fresh hosted VM in
      Release, and a failing transition is measured once more before it fails. Each demo plays once unmeasured
      first (`-warm 1`): on CI's GPU-less VM the first glass a process draws stalled 180 to 415 ms on every launch,
      which a Mac's simulator never showed, so CI gates what every play costs and the host-video captures time the
      first play. Ouro Feel's motion genres (double-draw, jump after landing, settle) check the stack too
      (`FeelTests`), dogfooding the tool that judges apps built on the kit.

## From Spoonjoy's adoption (W10)

- **Named springs.** `OuroMotion.Kind` gains `snappy`, `smooth`, `bouncy` and `interactive`, at Apple's own preset
  values, for an app's own motion; they crossfade under Reduce Motion like every kind but press.
- **`turned` at full strength.** It took Gatefold's 0.7 (Gatefold doesn't import OuroHX); Spoonjoy found it too faint
  for a step turned mid-cook. It is a light impact at full strength.
- **The cookbook's dark page (#15).** Both values are meant: `background` is the web kit's `--background`
  (`--sj-paper`, #1f1d1a), copied byte for byte by core's parity, and Spoonjoy's page is `--sj-page` (#1e1c19),
  which OuroHX carries as `sidebar`. A single page colour would start in the web; nothing changes in core or here.

## From agent-usability run 2 (v0.3.0-rc.3)

An agent with only the package built a settings screen (Form, toggles, an empty state, a sheet with a field, toasts).
It compiled and used every component as documented. What it found, and what changed:

- **A sheet with a field at the largest sizes.** With the keyboard up, the pinned title and description took the room,
  the actions row was squeezed below its height so the button's words spilled out of its capsule, and the audit read
  every text as clipped. At the accessibility sizes the whole sheet now scrolls, title and actions too, and as the
  keyboard arrives its end (the field and the actions) comes into view. Below those sizes the title and actions stay
  put in the room above the keyboard and the body scrolls between them. It is one view tree at every size, and only
  what scrolls changes: a first version that swapped layouts failed the audit at the default size, because the audit's
  own text-size probe rebuilt the sheet mid-check. The gallery's Sheets page gains a "New cookbook" sheet with a
  focused field (`-sheetKeyboard 1`), and `testASheetWithTheKeyboardUpKeepsItsFieldAndActionInSight` checks it at the
  default size (fitted and at the `.large` detent) and the largest, light and dark;
  `testATallSheetOpensAtItsTopAtTheLargestSize` checks that a sheet shorter than its content (Save to cookbook at the
  `.medium` detent) still opens at its title.
  Checked on iOS 26.5 on 2026-12-22 (#26): at the largest size with the keyboard up, nothing of the scrolled-away title
  shows above the sheet's top edge; and dragging a sheet between `.medium` and `.large` keeps its title at the top.

## iOS 27 (#29, v0.3.2)

- **Glass lifts toward white.** iOS 27's Liquid Glass lifts what is under it toward white, in dark too (a backdrop of
  (80,48,35) reads (109,74,63)), so a glass button's words fell to 2.91:1 (Destructive, dark) and 4.90:1
  (Success and Warning, light). From iOS 27, glass buttons tint their glass with the page
  (`OuroButtonMetrics.glassPageTint`: 0.6 dark, 0.35 light; 0.5 in light read as solid white pills) and toasts tint
  theirs with their surface (`OuroToastMetrics.glassSurfaceTint`, 0.6). The 5:1 claim stands, measured from the
  screen's pixels.
  Glass buttons on iOS 26 take the same tint since 2026-12-28 (#647). Untinted, they could keep the last scheme's glass
  after a theme switch: [a probe on iOS 26.5](https://github.com/ourostack/ouro-ui-apple/actions/runs/52194206059) took
  88 readings each on an iPad and an iPhone, and 84 of the 176 fell short, the lowest at 1.04:1. With the tint none did,
  and the lowest was 5.38:1.
- **Toast words.** iOS 27's vibrant secondary style read faint on a toast, so there the description takes the theme's
  colour, made readable on the surface, on glass too. Xcode 27's audit still reads the dark error toast's description
  and the expanded stack's messages as failing contrast though the screen shows them at 5.7:1 and 15:1; the gallery
  excuses that only for words inside a toast whose own pixels, measured as the audit runs, read at 5:1 or more.
- **The page behind a sheet.** iOS 27's audit reads the presenting page behind a modal sheet, at the size its
  text-size check sets. `accessibilityHidden` on the presenter's content did not take it out of XCUITest's tree, so the
  keyboard test holds only the sheet's own elements to its clipping check. A medium-detent sheet also rose 33 points
  during that check, so `ouroAccessibilityAudit` judges clipped text against where the sheets are when each issue
  comes in, as well as where they were before.
- **The keyboard keeps its place (#26).** iOS 26's `.defaultScrollAnchor(.bottom, for: .sizeChanges)` kept the end in
  view as the keyboard arrived; iOS 27 keeps the offset instead, and the text-size check then left the sheet at its
  top. The anchor is gone: as the keyboard arrives at the accessibility sizes, the sheet scrolls so the focused field
  is in view, and the actions when they fit, never cut by the keyboard's edge (taste round 8; `OuroSheetMetrics.keyboardOffset`, found through UIKit's first
  responder), and keeps doing so as the room changes size until someone scrolls; typing starts it again, and lines the app
  adds scroll it only when they push the field out of view (#765). This fixes #26's "scrolls to its end rather
  than to the focused field" and the follow mid-spring. Neither edge of the room cuts through words or the actions
  (taste round 8, lens B): the keyboard's edge never falls inside the actions row, and the top edge only between the
  title's or description's lines (each text's height over its font's line height); where only an offset past the end
  cuts nothing, the sheet adds room after the actions and scrolls once that room is laid out (a scroll begun first
  was put back at the top). The audit reads the title, now stopped in sight, as clipped too, as it does the
  description; the keyboard test excuses it only while wholly in sight. The gallery's `-sheetNotes 1` adds a second field, and
  `testASheetKeepsTheFocusedFieldInSightRatherThanItsEnd` checks the first stays in sight with focus.
- **A lifted sheet's keyboard inset.** iOS 27 lifts a fitted sheet clear of the keyboard yet still insets its scroll
  by the keyboard's whole height (333 points over a 379-point sheet). Below the accessibility sizes the sheet sizes its
  room from that inset, so with two fields the body was squeezed to nothing and the fields scrolled away (taste round 8
  caught it). The sheet now measures what the keyboard really covers with UIKit's keyboard layout guide and caps the
  inset there, for the fitted room and for the focused-field scroll alike. The focused-field test checks the default
  size too: title, both fields and the action in sight.
- **CI ruling.** The free `macos-26` image has Xcode 26.6 with iOS 26.5 as its newest runtime (gallery job of run
  42324176443), and the `xcode-27` runner is billed and capped. So the iOS 27 claim suite runs locally as a required
  release step (`scripts/ios27-claims.sh`, RELEASING.md), and its log is attached to each release. When the free image
  ships Xcode 27, the step moves there.
- **The toaster on the screen itself.** The fault for a dropped toast now says the toaster must be above the sending
  view, and the Components article says a toast sent from the same view's body is dropped.
- **Themes, toggles.** The article now says what each theme looks like, and that a toggle titled with an icon `Label`
  is read by the audit as clipping text: give it a plain title.
- **Not the library's.** The rest of its audit failures came from its own rows (an icon `Label` as each toggle's title)
  and from Xcode's audit reading stock `Form` footers as "Dynamic Type partially unsupported" depending on where they
  sit on the screen; a stock `Form` probe reproduces it on a stock footer.

## Motion on a test's clock (#33)

- **Why.** The gallery's toast-stack Feel film ran on wall time, so on a loaded CI runner its samples thinned and its
  verdicts moved with the load (#28, which #32 fixed for Ouro Feel's own fixture).
- **What.** `OuroMotionClock`: an app installs one as `OuroMotion.clock` for a test, and every animation OuroHX makes
  through `OuroMotion` (and the toast's words fade) runs on it. A SwiftUI `CustomAnimation` wraps the real one and
  hands it the clock's time since it began, so the film shows the real springs, not a model of them (`OuroTokens.Spring
  .animation`, a raw token, is not clocked). The gallery's
  `-clock 1` advances it, and runs the demo's steps, on Ouro Feel's Darwin tick, and the test films with Ouro Feel's
  stepped film: 72 ticks of 0.05 s, no wall-clock waits, no second film.
- **Proof.** On iOS 26.5, the film on an idle Mac and under eight CPU-burning processes (load average 59) gave the same
  verdicts and the same measurements (settle 0.600 s, no jumps, no double draws); 56 of its 60 samples were identical
  and the other four, mid-arrival, differed by up to 15 points.
- **Limits.** Wall-clock waits in the app (a toast's countdown, an animation's `delay`) stay on the wall clock, so the
  demo's toasts wait to be dismissed. A spring interrupted mid-flight adds to the new one rather than merging into it
  (the wrapper cannot reach the spring inside the animation it interrupts), so a tuck's path differs from the screen's
  while both stay continuous. Mid-motion samples can differ between runs, as above. The clock is SPI
  (`@_spi(OuroMotionClock)`), so a shipping app cannot install it by accident: with nothing advancing it, motion never
  ends.
- **Prior art.** Borrowed: Ouro Feel's stepped film and `FeelClock` (#32), and SwiftUI's `CustomAnimation`, whose
  `animate(value:time:context:)` takes the time to show. Watched: Core Animation's `CALayer.speed` and `timeOffset`,
  the classic way to step layer animations, which do not reach SwiftUI's own animations.

## Prior art

| Find | What it does | Verdict |
|---|---|---|
| [Apple HIG: Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons) | 44 by 44 point minimum hit region; prominence by style, not size | **Adopt**: the 44-point claim and the role-driven destructive tone |
| [Apple HIG: Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility) | Reduce Motion means replace sliding with fades; Dynamic Type must not truncate | **Adopt**: `OuroAppearance.fade`, no line limits, actions full width at accessibility sizes |
| [SwiftUI `ContentUnavailableView`](https://developer.apple.com/documentation/swiftui/contentunavailableview) | The system's empty state (iOS 17): label, description, actions | **Borrow** its three slots and the header trait; **ignore** using it directly, since it can't take a theme's colours or web's outline variant |
| [SwiftUI `.sheet` and presentation modifiers](https://developer.apple.com/documentation/swiftui/view/presentationdetents(_:)) | System sheet, detents, drag indicator, background | **Adopt**: `.ouroSheet` is a system sheet, so swipe-down, VoiceOver escape and detents come free; we add the title, close button and fitted height |
| [AccessibilityNotification.Announcement](https://developer.apple.com/documentation/accessibility/accessibilitynotification/announcement) with `accessibilitySpeechAnnouncementPriority` | Spoken announcements with high, default and low priority | **Adopt**: `announce.urgency` maps destructive banners and toasts and warning banners to high, as web's Alert and Toaster do |
| [XCUIApplication `performAccessibilityAudit`](https://developer.apple.com/documentation/xctest/xcuiapplication/performaccessibilityaudit(for:_:)) | Xcode's audit: hit regions, contrast, descriptions, Dynamic Type, clipped text | **Adopt**: it is the gallery tests' main proof |
| [microsoft/fluentui-apple](https://github.com/microsoft/fluentui-apple) | Fluent for iOS and macOS: `Button` styles over a token layer, `Notification` (a toast-like bar), `BottomSheet` | **Borrow** per-component token resolution (our palettes); **ignore** its UIKit-first views and its own bottom-sheet controller, since the system sheet now does the job |
| [material-components-ios](https://github.com/material-components/material-components-ios) (archived) and Material SwiftUI ports | Material buttons, snackbars, banners | **Borrow** the snackbar rule that an action keeps it up and only one action per toast; **ignore** Material's look |
| [shadcn/ui Sonner](https://ui.shadcn.com/docs/components/sonner) / [emilkowalski/sonner](https://github.com/emilkowalski/sonner) | Web's toast: `toast()` from anywhere, one `<Toaster/>`, visible limit, swipe to dismiss | **Adopt** the shape, as web did: `toast(...)` from the environment, `.ouroToaster()` at the root |
| [elai950/AlertToast](https://github.com/elai950/AlertToast), [exyte/PopupView](https://github.com/exyte/PopupView) | Popular SwiftUI toast and popup packages, bound per view with `isPresented` | **Ignore** the per-view binding: one queue at the root keeps web's limits and announcement order; **watch** PopupView's drag handling |
| [pointfreeco/swift-snapshot-testing](https://github.com/pointfreeco/swift-snapshot-testing) | Snapshot strategies, per-OS reference folders by convention | **Borrow** reference folders per OS; **ignore** the dependency, since `OuroSnapshot` already renders in every appearance |
| [Apple HIG: Motion](https://developer.apple.com/design/human-interface-guidelines/motion) and WWDC23 "Animate with springs" | Springs keep velocity through interruption; `duration` and `bounce` | **Adopt**: every component moves on a spring (decision 15) |
| [Apple: Explore UI animation hitches](https://developer.apple.com/documentation/xcode/understanding-hitches-in-your-app) | Hitch ratio in ms per second; under 5 good, over 10 critical | **Adopt**: `MotionTests`' limit |
| iOS 26 system toasts (AirPods, Silent mode) and notification stacks | Top-centre glass capsules; older items tuck behind | **Borrow** the place and the tuck; **ignore** hiding the close control, for `dismiss.reachable` |
| [cashapp/AccessibilitySnapshot](https://github.com/cashapp/AccessibilitySnapshot) | Snapshots of the VoiceOver element tree | **Watch**: a natural next proof for `name.spoken` once it supports SwiftUI-only hosts well |

## OuroBadge (2026-11-14)

The first component past the five, first in the order `2026-11-14-apple-1-0.md` sets.

- **Web's API and defaults.** `tone` (secondary by default) and `variant` (`solid` by default, `soft`, `outline`),
  an optional SF Symbol, web's `h-6 px-2 rounded-md` as a 24-point minimum height, 8 points at the sides and the
  theme's `md` corner (`OuroBadgeMetrics`).
- **A button's colours.** `OuroBadgePalette` is `OuroButtonPalette` for the same tone and variant
  (`aBadgeTakesTheButtonsColours`), so a badge beside a button reads as one family and inherits its proofs of 5:1
  (7:1 under Increase Contrast) in every theme.
- **Words, not a control.** It has no action, so `target.touch` doesn't apply. Web's pressable badge (`onClick`,
  `href`) is an `OuroButton` at size `.sm` here, until an app needs a pressable chip that a button can't draw.
- **One line, until the accessibility sizes.** It keeps web's `whitespace-nowrap` up to the largest standard size,
  then wraps (`text.reflows`).
- **`OuroA2UI` draws the catalog's `Badge` with it** (solid, as web's `A2UISurface` uses its `Badge`), replacing a
  private view whose words were never raised to read on the fill.
- **Claims.** Core's `appliesTo` doesn't list `badge` yet; this release proves `contrast.text`, `text.reflows` and
  `name.spoken` for it here (`ContrastTests`, `BadgeMetricsTests`, the snapshots, and the gallery's `badges` page in
  the audit and `testVoiceOverLabels`). Adding `badge` to core's `appliesTo` is the follow-up.

## OuroCard (2026-11-14)

Second in the 1.0 order.

- **Web's API, without media for now.** A title, a description, an action beside them, a body and a footer;
  `outline` (default) or `plain`; `md` (24 points) or `sm` (16) padding, and none for `plain` (`OuroCardMetrics`).
  Web's `media` slot (an image edge to edge across the top) and `href` (the whole card one link) come in a follow-up.
- **Colours.** `outline` is the theme's `card` with its `cardForeground` title and a `border` edge, raised to 3:1
  under Increase Contrast; `plain` is the page. Title and description read at 5:1 (7:1) in every theme
  (`cardTextReadsInEveryThemeAndMode`).
- **The theme's `xl` corner, continuous**, as `OuroA2UI`'s private card already drew it.
- **The title is a heading** (`name.spoken`), and **at the accessibility sizes the action goes under the title**, so
  the title keeps the width (`text.reflows`, `CardMetricsTests`).
- **`OuroA2UI` draws the catalog's `Card` with it**, small, at the 16 points it drew before. Web's A2UI card is medium
  with its first `Image` as media; Apple matches that once the media slot lands.
- **Claims.** Core's `appliesTo` doesn't list `card` yet (ourostack/ouro-ui-core#48 adds `badge`); the follow-up adds
  `card` to `name.spoken`, `text.reflows` and `contrast.text`.

## OuroItem and OuroItemGroup (2026-11-14)

Third in the 1.0 order: rows are the job our apps hand-roll most (17 views, Spoonjoy 12 and Gatefold 5).

- **Web's API.** A title, a description, leading media and trailing actions; `plain` (default) or `outline`; `md`
  (12 points above and below) or `sm` (8); media at `icon` (a 40-point muted tile, decorative), `sm` (40), `md` (64)
  or `lg` (112) (`OuroItemMetrics`). `systemImage:` is the short way to an icon tile. Web's `href` is `onPress` here.
- **A pressable row is one button**, named by its title, as on web, with its description as its value, at least
  44 points tall (`target.size`), and
  a tap anywhere else on the row presses it too (#721), as web's stretched link; its actions stay their own buttons
  beside it. The media and an `OuroBadge` let the tap through, so a pressable row's media can't hold a control.
- **A pressable row fills under a pointer and while it is held** (#732): core's `hover` token, `accent`, and for a
  press the same fill 8% nearer the words' colour, the step Ouro HX for Windows takes. Its words are raised to 5:1
  (7:1) on each fill, and so are its `OuroButton`s and `OuroBadge`s that have no fill of their own. A plain row's fill
  has the theme's `lg` corner and its content starts 12 points in, web's `px-3`; an `outline` row keeps its 16 and
  fills its box. In a group with a pressable row the label and the other rows move in by the same 12, as on Android
  and Windows, and the lines between rows keep the full width. A row that is off never fills.
- **At the accessibility sizes the actions go under the words and a picture goes above them**, as web's
  `stackBelow` and `mediaAbove` do below a breakpoint; an icon tile stays beside the words (`text.reflows`,
  `ItemMetricsTests`). On Apple the trigger is the text size, not the width.
- **`OuroItemGroup`** names its rows with a label (a heading for VoiceOver) and draws web's `divided` (default),
  `outline` or `plain`. It walks its rows with SwiftUI's `Group(subviews:)`, which the iOS 18 floor allows.
- **Colours.** Words on the page and a tile's symbol on its tile read at 5:1 (7:1), and the lines reach 3:1 under
  Increase Contrast (`itemTextReadsInEveryThemeAndMode`).
- **Not yet:** web's `ItemGroup` `empty` and `ordered`. A2UI's catalog `List` is a list of strings, so `OuroA2UI`
  keeps drawing it as text. Core's `appliesTo` doesn't list `item` yet.

## OuroAvatar (2026-11-14)

Fifth in the 1.0 order: eight hand-drawn avatars and thumbnails, all in Spoonjoy.

- **Web's API.** `name` (required; `nil` while it loads, which shimmers and says `loadingLabel`), `url` or `image`,
  `initials`, `systemImage` (web's `icon`), `alt`, `shape` (`circle`, `square`, `agent`), `color` (`colorful`,
  `brand`, `neutral`), `idForColor`, `size` and `presence` with its `presenceLabel` (`OuroAvatarMetrics`). Web's
  `2xl` and `3xl` are `xxl` and `xxxl`, as a Swift case can't start with a digit.
- **One colour per person on every platform.** `hue(_:)` is web's `hueOf` (FNV, then MurmurHash3's finaliser, scaled
  from the top bits) over the same trimmed, lowercased code points, so Ana is the same hue on web and Apple
  (`theHueIsWebs` checks indexes computed with web's function).
- **Initials are drawn, not read**, as web draws them with CSS: the avatar is one image named by its person, then its
  presence ("Ana Lind, Busy"). Their size is fixed with the avatar's, so the audit has no text to scale.
- **Presence never relies on colour**: each state has its own SF Symbol glyph from 40 points up, and a plain dot
  below, as on web. A square has no presence, as on web.
- **Colours.** The fill is the hue at 18% over the page and the initials are raised to 5:1 (7:1) on it in every
  theme, hue and colour (`avatarInitialsReadOnEveryHueInEveryThemeAndMode`). Web mixes in OKLab; this mixes in sRGB
  and then raises the initials, so the fills differ slightly while the contrast is at least web's.
- **Not yet:** web's `AvatarGroup` and its cut-out "bite" behind the dot (here a ring of the page's colour).

## OuroSeparator and OuroDescriptionList (2026-11-14)

Eleventh and thirteenth in the 1.0 order, shipped together because `OuroA2UI` drew both with private views, so an
agent's surface and an app's screen drew them differently. Now `A2UISurface` draws A2UI's `DescriptionList` and
`Separator` with them.

- **Separator.** Web's `orientation`, `tone` (primary, destructive, success or warning; `secondary` is a surface, so it
  draws as no tone, as on web) and `label`, a word in the middle of a horizontal line ("or"). The line is the theme's
  border, pushed to 3:1 under Increase Contrast like every line, and an outline's width (1 point, 2 under Increase
  Contrast). Apple has no separator role (SwiftUI's `Divider` is silent), so the line is hidden from VoiceOver and a
  label is read as text in its place; web's `decorative` has nothing left to switch, so it is not a parameter.
- **DescriptionList.** Web's `items` (`OuroDescriptionItem(term, details)`, or details drawn as a view) and
  `stackBelow` (`sm` 448 points, `md` 512). Like web's container query, the list's own width decides: the side-by-side
  layout is offered at the breakpoint's width at least (`ViewThatFits`), so a list in a sheet stacks on an iPad. Side by
  side the terms' column is web's `min(40%, 14rem)`, with a line between pairs. At the accessibility sizes it always
  stacks (`text.reflows`, `aDescriptionListStacksWhereItIsNarrow`). A pair whose details are words is one VoiceOver
  element, "Prep time, 20 minutes"; one whose details are a view keeps its parts, so a link in it stays a control.
- **Not yet:** Spoonjoy's `ProfileFigures` (large numbers over small labels) is a stat, not a description list.

## OuroTextField (2026-11-14)

Fourth in the 1.0 order: nine hand-drawn fields (Spoonjoy 6, Gatefold 2, Ouro MD 1).

- **Web's API.** A required `label` that stays above the field and names it (`hideLabel` hides the words, keeps the
  name), `description`, `error`, `required`, `placeholder` (an example, never the name), `type`, `variant` (`outline`
  or `plain`), `size` (`md` 44 points, `lg` 56) and `clearable` (`OuroTextFieldMetrics`).
- **It wraps SwiftUI's `TextField` and `SecureField`**, as the HIG asks of a text field, so selection, dictation,
  autofill and the keyboard stay the system's. `type` sets the keyboard, `textContentType` and, for what must be
  typed exactly (`email`, `url`, `password`, `tel`), no capitalisation or autocorrection, as web's types do.
  `password` adds a show button named "Show password" whose value says shown or hidden, as web's `aria-pressed`.
  Web's `date` and `time` are SwiftUI's `DatePicker` here, and `number` is a later `NumberField`, as on web.
- **VoiceOver** reads the label (with ", required"), then the error, then the description, as web's
  `aria-describedby`; the words drawn around the field are hidden so nothing is read twice
  (`theHintReadsTheErrorThenTheDescription`, the gallery's `textfields` page in `testVoiceOverLabels`).
- **Colours.** Label, text, placeholder, description and error read at 5:1 (7:1) on the page, and the edge, the focus
  ring and the error edge reach 3:1 in every theme, so the box can be found (WCAG 1.4.11). That is more than web's
  `input` border, which is lighter in some themes; a box someone must find is worth the line
  (`textFieldTextAndEdgesReadInEveryThemeAndMode`).
- **Claims.** `target.touch`, `name.spoken`, `text.reflows` and `contrast.text` are proven here
  (`TextFieldMetricsTests`, `ContrastTests`, the snapshots and the gallery audit). Adding `textField` to core's
  `appliesTo`, and its spec, is the follow-up.
- **The audit's "Text clipped".** Xcode's accessibility audit reports every SwiftUI `TextField` (a `UITextField`) as
  possibly clipped at large sizes, because a single-line input scrolls its text sideways, as web's `<input>` does. The
  gallery excuses that one issue on the textfields page only while the field is at least a line of its text tall at
  the size the run uses (`singleLineFieldMisreadings`), so a field that stopped growing with Dynamic Type still fails.

## OuroSegmentedControl and OuroCheckbox (2026-11-14)

The first two controls that hold a value, ninth and tenth in the 1.0 order.

- **Segmented control.** Drawn, not SwiftUI's `.segmented` picker, because the system's is 32 points tall on iPhone
  and core's `target.touch` asks 44 (web's segments are 44 to touch, 36 with a pointer, and so are these). Web's
  `label`, `hideLabel`, `items` (`OuroSegment(label, value:, disabled:)`), `fullWidth`; the value is any `Hashable`
  through a binding. Segments are as wide as the longest label (or share the width with `fullWidth`); the thumb is
  the page's colour on the muted track (web's 16% foreground mix in dark) and slides on the `layout` spring, or
  crossfades under Reduce Motion; a selection haptic plays. Under Increase Contrast the thumb gets a 3:1 edge so the
  pressed segment never rests on a shadow. At the accessibility sizes the segments stack. VoiceOver hears the label,
  then each segment as a button, the pressed one selected; web's radio group has no SwiftUI equivalent.
- **Checkbox.** Drawn too: iOS has no checkbox. Web's `label`, `hideLabel`, `description`, `error`, `required` and
  `indeterminate`; `disabled` is SwiftUI's `.disabled(_:)`. The box is web's 20 points to touch and 16 with a pointer,
  the whole row its 44-point target. Checking fills the box, then draws web's tick along its path over core's `draw`
  duration after `fast`; under Reduce Motion it fades. Its empty edge, its fill and its tick are graphics, so they
  reach 3:1 (WCAG 1.4.11); its words reach 5:1. VoiceOver hears the label (", required"), the state as its value
  ("Checked", "Not checked", "Mixed") with the toggle trait, and the error then the description as its hint.
- **Checkbox motion, matched to web (2026-11-20).** Ari tests Ouro on the checkbox, and web's was better because it
  moves. The native box now follows web's `checkbox-styles.ts` exactly, from core's tokens. The fill, edge and colour
  cross-fade over `fast` on CSS `ease`. Checking then draws the tick along its path over `draw`, ease out, after
  `fast`, and unchecking takes it back over `fast` at once. Under Reduce Motion the whole tick fades over `fast`. The
  dash is web's `M4 8h8` with round caps, and both strokes are web's 2 on the 16-point grid, so 2.5 points on the
  20-point box. Only the box presses in, as on web: the row's button style passes the press to it. Under a pointer
  the empty box's edge is the foreground. With keyboard focus it shows web's 2-point ring, 2 points out, in place of
  the system's. Native leaves out web's dark-mode tint on an empty box (`dark:bg-input/30`): on Pearl's black it
  is 1.1:1, hardly visible, and Apple's accessibility audit fails the row for it. The box is a squircle at every
  size: native divides web's radius (clamped to half the side) by 1.528, the length a continuous corner reaches
  along each edge, since a continuous corner at web's radius on a 20-point box closes into a circle. The press keeps OuroHX's native press
  springs (decision 15) instead of web's 160 ms curve, so a press released early never jumps. Native adds the
  selection haptic. ``OuroCheckboxMark`` is the box on its own, so apps with their own rows, such as Spoonjoy's
  checklists, draw the same box. CheckboxFramesTests films it on the gallery's clock, one frame every 50 ms after
  a tap.
- **Not yet:** web's `CheckboxGroup` (a labelled group with one error), `readOnly`, and form `name`/`value`, which
  have no SwiftUI form to submit to.

## The app's main action (2026-11-21)

- **Web's `--ouro-action`, natively.** On web, a solid primary button, the page's main action, paints
  `--ouro-action` and its foreground when the theme sets them, and the theme's primary when it doesn't. Its disabled
  look comes from `--ouro-action-disabled` and its foreground. Spoonjoy sets them to charcoal by day and amber at
  night, with brass left as its primary. Native takes the same colours through `.ouroAction(light:dark:)`
  (`OuroAction`, `OuroActionColors`). Only a solid primary button reads them; every other tone and variant keeps the
  theme's colours, and the label is still raised until it reads on the fill. Without disabled colours, the main
  action greys out like any button. Web's hover and active fills are left out: native presses with its state layer
  and springs (decision 15).

## OuroSkeleton, OuroSpinner and OuroProgress (2026-11-14)

Seventh and eighth in the 1.0 order, shipped together because they are one job, waiting: the loading half of the 13
hand-drawn states `OuroEmptyState` doesn't cover, and six progress bars and timers.

- **Skeleton.** Web's shapes: `rect`, `text` (`lines`, the last at 60%, each a line box of its text style), `circle`
  (`side`), `row` (an ``OuroItem`` row's height, `count` of them) and `card`. Its fill is the theme's `muted` raised to
  1.3:1 on the page, so a placeholder is seen in every theme while staying quiet. Like web it holds still for a
  second, so a fast load never flickers, then breathes; under Reduce Motion, or with `shimmer: false`, it holds still
  (`motion.reduced`, `aSkeletonHoldsStillUnderReduceMotion`). VoiceOver hears one "Loading" for the group.
- **Spinner.** The system's activity indicator, as the HIG asks, at web's 16, 20 and 32 points, tinted by an optional
  tone and named by what it waits for (web's `label`, "Loading" by default).
- **Progress.** Web's `label`, `value` (`nil` is indeterminate), `min`, `max`, `tone`, `hideLabel`, `showValue` and
  `indeterminateText`. It is drawn, not the system's linear bar, so the filled part reaches 3:1 on its track and the
  page in every tone and theme (WCAG 1.4.11, `loadingReadsInEveryThemeAndMode`), which the system's tinted bar does
  not promise. VoiceOver hears the label and a whole percentage (`aBarSaysHowFarAlong`). An unknown value slides a
  segment, or pulses under Reduce Motion (`testAnUnknownProgressBarPulsesInPlaceUnderReduceMotion`).
- **Not yet:** web's `format` (a value in units, not a percentage) and Spoonjoy's ring timer, which is a `timer`, not
  in 1.0.

## OuroSyncStatus (2026-11-14)

Twelfth in the 1.0 order: the offline and sync lines Gatefold (`SyncStatusLine`), Spoonjoy (`OfflineStatusView`) and
Ouro MD (`DocumentStatusBar`) draw by hand, three of the eight hand-rolled banners.

- Web's `status` (`saved`, `saving`, `offline`, `error`), `labels` and `onRetry`. Each state has its own SF Symbol, so
  none rests on colour; the colours are web's mixes, raised to 5:1 on the page. The saving arrows turn with
  `symbolEffect(.rotate)` and hold still under Reduce Motion.
- VoiceOver hears it only when a problem starts (after web's 1.5 seconds, so it follows what the control that caused
  it says) and when saved follows a problem, at the polite priority; every other save is silent
  (`onlyProblemsAndRecoveriesAreSpoken`). Retry is its own button, 44 points to touch.
- It keeps the size of its longest state, every state laid out unseen behind the current one, so a change never
  moves the page. With `onRetry` that is Retry's 44 points.
- **Not yet:** web moves focus to the line when Retry goes away while focused; SwiftUI has no focus to lose there,
  as VoiceOver stays on the line's position.

## OuroPageHeader (2026-11-14)

Sixth in the 1.0 order: seven hand-drawn section headers and mastheads, all in Spoonjoy.

- **Web's API.** `title`, `eyebrow`, `description`, `actions`, `media`, more content under the description (web's
  `children`), `level` (1 or 2), `size` (`md` or `lg`) and `divider` (`OuroPageHeaderMetrics`). Web's `breadcrumb`
  isn't here: Apple's navigation stack already shows where a page sits.
- **The title is a heading** at web's level (`accessibilityHeading(.h1)` or `.h2`), so VoiceOver's rotor finds it
  (`name.spoken`, `theTitleIsAHeadingAtItsLevel`).
- **Actions beside the title where they fit, under it where they don't**, with SwiftUI's `ViewThatFits`, and always
  under it at the accessibility sizes, as web moves them under the title on phones. On an iPad or a Mac the header
  uses the width; on an iPhone at large sizes the title keeps it (`text.reflows`, `aPageHeaderReflows`).
- **Colours.** Title and description as web; the eyebrow is the theme's primary, raised to 5:1 (7:1) like the rest
  (`pageHeaderTextReadsInEveryThemeAndMode`).

## The fold postures (2026-11-14)

The 1.0 decision asks that the components which change with the iPhone Duo's fold be covered: sheet, item and card.

- **Sheet.** Held as a tabletop, the top half faces the person and the bottom half lies on the table. A sheet that
  rose past the fold would bend over the hinge and cover what is above it, so it rests on the lower half: its height
  is at most that half's, and its content scrolls beyond it (`OuroSheetMetrics.detents(_:fitted:posture:)`,
  `FoldComponentTests`). Spoonjoy's cook mode keeps its controls below the fold for the same reason. Detents the app
  asked for give way to that one height while the tabletop lasts. A book, the cover screen and one page keep the
  sheet's own detents.
- **Posture in the environment.** `OuroFoldReader` sets `\.ouroFoldPosture` for its content and `.ouroSheet` passes
  it into the sheet, so a component reads the fold without the app threading it through.
- **Item and card need no posture of their own.** The fold changes the width they are given, not what they are: an
  app puts them in one pane of the split, and they lay out in that width as in any narrow container. Teaching them to
  look for the fold themselves would put layout that belongs to the page into every row.
- **Not yet:** a Duo simulator run in CI. The rule is pure and unit tested; the real hinge is driven by Spoonjoy's
  on-demand Duo tour.

## Immersive controls (2026-11-20)

Gatefold build 53: tapping a page for the reader's controls stepped the page back and laid paper behind the controls,
so on the folded Duo half the page went (measured: 19 of 19 lines moved and 7 hidden; on an iPad 29 of 29 moved and
16 hidden). Every app that shows controls over a page, a photo or a video meets the same choice, so it is a component
here and a spec in core (`immersive-controls`, with the claim `content.holds-still`).

- **An overlay, never a stack or a padding.** `.ouroImmersiveControls(isPresented:top:bottom:)` draws its bars over
  the content, which keeps its size and place (`contentHoldsStill`). No paper, no dim: the bars are Liquid Glass, one
  `GlassEffectContainer` each, and the app draws its controls in squircle glass shapes.
- **The bands the hardware already takes.** `OuroImmersiveControlsPlacement` puts the top bar at the safe area's top,
  beside a camera housing from `reservedRegions(kind: .occlusion)` (iOS 27.1), so on the Duo's cover screen it stands
  beside the camera, and the bottom bar resting on the home indicator, in the 13 points it takes, across the width
  under the housing. A housing across the middle of the top moves the top bar below it; a band the safe area already
  holds (an iPad's status bar) does not.
- **Safe area passed in when the content ignores it.** An edge-to-edge page ignores the safe area, and everything
  below it reads zero insets (Gatefold's reader did, on the iPad); `safeArea:` takes the screen's own.
- **Motion.** Each bar slides in from its own edge with `OuroAppearance.move(edge:)`, and crossfades under Reduce
  Motion (`motion`).

### Prior art

Read on 2026-11-20.

- [Apple Books in iOS 27.2 (9to5Mac, 2026-10-06)](https://9to5mac.com/2026/10/06/ios-27-2-gives-apple-books-new-design-updates-as-iphone-duo-nears/):
  adopt. Close in the upper-left corner, Bookmark a standalone button in the upper-right, the menu a Liquid Glass menu
  in the lower-right, Back in the lower-left, over a page that holds still.
- [Apple Human Interface Guidelines: Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars):
  adopt, floating Liquid Glass bars of grouped controls.
- Photos and Safari on iOS 26: borrow, controls that come and go over a photo or a page without moving it.
- SwiftUI's `.toolbar` with `.toolbarVisibility(.hidden)`: ignore here. It belongs to a navigation stack, and its bars change
  the content's safe area as they come and go, so content that keeps to the safe area moves with them.

## OuroOtpField (2026-12-28)

Asked for in [#381](https://github.com/ourostack/ouro-ui-apple/issues/381): Poopalz drew its own code field, and Spoonjoy would be the second copy.

- **Its own component, not a type of `OuroTextField`.** Web has `OtpField`, so the name, `length` and `onValueComplete` are web's. A new `OuroTextFieldType` would break every app that switches over the public enum, and would let an email field take a code's length.
- **One field, not web's slots.** SwiftUI's `TextField` with `.oneTimeCode` gets iOS's offer of the code, paste and the edit menu from the system, and VoiceOver reads the code as one value.
- **Digits.** Any script's decimal digits are kept and written as 0 to 9, because a number pad types the digits of its language. The box shows its own copy of the text, so a digit past the end disappears from the screen as well as from `text` (`testACodeIsCleanedAsItIsTypedOrPastedAndCompletesOnce`). One digit typed into a full code changes nothing, so correcting one without deleting it first doesn't send a different code.
- **Left out until an app needs them:** web's `validationType`, `groupSize`, `mask`, `autoSubmit` and `readOnly`.

### Prior art

- [Web's `OtpField`](https://ui.ouroboros.bot/docs/otp-field): adopt its names, ignore its slots.
- [Poopalz's `CodeField`](https://github.com/ourostack/poopalz/pull/90): adopt its look (large, spaced, rounded monospaced digits) and its cleaning after each change.
- [`UITextContentType.oneTimeCode`](https://developer.apple.com/documentation/uikit/uitextcontenttype/onetimecode): adopt.
