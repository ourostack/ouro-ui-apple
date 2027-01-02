# Ouro Feel

Ouro Feel measures how an Apple app feels, deterministically, from a UI test. It turns the checks taste reviewers kept
rewriting by hand into one library every app runs in CI, so agents spend their own judgement only on taste
([taste-rubric.md](taste-rubric.md)).

- **`OuroFeel`** (link it into your UI test bundle) drives XCUITest and reads accessibility snapshots.
- **`OuroFeelCore`** is the pure analysis behind it: no XCTest, so every rule has a unit test (`Tests/OuroFeelTests`).
- **`scripts/ouro-feel-cold.sh`** runs one test N times on fresh simulators and reports the pass rate.

Credit: the checks come from Gatefold's build 17 to 19 reviewer drivers (tap rate, row feel, Settings control,
portrait panel, rotation), Spoonjoy's W10 and W10b jank tools (frame sheets, jump and double-draw scans) and the HX
gallery's motion gate (hitch ratio, from `FrameProbe`).

## Add it

```swift
// Package.swift or Xcode: the UI test target depends on the OuroFeel product.
.package(url: "https://github.com/ourostack/ouro-ui-apple", exact: "1.30.1")
```

```swift
import OuroFeel
import XCTest

@MainActor
final class FeelTests: XCTestCase {
    func testTheWayBack() {
        let app = XCUIApplication()
        app.launch()
        let feel = OuroFeel(app)
        feel.expect(feel.wayBack(from: [.launch, .tab("Kitchen")]))
    }
}
```

`feel.expect(result)` attaches the report to the test, prints it with an `[ouro-feel]` prefix, writes it as text and
JSON to `OURO_FEEL_REPORT_DIR` (pass `TEST_RUNNER_OURO_FEEL_REPORT_DIR=<dir>` to `xcodebuild`), and fails the test if
the check failed. `feel.record(result)` does the same without failing, for a test that expects a known bug to be
caught.

## Every app runs it

Every app built with Ouro UI links `OuroFeel` into its UI test target and runs a Feel walk in CI: every primary
screen, in every device posture the app supports (on an iPhone Duo: closed, open in portrait and open on its side; on
an iPad: portrait and landscape), with every check below that fits the screen. On each screen the walk stops on, one
call runs every check that needs only a look at it: `feel.expect(feel.look())`. A reader also runs its place checks in
each reading mode (paged and scrolling).

Linking `OuroFeel` also makes every `app.launch()` leave out Xcode's copy of the app's log, which can hold up the app's
main thread on a busy Mac. An app first started by `activate()` or `open(_:)` still has it. The app's `print` lines and
crash reports are untouched. A test that wants the copy sets `OS_ACTIVITY_DT_MODE` itself.

When a person reports jank, the first job is the missing check: write the Feel check (or the step) that would have
caught it, see it fail on the bug, then fix the app and see it pass. If no check here covers it, add one (below, Add a
check). Gatefold build 39 is why: none of its four reports (a swipe and a top-edge tap that lost the place, a header
over the text, a text column off the side) was caught, because Gatefold never linked Ouro Feel.

### An app saves its pages

An app also saves its pages once per build, so the builder can see what grew since the last release: `feel.expect(feel.savePages())`
goes through every tab, each from its top to its end, and `feel.savePage("Send sheet")` saves a screen that is on no tab.
An app with a first run launches as somebody new and saves each step of it too, as `feel.savePage("First run 1: Pick a name")`
and so on: that is where a newcomer starts, and the report says so when no page is named that way.
It also does the thing most people open the app for, the way most people do it, and saves the screen it opens on before
any tap, as `feel.savePage("Main job 1: The wheel")`, then one after each tap, as `feel.savePage("Main job 2: Sent")` and so on. The report counts those taps and,
with `--read`, asks which of the pages people only tap through; it says so when none are saved. Save a page of the job
that is on no tab under its own name as well, because the readers who say what gets in a newcomer's way don't see the job's steps.
It fails when a page can't be opened or read to its end, and judges nothing else. The report also names, on every saved page,
a button whose middle is left behind the tab bar where no scrolling brings it out, and, from one step of the main job or first
run to the next, what sits 8 points or more higher or lower on a page that is otherwise laid out as it was. It says nothing when
a scroll, or something put in, taken out or resized, could be why. It sees only pages you save, once they are still:
save the one after the last tap too, as somebody doing it for the first time, when an app likes to add a card. A jump that comes
and goes while the tap is handled isn't in them. Then
`python3 -I scripts/feel-too-much.py now/ before/ --read --source <the app's folder>` writes the report ([taste
rubric](taste-rubric.md), "Before the build goes out"). `--source` lists the pages whose titles are in the code and on no
saved page, such as one you reach by a tap inside a tab.

On GitHub nobody has to run that. Give the app a workflow of its own for it, `.github/workflows/pages.yml`, and its run's
summary holds the report, compared with the last whole run's pages. When a build takes more taps, saves another page or has more to
press than the last one, or first shows such a button or jump, an issue in the app's repository says so; later builds add to it until it's closed:

```yaml
name: Pages
on:
  workflow_dispatch:
    inputs: { sha: { description: "The commit that went out (default: the newest)", required: false, type: string } }
concurrency: pages                             # of builds that go out close together, the newest waits its turn
jobs:
  pages:
    uses: ourostack/ouro-ui-apple/.github/workflows/feel-phones.yml@main
    with:
      name: Poopalz pages                      # not the check's name: their artifacts would overwrite each other
      pages-only: true
      app-ref: ${{ inputs.sha }}
      project: Poopalz.xcodeproj
      scheme: Poopalz
      only-testing: PoopalzUITests/PagesUITests  # the test that calls savePages() and savePage(_:)
      prepare: xcodegen generate
      phones: '["iPhone 17"]'
      purpose: an app that sends a small poop picture to your friends   # what the reader of its words is told, and all of it
      reader: somebody with this app on their iPhone, and two friends who have it too
    secrets:
      COPILOT_GITHUB_TOKEN: ${{ secrets.COPILOT_GITHUB_TOKEN }}
    permissions: { contents: read, issues: write, actions: read }   # actions: read finds the last run's pages
```

A fresh reader then reads the words: a model that has never seen the app gets every saved page in order, `purpose` and `reader`,
and nothing about what to look for. The first time it answers for every page, and after that for the ones whose words no reader
has read, with every page in front of it (or fewer, down to one, when it can't answer for all at once), so a build nobody could read
is read with the next one. A change of a time, a date or a number isn't new words, and nothing sees a change in words that are
only in the picture, with no label. The lines it couldn't make sense of go on the same issue, each with its page, and once (now and then twice, when it first quoted only a word or two that several lines share, or copied a line wrongly); the
run's summary holds the rest of what it said. It blocks nothing, and when no reader could run, the summary says nobody read the
words. So save the pages people see before an answer comes and when none does, wherever the app has them: loading, slow,
offline, empty and not allowed. Those are the ones nobody opens by hand. `COPILOT_GITHUB_TOKEN` is a token whose only permission
is "Copilot Requests". The pictures go to that model, so the pages hold made-up people and words only, and so do `purpose` and
`reader`.

The workflow that sends the build starts it once the build is out, in a job with `actions: write`:

```yaml
- name: Save this build's pages, for the review of what grew
  continue-on-error: true
  env: { GH_TOKEN: "${{ github.token }}", SHA: "${{ needs.pick.outputs.sha }}" }   # the commit that went out
  run: gh workflow run pages.yml -R "$GITHUB_REPOSITORY" -f "sha=$SHA"
```

Don't call it from the workflow that sends the build: that run would last until the pages are saved, up to an hour or more,
and where runs take turns the next build would wait for it. A page that can't be saved, or a phone that won't start, is a
warning. An app that can't be checked out, prepared or built shows a red job, and the run still ends green.

An app that calls apple-distribution-kit's own `testflight.yml` isn't told which commit went out. Start `pages.yml` in a job
that needs that one, and leave out `-f "sha=$SHA"`: it takes the default branch's newest commit.

Where your other checks run every test in the target, have this one skip itself there: `pages-only` sets
`OURO_FEEL_PAGES` to `1` for the tests.

```swift
try XCTSkipUnless(ProcessInfo.processInfo.environment["OURO_FEEL_PAGES"] == "1", "Saves pages for the build that goes out")
```

## The principles

Ouro Feel holds an app to a few promises. Each promise owns a set of checks, and the set is open: every time a person
meets jank no check caught, it gets a check of its own, named for the promise it keeps rather than for the bug. The
promises are `FeelPrinciple`, the checks `FeelCheck` (`FeelCheck.all`); a check's report carries its name
(`FeelResult.check`). The same list, as data, is [checks.json](checks.json), which ui.ouroboros.bot draws its Ouro Feel
page from; `CatalogTests` fails when the file falls behind the code.

- **[Your intent is the unit](#your-intent-is-the-unit).** What you meant takes one go: one tap lands, one tap finishes
  what it started, and every way in has a way back out.
- **[Your place is yours](#your-place-is-yours).** Where you are reading or working stays put through relaunches,
  turns, stray touches and late replies.
- **[The content is the canvas](#the-content-is-the-canvas).** What you read fills its space and stays there: inside
  the window, still on every axis it doesn't scroll, and never covered or crowded out by chrome.
- **[Posture changes re-lay out in place](#posture-changes-re-lay-out-in-place).** When the device turns, folds or
  unfolds, the screen lays out as if it had launched that way: nothing lingers from the old shape, and nothing runs
  across the fold.
- **[Motion and chrome never surprise](#motion-and-chrome-never-surprise).** Nothing moves unbidden: things move once, on
  purpose, at the display's pace, and the screen only ever shows where it was or where it is going. No ghost, no jump,
  no snap, no flicker, no stall.

Ouro Feel's first checks were its genres of jank (`FeelGenre`), and each is still a `FeelCheck`
(`FeelCheck(genre)`). That enum stays as it is so no app's code breaks; every check added since lives only in
`FeelCheck`.

The way back is the app-wide check: give it your entry points and it visits every screen it can reach by tapping
cells, links and buttons, checking each screen's layout on the way. Name the overlays to check; the motion and place
checks watch the elements and steps you give them.

## Add a check

A jank report no check caught is the usual start, and adding a check should take an afternoon, not a design review.

1. **Name the promise it keeps,** not the bug: "viewport holds still", not "the page drags sideways". Pick the
   principle it serves; if it serves none, that is a new principle, and worth a line in the decision record.
2. **Add it to `FeelCheck`** (`Sources/OuroFeelCore/FeelGenre.swift`): a `static let` with its name, what good feels
   like, its principle and its calls, and a line in `FeelCheck.all`. Adding to `FeelCheck` never breaks an app's code
   (`scripts/api-break.sh` agrees); `FeelGenre` stays closed.
3. **Judge it in `OuroFeelCore`,** a pure function from what was read to a `FeelResult` built with `FeelResult.judged`,
   with a unit test in `Tests/OuroFeelTests` for the bug, for its near misses and for what it cannot see ("could not
   check", never a pass).
4. **Read the screen in `OuroFeel`,** an `OuroFeel` method that drives XCUITest and hands what it read to the judge,
   with poses where layout can change.
5. **Prove it on the fixture:** a page in `Examples/OuroFeelFixture` with the bug behind `-bug 1`, and a test in
   `FeelCatchesTests` that sees it fail with the bug and pass without it. CI's last Feel shard runs any test the shard
   plan doesn't name, so a new test needs no plan edit.
6. **Get it to every app.** A check that needs only a look at the screen joins `look()`, and apps have it when they upgrade.
   One that needs a step of the app's own sets `everyApp`: where the call goes, and the line. Ouro UI's daily sweep then opens an
   issue in each app that lacks it. The check is done when the apps run it, not when it merges.
7. **Write it down:** run `OURO_FEEL_WRITE_CATALOG=1 swift test --filter CatalogTests` to update `checks.json`, add its
   row
   to the principle's table above and its section below, and say where it came from.

Then run it on the app that showed the jank, see it fail there, and let that app's fix make it pass.

## Run it on every iPhone

A layout that holds on one phone can break on the next, so an app's CI calls two shared workflows and copies neither:

- [`feel-phones.yml`](../../.github/workflows/feel-phones.yml), on every pull request: one build, then the app's Feel
  tests on the current lineup from the largest (Pro Max) through the Air, the base phone and the e to the smallest (the
  13 mini and the SE), on free runners. When a phone's only failures are the machine's
  (`scripts/ci-ui-infra.sh`), what has not passed runs once more there, then the whole run on a fresh runner, all in the same run.
  An app that froze itself gets no other go: two looks at it, at least 20 seconds apart, both found its main thread busy in the same function
  of its own (`scripts/ci-stalls.py`). Each stall goes on the app's "stalls" issue with what the main thread was doing and the Mac's load.
  A test that lost a tap to the simulator while the app went on answering is named in the run's warning and not on that issue.
  A run on a `probe/` branch keeps its stalls in its own summary, where whoever started it reads them.
  A phone GitHub never gave a Mac shows as cancelled, and its run stays red even after that phone passed on a fresh runner. So the
  run's page also has a note that says every phone passed, or which ones failed and which were never tested, with a table in the
  summary. A phone that was never tested is not a pass. When every phone passed and the run is still red, no phone's tests are why.
  A phone it can't tell about is said to be not known. A private app's caller must grant `actions: read` for the note. If you rerun
  one job that isn't a phone's, GitHub keeps the note on the earlier attempt, and the new one lists each phone's job as it was.
- The same workflow, in the one that sends builds to TestFlight, with `app-ref` set to the commit it ships and
  `phones: '["iPhone Duo"]'`. With one phone, one Mac builds and tests. The job's name then ends in that commit, and `apple-distribution-kit` sends an iPhone build
  only when Feel passed on it ([the kit manual](https://github.com/ourostack/apple-distribution-kit/blob/main/docs/manual.md)).
  The job that publishes builds with the package versions Feel tested: it calls the action
  [`tested-packages`](../../.github/actions/tested-packages/action.yml) with the same `name`, then its build script runs
  `sh "$TESTED_PACKAGES" use App.xcodeproj` once the project is generated, archives with
  `-onlyUsePackageVersionsFromResolvedFile`, and runs `sh "$TESTED_PACKAGES" check App.xcodeproj`. Each stops the job when
  the versions can't be the tested ones.
- [`duo-tour.yml`](../../.github/workflows/duo-tour.yml), on `main`, releases and on demand: the iPhone Duo, folded by a
  real hinge. Its cover puts the clock and the tabs in a column at the side, so run `clearOfChrome` on every tab there.
  While it is open, swipe from `app.windows.firstMatch`: `app.swipeUp()` moved nothing in Housesitter's test, and the next
  tap was lost (#486).
- When one app's tests take too long for one Mac, build them once and give each call some of them: both workflows take
  `products-artifact`, the name of an artifact the same run already has. It holds `products.tar`, the `Products` folder that
  `xcodebuild build-for-testing` made with the Xcode that will run it. Give each call its own `name`.

## Your intent is the unit

What you meant takes one go: one tap lands, one tap finishes what it started, and every way in has a way back out.

| Check | What good feels like | Call |
|---|---|---|
| the way back | Every screen you reach has a visible way back and a gesture back, and both return you where you were. | `feel.wayBack(from:follow:depth:)` |
| overlay dismissal | Every sidebar, popover and menu goes away with a tap outside it, and once you pick something in it. | `feel.overlays(_:)` |
| tap landing | One tap anywhere on a control works, every time, with no second try. | `feel.tapLanding(on:trials:spots:title:rowToggles:baseline:rapid:rapidBaseline:)`, `feel.osBaseline(rapid:)` |
| one action finishes the intent | A tap that starts slow work (a download, a load, a sign-in) finishes what you asked for when the work is done; you never tap it twice. | `feel.finishesIntent(_:opens:within:quiet:)`, `feel.finishesIntent(_:named:within:quiet:done:)` |
| a jump lands on its own, on time | A jump (a contents entry, a search hit, a scrubber drop) lands on its target within its budget, with no further tap. | `feel.landsOnItsOwn(_:on:budget:within:nudge:)`, `feel.landsOnItsOwn(named:budget:within:nudge:jump:landed:)` |
| every target is big enough to hit | Every button, link and tab is at least the platform's default control size (44 by 44 points on iOS), so a tap lands where you aim. | `feel.targetsBigEnough(minimum:ignoring:poses:)` |
| the keyboard has a way down | Once the keyboard is up, a button you can see or a drag down what you are reading puts it away. | `feel.keyboardHasAWayDown(in:)` |
| nothing opens unasked | Until you do something, nothing opens over your screen: no sheet, alert, card or iOS question at launch, after an update or on a timer. | `feel.nothingOpensUnasked(for:ignoring:)` |
| a sheet shows a way out | With a sheet open you can see how to leave it: a grabber, or a button that says Close, Cancel or Done. | `feel.sheetShowsAWayOut()` |
| a page stays until you close it | Picking an answer never closes the page it is on or moves you to another: it stays until you close it or press something that finishes it. | `feel.staysOpen(afterPicking:with:for:)` |
| a tapped notification opens what it is about | Tapping a notification opens the app on what it told you about, whether the app was closed or in the background, and the app stays open. | `feel.notificationOpens(in:payload:landing:leave:)` |

### The way back

Proves: every screen reachable from your entry points, up to `depth` taps deep, has a visible back control (a
navigation bar's leading button, or a Back, Close, Done, Cancel or Dismiss button inside the window) that returns, and
a gesture (an edge swipe, else a swipe down) that returns. It also checks each reached screen's controls lie inside
the window (`alsoInsideWindow: false` turns that off).

Flags: `from:` entry points (`.launch`, `.tab("Kitchen")`, or `FeelEntry("name") { app in … }`, whose screen the walk
waits for, up to `readyTimeout`, since a busy machine can hold a tap for seconds; one that never leaves the launch screen is
reported as not checked, so start from `.launch` for the screen the app launches on); `follow:` what it
may tap (cells and links by default; `FeelFollow(types: [.cell, .link, .button])` reaches sheets and covers too;
`FeelFollow(types: [], prefixes: ["recipe."])` for only your own identifiers). It never taps a back control, a menu
button (a SwiftUI `Menu` shows up as a plain button, so the walk taps it and checks the menu as an overlay), anything inside a tab bar, segmented control, picker or menu (they switch what a screen shows), or one whose
identifier or label says delete, remove, sign out, clear, pay, checkout, send, share or the like
(`FeelSafety.dangerous`, matched across camelCase, acronyms and punctuation). A tap reached a new screen when it replaced a navigation bar (known by its title and its back button's label, so an
untitled bar counts; Done, Cancel and Close do not name a bar), brought a bar with a back button, or took away most
of the screen's own texts and controls (the tab, navigation and toolbar chrome every screen shares is left out, and
content scrolled out of view still counts as there), so a push stays a push when its page shares a control with the
last one or scrolls under a tab bar. A tap that keeps the bars, most of the screen's controls and most of its content
did not reach a new screen, and neither did one that hid the screen but brought no navigation bar or way back of its own
and covers under 60% of the window (a system menu hides what is behind it). What such a tap added is an overlay when
it hid the screen or floats over controls that stayed where they were (never when it replaced the bar or the content); otherwise it changed the screen in place
(edit mode, a row expanding, "Show more"), which the report notes. A tap that swaps most of a screen's texts in place (paging, a filter row that rebuilds the
list) reads as a new screen and is asked for a way back; follow such controls out of the walk with `prefixes`. If new elements appeared (a menu, a popover), the walk checks that overlay as the overlay
genre does: a tap outside it, on nothing the screen behind would act on, must close it, and so must picking its
topmost safe item; one that stays open fails the way back. An item that opens a submenu is picked through it: only
when its header takes the picked item's place (or the item goes) is the submenu's own topmost item picked, and only
an item over the menu, never something new elsewhere (a toast's Undo), so a menu that stays open after a pick still
fails. A popover that holds only a stepper or slider (which it stays open to adjust) is asked only for the tap
outside; one that also has a button (Apply, or failing an item its Done or Close) must close on it. An overlay with
nothing safe to pick (each item reads as destructive) is asked only for the tap outside too. The report notes both. A
tap outside that goes through the overlay and changes the screen behind (opening a row) counts as no dismissal: the
report says it could not be checked. A tap that
changes the selected tab of a bottom tab bar ("See all" taking you to the Recipes tab) and lands on that tab's root
has its tab button as its way back: the report notes it and the walk returns by the button for the tab it started on.
The walk learns each tab's root once, from a fresh launch (up to two relaunches per tab, listed in the report). One that lands
anywhere else on that tab ("Open in Recipes" pushing a page) is checked like any other screen: a back control and an
edge swipe must each reach that tab's root. A root is told by its navigation bar titles (by the whole screen when it has none), so it holds
while the root's content loads or is filtered; a page pushed there under the root's own title with its back button
hidden would be noted as a tab switch rather than failed. A pager taller than half the window at the leading edge is
not kept clear of the lower edge swipe. Tabs are told by their
place in the bar, and the tab bar is never part of a screen's identity, since the system renames its buttons once a
page has been pushed. The iPad sidebar, which lists tabs as cells, is not read as a tab bar. The fixture holds each
of these shapes beside a near miss that is a real bug (`testWhatIsNotABrokenWayBack`,
`testNearMissesOfWhatIsNotABrokenWayBack`). If a pick leaves the screen, the walk relaunches back rather
than carrying on from there, and a control that is gone by the time the walk comes to it is reported as not checked.
Two limits: a pushed screen with its bar hidden, or a cover with no Close button, that covers under 60% of the window
is judged as an overlay, so it fails as "a tap outside did not dismiss it" rather than "no visible way back"; and a
half-height sheet with no navigation bar is expected to close on a pick, as a menu does; and a label or badge
that appears over a control for good (a like count) reads as an overlay that did not close. The keyboard is never
part of the screen or an overlay. After a pick, the walk re-reads the screen's controls, so a row the pick renamed is
followed under its new name; a screen whose controls keep renaming stops the walk there after three times as many
tries as it first found, reported as not checked. The walk relaunches the app only to recover (an
overlay that stayed open, a screen it could not leave), lists every relaunch in the report, and says how many in the
summary line, so a PASS is never read as recovery-free. When buttons are followed, Save or Add can still be tapped, so launch into a fixture state
that is safe to change and repeat. `depth:` (default 2), `limit:` (default 40 screens); each screen already seen costs a
relaunch, so keep long lists out of the walk with `prefixes`. Its edge swipe starts at the navigation bar's height,
above any list row, so a missing pop gesture never fires a row's swipe action. If that moves nothing, a second edge
swipe goes beside the page's middle, at a height where nothing reaches the edge (any cell, keyed or not, and any short
scroll view, a carousel), and is not sent when every such height is taken: a zoom transition's pop does not start from
the bar's height (seen on iOS 27.2).

Before each gesture the walk waits for the screen to land (navigation bars and buttons holding still), since a push
still sliding in ignores a back swipe. It watches each gesture while the finger is down (a few of the screen's texts,
each with a label no other text on the screen has, for a swipe across; for a swipe down, the buttons in the screen's
navigation bar, else its texts). A gesture that does not return is sent once more, slower (a longer press, a slow
drag nearly across, a hold before letting go), because a loaded machine can drop a synthesized drag, so it moves
nothing, or rush it, so the screen starts to follow and settles back. If no gesture returns even then, the walk tells
two failures apart:

- **No way back.** A swipe moved the screen and, even sent slowly, it settled back where it was (a sheet that refuses
  a pull down). That is a bug found, as is a screen with no visible back control.
- **The gesture never arrived.** No swipe moved anything, even sent slowly, so no transition started. The screen is
  reported as not checked, because from outside the app a gesture that is off on that screen (a hidden system back
  button turns the edge swipe off) looks the same as a touch that never reached the app. Not checked still fails the
  run, and unlike other not-checked findings it is often a real bug: look at the screen before you rerun.

Run the walk on an iPhone simulator: on the iOS 27.2 iPad simulator it finds the visible way back, but its edge swipe
and swipe down did not return even from a plain push, so on iPad it reports missing gestures that a person would not
miss. Making the gestures work on iPad is planned for v0.2.

```swift
feel.expect(feel.wayBack(from: [.launch], follow: FeelFollow(prefixes: ["recipe.", "chef."]), depth: 2))
```

### Overlay dismissal

Proves: each overlay you name appears, goes away on a tap outside it, and (with `pick:`) goes away once you pick an
item in it, as a compact sidebar should.

```swift
feel.expect(feel.overlays([
    .button("sidebar.toggle", overlay: "sidebar", pick: "sidebar.saved"),
    .button("Sort", overlay: "sort.menu"),
]))
```

On iOS 27 a menu opened from the navigation bar of a screen with tabs keeps animating, and XCUITest waits for animations to
stop: 60 seconds after the tap that opens it, and 60 more after the tap that picks from it. That includes the More menu iOS
puts in the bar of a folded iPhone Duo. In your own tests, tap both with `feel.tap(_:)`, which skips that wait and taps once
the element holds still. Do the same inside a `FeelOverlay`'s own `open:`. Feel's overlay checks tap that way while an overlay
is open; the tap with which a `feel.wayBack` walk first tries a control still waits, so a menu like that costs it one wait.

```swift
feel.tap(app.buttons["BottomOverflowBarButtonItem"].firstMatch)   // iOS's More menu
feel.tap(app.buttons["Chefs"].firstMatch)                         // an item in it
```

### Tap landing

Proves: single taps, never retried, land at the centre and the four edges (4 pt in). A loaded machine can report a
change late, so a tap that has not landed within `within` gets twice as long again before it counts as a miss; one
that lands then is noted as late. A zero-length press
(`.zeroPress`) is opt-in: a system Toggle ignored it 3 times in 3 on the iOS 27.2 simulator, so it is only fair for a
control that acts on touch-down. With a
`title:` it also taps the row's title and the gap beside it: `rowToggles: true` when the row acts as one button,
`false` (default) when it should not. A tap lands when `read` (default: the control's value) changes within `within` seconds (default 3, since a busy
simulator is slow to report a change).
Paced taps wait 0.6 s after each one for the control to settle.
`baseline:` takes `feel.osBaseline()`, the same loop on a Settings switch on this simulator; when that misses too, the
report marks "the simulator may be dropping taps" as inference.

People also tap while a control is still animating. For a control with two states (a switch, a checkbox, passed
as the element itself), `rapid:` adds that many double taps at its centre (off by default, since a counter, a stepper
or a row that opens a screen never ends where it started), each from a settled control. A pair that ends where it
started had both taps land, or neither; one that ends changed lost a tap. Each pair is read once the control has held
still for a second (a loaded machine can apply the second tap late), never resent. It is read from where the control ends, so
the report marks it as inference, and it is scored only when the paced single taps at the centre all landed (otherwise could not check). XCUITest's
single taps wait for the app to go idle, about 0.6 s apart, so only its double tap sends taps faster than an animation.
Because "neither landed" also ends where it started, one triple tap follows the pairs (an element tap, since a coordinate has no triple; the same touch path): if every pair
ended where it started, the triple must end changed to show quick taps reach the control, or the result is could not
check. That catches a control that swallows every burst, not one that eats exactly the second tap of each.

The bar is absolute: every pair must end where it started. Our bar is higher than UIKit's: on the iOS 27.2 simulator
the Settings switch (a UIKit switch) kept only the first tap of a double tap, 0 pairs in 5, while a SwiftUI `Toggle`
kept both in 5 of 5. So `rapidBaseline:` (`feel.osBaseline(rapid: true)`, the same double taps on a Settings switch's
knob, since XCUITest gives that switch the whole row's frame, where a tap does nothing) is opt-in context only: the
report gives both rates (`rapid rate`, `rapid baseline`) and says "the OS control also drops these", but a baseline
never turns a fail into a pass.

```swift
let baseline = feel.osBaseline()
let rapidBaseline = feel.osBaseline(rapid: true)
feel.expect(feel.tapLanding(on: app.switches["appearance.pageNumbers"], trials: 5,
                            title: app.staticTexts["Page Numbers"], rowToggles: true,
                            baseline: baseline, rapid: 5, rapidBaseline: rapidBaseline))
```

### One action finishes the intent

Proves: one tap on a control that starts slow work (a download, a load, a sign-in) ends with what you asked for on
screen, with no second tap. It taps once, then waits up to `within` seconds (30 by default) for `opens` (an identifier
or label), or for your `done` to hold. The screen counts as busy while anything on it changes (words, values such as a
progress figure, frames) or a spinner or progress bar shows. Once it has held still, with nothing busy, for twice
`quiet` seconds (`quiet` is 3 by default; the second half is for work that runs on with nothing on screen to show it)
and the intent is not done, then if the same control is back, it taps that control once more: if the second tap finishes the intent, the first tap's work
was dropped when it ended, and the check fails. When the intent never finishes, even after a second tap, or the
control is gone once the screen settles, it could not check: the work may have failed in the test's state, or need
longer. So does an intent already done before the tap: name something only the finished intent shows (the open book's
page, not its title in the library). Launch into a state where the work is needed (the book not downloaded) and is
safe to repeat. Work that runs longer than twice `quiet` with nothing changing on screen reads as dropped, so show progress
while it runs, or raise `quiet`.

```swift
feel.expect(feel.finishesIntent(app.buttons["library.book.mobyDick"], opens: "reader.page"))
feel.expect(feel.finishesIntent(app.buttons["Sign In"], named: "signing in") { app.tabBars.firstMatch.exists })
```

From Gatefold, 2026-11-27: opening a book that was not downloaded downloaded it and stopped there, so it took a second
tap to open. The fixture's `intent` page has the same book (`testOneActionFinishesTheIntent`).

### A jump lands on its own, on time

Proves: a jump (a Contents entry, a search result, a scrubber drop, a link) brings its target on screen within
`budget` seconds (2 by default), with no further input. `feel.landsOnItsOwn(control, on: target)` taps the control;
`feel.landsOnItsOwn(named:jump:landed:)` runs any action (a scrubber drag and release) and waits for your `landed` to
hold. It waits up to `within` seconds (10 by default) and times the jump from when the action returned, since XCUITest
waits for the app to go idle around a tap; that wait is reported as `action seconds`. Landing past the budget fails.
If it has not landed once `within` is over, it taps the middle of the window once (`nudge`): a jump that lands only
then was waiting for input, and fails. One that never lands, even after the tap, could not be checked: the jump may
have been lost, or the target is named wrong. So could one whose target was already on screen: name what only the
landed jump shows (an element of the target page's own, not a title the Contents entry and the page both show). The
target has landed once it shows in the window; one that exists off screen (the next page, laid out ahead) has not. The
2 s default is for a simulator on a loaded CI runner; give a device its own budget.

```swift
// "reader.chapter14.text": an identifier only chapter 14's page shows.
feel.expect(feel.landsOnItsOwn(app.buttons["contents.chapter14"], on: "reader.chapter14.text"))
feel.expect(feel.landsOnItsOwn(named: "the scrubber to the end", jump: { scrubber.adjust(toNormalizedSliderPosition: 1) },
                               landed: { app.staticTexts["Chapter LXI"].exists }))
```

From Gatefold, 2026-11-27 (ourostack/gatefold#651): Contents, search and scrubber jumps held the old page greyed for 4
to 8 s, and on the iPhone and the Duo's cover screen they landed only at the next tap on the page. The fixture's `jump`
page waits for that tap in its bug build (`testAJumpLandsOnItsOwn`).

### Every target is big enough to hit

Proves: in each pose, every enabled button, link, tab and menu on screen is at least the platform's default control
size by its accessibility frame, from the table under "Offer sufficiently sized controls" in [Apple's Human Interface
Guidelines, Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility#Mobility): 44 by
44 points on iOS, iPadOS and watchOS, 28 on macOS (Mac Catalyst too), 60 on visionOS (`FeelTargets.minimum`; pass
`minimum:` for another line). The system's own controls that Apple sizes below it are left out, with everything inside them: switches,
sliders, steppers, text fields, search fields and text views (so a field's clear button), a segmented control's
segments, pickers, the keyboard's keys, a sheet's grabber and a Mac window's close, minimise, zoom and full-screen
buttons. Name anything else to leave out in `ignoring:` (an
inline link in running text). A finding is marked inference: a UIKit control that
answers taps beyond its frame (`point(inside:with:)`) is bigger than it reads. In SwiftUI, give a small glyph its
44-point frame inside the button's label (`.frame(width: 44, height: 44).contentShape(Rectangle())`), so the frame
accessibility reports is the one a finger hits. The HX gallery's `testEveryControlIs44Points` holds Ouro's own
components to the same line.

```swift
feel.expect(feel.targetsBigEnough(poses: FeelPose.roundTrip))
```

From the Gatefold jank hunt, 2026-11-27: the hunt's own notes (not public, and no issue was filed) record a dump of the
iPhone Duo's reader with `reader.close` at a 14 by 14 point accessibility frame, and call it unverified as a real
tap-size problem; it is cheap to check everywhere. The fixture's `targets`
page has a 14-point close button in its bug build (`testEveryTargetIsBigEnoughToHit`).

### Nothing opens unasked

Proves: for 6 seconds after a launch, with nothing tapped, no sheet, cover, alert, dialog, popover or iOS permission question
opens, and no card floats over the page waiting to be put away. It counts the layers iOS puts over the page in the app's
window, and reads iOS's own questions from SpringBoard. A card has no layer of its own, so it is found by a button named to put
something away (Close, Not now, Got it), drawn over what scrolls and still there at the end; a toast goes by itself.

Call it before the test touches anything, at a fresh launch and at one with the state an updated person has.

```swift
app.launch()
feel.expect(feel.nothingOpensUnasked())
```

`feel.look()` watches too, on iPhone and iPad: it fails when a sheet, cover, alert, dialog, popover or iOS question opens over the
screen between its first check and its last, a few seconds with nothing tapped. So a walk that looks at every screen catches a
pop-up on a timer with no line of its own. It can't tell a pop-up at launch from one the test asked for, nor does it look for cards, so the line above stays.

Neither sees a card on a page with nothing that scrolls, one whose button is named in another language, or a pop-up an app
draws in a window of its own. A button that is there because the person asked, such as Close over the book they left open, goes
in `ignoring:`.

From Poopalz, 2026-12-25 (Ari): a news sheet opened at launch after an update. "popups just answer a question nobody had asked
yet." The rule for every platform is core's
[things open when asked](https://github.com/ourostack/ouro-ui-core/blob/main/standard/hx/opens-when-asked.md). The fixture's
`unasked` page opens each kind by itself (`testNothingOpensUnasked`), or while
it is looked at (`testOneLookCatchesWhatOpensMeanwhile`).

### A page stays until you close it

Proves: three seconds after you pick an answer, the rest of that page is still there.

```swift
app.buttons["How was it?"].tap()
feel.expect(feel.staysOpen(afterPicking: app.buttons["Smooth"], with: app.buttons["Done"]))
```

`with:` names something else on the page that the answer doesn't scroll away or replace. Use it on every page that asks more
than one thing. A menu with one choice and nothing else may close once the choice is made, so don't use it there. It can't
see a page that waits longer than `for:` before it closes.

From Poopalz, 2026-12-26 (Ari): "clicked my thing on the scale and whole thing got dismissed!" The page closed itself 0.7 s
after one answer, with the other questions still on it. The rule for every platform is `OA-05` in core's
[things open and close when asked](https://github.com/ourostack/ouro-ui-core/blob/main/standard/hx/opens-when-asked.md). The
fixture's `stays` page closes itself in its bug build (`testAPageStaysOpen`).

### A sheet shows a way out

Proves: with a sheet open, its grabber or a button that says Close, Cancel, Done or the like is on screen. A pull down that
nothing hints at isn't enough. `feel.look()` runs it whenever a sheet is open, so an app that calls that has it already.

An alert or a dialog ends with a choice, and a full-screen cover may be a step nobody is meant to leave (signing in), so none of
them is judged. It reads English names only, and doesn't press the button: `feel.wayBack` does.

From Poopalz's send sheet, 2026-12-25. The fixture's `wayout` page shows neither in its bug build (`testASheetShowsAWayOut`).

### A tapped notification opens what it is about

Proves: the banner of a real notification, tapped with the app closed and again with it in the background, opens the app, which is
still in front five seconds later with what the notification was about on screen.

```swift
// First have the test do what makes the app ask to send notifications. The check presses Allow.
feel.expect(feel.notificationOpens(in: "bot.ouro.housesitter", payload: ["kind": "answer"], landing: app.textFields["Message"]))
```

`payload:` is what the app reads from its own notifications; the banner's words are the check's. `landing:` names something only on
the screen it opens. iOS starts a closed app with none of the test's launch arguments, so it must be there without them.
An app that opens where you left it also needs `leave:`, which takes it off that screen before each notification.

**Run it on iOS 27.2 or later,** which `feel-phones.yml` has with `runner: xcode-27`; its own runner has iOS 26. An `async` delegate method that isn't on the main actor answers UIKit off the main thread, and iOS 27 then
closes the app ([cause and fix](https://9io.ai/blog/ios-27-notification-tap-crash)). iOS 26 keeps it open. So can iOS 27.1:
on a shut iPhone Duo, the fixture that iOS 27.2 closed on every tap was still open five seconds after each tap from the background,
and closed on two of three from closed ([#803](https://github.com/ourostack/ouro-ui-apple/issues/803)). A pass on either says so in a note. Write
`userNotificationCenter(_:didReceive:withCompletionHandler:)` and call its handler on the main thread. `feel-phones.yml` warns an app that
handles notifications and never runs this check, and names each `async` method not marked `@MainActor` (`scripts/feel-notifications.py`).

It needs a simulator, and `python3 -I scripts/simulator-push.py` from this repository running on the Mac: a test can't reach the
Mac's simulator service from inside a simulator, so that sends its notification with `simctl push`. `feel-phones.yml` and
`duo-tour.yml` start it. Home does nothing on a simulated iPhone Duo (iOS 27.1), so there the check opens
Settings to put your app in the background. It says nothing about whether a real push arrives; the
[two-phone walk](../../README.md#apps-walk-their-first-run-on-two-phones) does that. On the Lock Screen and in Notification Center, taps opened no app on an iOS 27.2
simulator (the same write-up), so only banners are checked.

An app that closes on the tap is told as that, even when it goes before it was ever seen in front. A `landing` that can't be read, or that matches
more than one element, gives "could not check" with the reason.

From Housesitter, 2026-12-27, which closed when a tester tapped its notification. The fixture's `tapped` page loses the message or stops
in its bug builds (`testATappedNotificationOpensWhatItIsAbout`).

## Your place is yours

Where you are reading or working stays put through relaunches, turns, stray touches and late replies.

| Check | What good feels like | Call |
|---|---|---|
| place stability | Reopen, relaunch or turn the device and you are exactly where you were. | `feel.place(across:read:)` |
| place kept through stray input | A stray tap (the middle, the top edge), an edge swipe that goes nowhere, a swipe across and back, dismissing a sheet or leaving the app never moves your place. | `feel.placeHeld(across:reads:between:read:)`; for a reader, `across: FeelPlaceStep.strayReading` |
| navigation that fights you | After you move, your place stays where you put it: no late restore, re-sent jump or sync landing moves it again. | `feel.placeFights(_:reads:hold:between:read:)` |
| your place survives a turn | After a turn, the first words on screen are within a line of the first words before it, however you scrolled since the last turn. | `feel.placeSurvivesTurns(_:within:line:between:read:)` |
| what you're typing survives a new shape | Open, shut or turn the device in the middle of a word and the app is still running, with your words, and the caret where it was. | `feel.typingSurvives(_:in:typing:appHasKeys:)` |

### Place stability

Proves: the place (by default every static text on screen) reads the same after each step: `.background`, `.rotate`,
`.relaunch` (the default list), or `FeelPlaceStep("reopen") { feel in … }`. It stores and reports only the first 16
hex digits of a SHA-256 of what it read, never the content.

```swift
feel.expect(feel.place(read: { app.otherElements["reader.page"].value as? String ?? "" }))
```

`.relaunch` reuses `app.launchArguments`, so drop any reset arguments before calling it.

### Place kept through stray input, and navigation that fights you

Both read the place after every action and keep only fingerprints (`FeelPlaceTrail`), judged in reads, never seconds.
`read` names the place and nothing else (a location, a page number, the page's words) and returns an empty string while
the place loads; reading every text on screen would count the controls a stray tap shows as a moved place.

`feel.placeHeld(across:read:)` runs actions that must keep the place and fails if any read after one shows another
place, even if it later came back. The default steps are `.strayTap()` (the middle of the window, where a reader shows
or hides its controls; pass `at:` where the middle is a deliberate control), `.edgeSwipe` (the way back's own gesture,
for a screen where it is not a way back) and `.background`. Add `.noInput` to catch a late reply that moves the place
while you are idle, and `.sheetDismissed("Contents", sheet: "contents.title") { app in … }` for a sheet opened and
swiped away (a sheet that never opened or closed could not be checked).

Two more steps are for a reader, and `FeelPlaceStep.strayReading` adds them to the stray ones:

- `.topEdgeTap()` taps the very top of the window, where the status bar is. iOS scrolls a scroll view to its top on
  that tap (`scrollsToTop`), so a reader that scrolls jumps to the start of the chapter. Turn it off on the reading
  view.
- `.swipeAcrossAndBack` swipes left across the middle, then right. On a page that scrolls up and down a sideways swipe
  is stray; on a paged one it turns the page and back. Either way you must end where you started: a reader that
  changes chapter on the first swipe must bring you back to your place, not to the chapter's start or end.

Both lost Ari's place in Gatefold build 39's scroll mode.

`feel.placeFights(_:reads:hold:read:)` runs your own moves. After each one the place must land (the first place two
reads in a row agree on, so a page that shows a place for one read on its way is fine), where you chose when the move
says (`.move(step, landsOn: "Chapter 3")`), and hold for at least `hold` reads. Going back to where you were, even for
one read, is a late restore; moving on after landing is a re-sent or late jump; landing elsewhere than you chose is an
input queued during a jump. Give it enough `reads` to outlast your app's restore or sync, and `between:` to advance an
app on its own clock between reads.

```swift
let place = { app.otherElements["reader.page"].value as? String ?? "" }
let turn = FeelPlaceStep("next page") { feel in feel.app.swipeLeft() }
feel.expect(feel.placeHeld(across: FeelPlaceStep.stray + [.noInput], read: place))
feel.expect(feel.placeFights([turn, turn], read: place))
```

### Your place survives a turn

Proves: through each turn (landscape, portrait, landscape, portrait by default, `FeelPose.turns`), the first words on
screen after it are within a line of the first words before it. Before every turn but the first it runs `between`,
which by default drags the content up half the window, slowly, so the place moves on as a reader's does. The words are
those `read` returns (the app's own report of its visible text, such as `reader.visibleText`), or by default every
text any of which shows in the window, or inside `within`, in reading order, leaving out bars' words. It reads twice
(`FeelTurnPlace.readings(_:in:below:)`): from the top edge, for an app that keeps its place at its scroll view's top
(a SwiftUI scroll view runs under the status bar by default, and shows the bar in portrait only), and from below the
status and navigation bars, for one that keeps its place at the safe area's top (UIKit's adjusted content inset). A
paragraph that began above the edge is still the first thing read. Before and after are lined up by their first four
words, in every pairing of the two readings, and the turn is judged by the closest: a turn's reflow moves the start by a few words and passes; more than a line
(`line` words, by default the first text's words, at most 15) fails, and so does a start found in neither reading.
Since each reading starts at a text's first word, a place lost inside one long paragraph (a chapter laid out as a single
text) is not seen: give such a page `read:`, from the app's own record of its first visible words.
A turn that left the window's shape as it was (a portrait-only app, or a platform with nothing to turn,
where `FeelPose.turns` is the current pose) could not be checked, and so could not a turn after a scroll that moved
nothing on screen. Only a fingerprint of each word goes in the report. It sits under this principle because place's
promise names turns. Place stability's `.rotate` step compares the whole reading exactly; this one is for a page whose
words reflow when it turns.

```swift
feel.expect(feel.placeSurvivesTurns(read: { app.otherElements["reader.page"].value as? String ?? "" }))
```

From Gatefold, 2026-11-27 (ourostack/gatefold#650): in scroll mode, rotating after a scroll landed back at the
previous rotation's place, a screen and a half earlier. The fixture's `turn-place` page saves its place at the first
turn only in its bug build, and runs under the status bar in both (`testYourPlaceSurvivesATurn`).

### What you're typing survives a new shape

Proves: open, shut or turn the device while you type, and the app is still running, the field has your words, and what you
type next lands where the caret was. It goes through every change twice, first with the field as it is and then with words in
it, and the report says which of the three was lost. The first time it types one character before the changes and after each,
and deletes it again, so a field that stops taking typing is caught while it's still empty. Name the field, or put the caret in one first. By default the device
turns on its side and back:

```swift
feel.expect(feel.typingSurvives(in: "search.field"))
```

On an iPhone Duo, in the app's Duo tour, give it the folds:

```swift
let hinge = try OuroDuoHinge()
try hinge.set(.closed)
feel.expect(feel.typingSurvives([
    FeelPlaceStep("opening the Duo") { _ in try? hinge.set(.open) },
    FeelPlaceStep("shutting the Duo") { _ in try? hinge.set(.closed) },
], in: "search.field", appHasKeys: { try? hinge.appHasKeys("com.example.app") }))
```

After a fold, iOS now and then keeps the keys for itself (#460). `appHasKeys` tells that from an app that lost the caret, and
the check then says "could not check". Any other change goes in the same way, as a step of your own; nothing here has tried an
iPad window's new size yet. When the app quits, XCTest adds a failure of its own that the app crashed.

It types digits, which iOS never corrects, and leaves them in the field, so choose one that sends nothing as you type. Arrow
keys put the caret mid-word. They do nothing on an iPhone Duo's simulator, so there the caret is at the end, and a note says
that one put back at the end would not show. A field that hides or rewrites what is typed can't be checked.

From Spoonjoy, 2026-12-28 (#694): opening an iPhone Duo with the caret in Search quit the app. The fixture's `typing` page
quits, empties its field, drops the caret or moves it to the end in its bug build (`testWhatYoureTypingSurvivesANewShape`,
and `testAnAppThatQuitsAsYouTypeIsCaught` for the quit), or stops taking typing
(`testAnEmptyFieldThatStopsTakingTypingIsTheAppsDoing`).
The gallery's Duo job runs it through real folds.
The fixture's page can also lose the first text typed, or quit on it: the report blames iOS only when `appHasKeys` says iOS had
the keys (`testAFirstTextThatNeverShowsSaysWhoHadTheKeys`).

## The content is the canvas

What you read fills its space and stays there: inside the window, still on every axis it doesn't scroll, and never
covered or crowded out by chrome.

| Check | What good feels like | Call |
|---|---|---|
| inside the window | Every control and what you read sits wholly inside the window, in every orientation and after turning the device and back; no header, bar or control covers the text or sits under the status bar. | `feel.insideWindow(poses:also:)`, `feel.uncovered(by:content:within:poses:)`; also on every screen `wayBack` reaches |
| viewport holds still | Nothing pans on an axis it doesn't scroll, and no content is wider or taller than its viewport on an axis that is fixed, in every pose. | `feel.viewportHolds(scrolling:poses:)` |
| chrome floats over content | Glass and overlays float over the content: it runs underneath them, never shrinks or is cropped to make room, and its end can always be brought clear of them. | `feel.chromeFloats(_:over:content:toEnd:poses:)` |
| what you asked for lands in clear view | A jump's target (a search hit, a linked passage, a chosen chapter) lands wholly inside the window and under no chrome. | `feel.landsInClearView(_:chrome:over:within:jump:)` |
| a notice gets out of the way | A banner or notice never stays over what you read: the content makes room for it, or it goes once you act or wait. | `feel.noticeGivesWay(_:content:within:after:then:)` |
| words keep a margin from the sides | Text never runs along the edge of the screen: it keeps at least 16 points from each side, in every orientation. | `feel.wordsKeepMargin(on:minimum:ignoring:poses:)` |
| words are for people | No screen shows what the program calls something: an error reads as what went wrong and what to do, never CancellationError or Error Domain. | `feel.wordsAreForPeople(on:ignoring:)` |
| content keeps clear of the chrome | No words and no control sit under the clock, a Mac window's close button, a rail of tabs or a floating button, on any screen shape; the check finds the chrome itself. | `feel.clearOfChrome(on:ignoring:poses:)` |
| words are whole | No text on screen is cut short with an ellipsis its own words don't have. | `feel.wordsAreWhole(on:ignoring:poses:)` |
| a page opens on whole lines | A page that all but fits above a button that stays put never opens with its last line sliced through its letters. | `feel.opensOnWholeLines(on:)` |
| rows keep one rhythm | From one row's words to the next is the same distance all the way down a list, whether they wrap or not. | `feel.rowsKeepRhythm(prefix:)` |
| what you send shows | Words you just sent or saved are drawn on screen within a second, top to bottom, not only given room. | `feel.sentWordsShow(_:within:)` |
| no loose letters in a bar | Words that scroll behind a floating bar never show in bits between its pieces. | `feel.noLooseLetters(between:)` |
| a list stays filled | A list opens showing its rows and never rests past the last of them, on opening, after a jump and as the keyboard comes and goes. | `feel.listStaysFilled(_:for:during:)` |
| a list reaches both sides | What scrolls under a bar runs as wide as the bar, so the bar's blur never stops partway across. | `feel.listReachesTheSides(_:)` |
| curves meet smoothly | Where a shape the app draws runs into or out of a curve, it carries straight on or turns a corner anyone can see was meant. | `FeelOutline.check(_:named:)` |
| a sheet sits even | A sheet below the clock leaves the same room on both sides of what is in it, on a shut iPhone Duo too. | `feel.sheetSitsEven()` |
| an app says only what it knows | Until something from outside has answered, the screen says it is still finding out, or what was last known and when: never a "no", a "none" or a button that the answer takes back. | `feel.saysOnlyWhatItKnows(when:ignoring:answers:)` |

### Inside the window

Proves: every enabled control's frame lies inside the window frame in portrait, landscape, and portrait again after
the round trip (`FeelPose.roundTrip`). It compares frames and never asks `isHittable`, because the simulator accepts
XCUITest taps past the window's edge where no finger can reach. A control scrolled out of view passes when its scroll
view is inside the window and the control is off only along the way it scrolls. Accessibility does not say which way
that is, so a scroll view counts as a sideways carousel only when it is wider than it is tall, its content runs off
its sides, and it is under 60% of the window's height, or it's shorter than the list it's in and the control is at
least half its height, as a book cover is; any other is a list, which never excuses a control off the side. A
full-screen sideways pager therefore fails with its next page off the side: check it with `poses:` on a screen without
one, or read the finding. When the app stays portrait as the device turns, the report adds a note, marked as
inference, and the check still passes.

```swift
feel.expect(feel.insideWindow())                     // portrait, landscape, portrait again
feel.expect(feel.insideWindow(poses: [.current]))    // just as it is
```

With `also:`, the elements you name (identifiers or labels) must lie inside the window too: what you read, such as a
page's text column, which is no control. Gatefold build 39's text column slid past the side of the open iPhone Duo
while every control stayed inside. A named element not on screen in a pose could not be checked there. Name one
element (a page's frame), not something a pager repeats on every page, whose copies past the side would count as
outside.

```swift
feel.expect(feel.insideWindow(poses: [.current], also: ["reader.page"]))
```

### Covered content

Proves (part of the inside-the-window genre): none of the chrome you name (headers, bars, buttons that float over the
page) covers any of the content, and none sits under the status bar. The content is what you name in `content:`, or,
by default, every static text and image on screen that is not chrome or inside it. Frames that overlap by a point or
less do not count. Content may scroll under the status bar; only chrome must keep clear of it. Content outside the
window is left to `insideWindow`, since a paginated book keeps its next column past the side on purpose. The status
bar is read from the system only when it lies along the top of the app's window or over an iPad's floating one; when it is hidden (a reader with its
controls away) or reported in another orientation's coordinates, the report notes that chrome under it was not
checked, and the rest is still judged. A chrome element not on screen could not be checked, so name only what shows
in the poses you pass. A named piece of content or the `within` element is waited for, and fails as "never became
ready" when it never shows (see [Waiting for content](#waiting-for-content-and-never-became-ready)). `within:` limits the content to
what is inside one element (a reader's page), so a test probe or a toast elsewhere is not counted. Content with no
identifier is named in the report by a fingerprint of its words, never the words.

The default content suits a reader. On a list whose rows scroll under a translucent bar you name as chrome, a row
passing under the bar would count as covered: name the content, or use `within:`.

```swift
feel.expect(feel.uncovered(by: ["reader.runningHead", "reader.close"], within: "reader.page"))
```

From Gatefold build 39: its running head sat over the first line of text on the folded iPhone Duo, and its controls
sat under the status bar on the open one.

### Viewport holds still

Proves: in each pose (portrait, landscape and portrait again by default, as `insideWindow`), no scroll view, web view
or the window pans on an axis it does not scroll, and no content is wider or taller than its viewport on an axis that
is fixed. Two readings judge it:

- **Content past a fixed edge.** Every text, image and control drawn in a viewport (not in a viewport inside it) must
  lie within the viewport's sides when it scrolls only up and down, and within its top and bottom when it scrolls only
  sideways. Content in the window, outside any scroll view, must lie within the window both ways. A line wider than its
  page is a page a finger can pan, or one that is cut off. An image past both sides by about the same amount (within
  4 pt or a tenth) is a centred crop, a cover filled to its frame or a hero that stretches as the page is pulled
  (Spoonjoy's recipe cover, 2026-11-27), so it is left to the drag; an image past one side only is cut off.
- **A drag along a fixed axis.** It drags across each viewport along every axis that it and every viewport around it
  leave fixed: leftward, from three quarters of the way across to under a third, and upward, so the drag is never the
  system's back swipe or a sheet's pull down. It watches up to four of the viewport's texts (and two of the window's,
  since a page that pans as a whole carries its chrome along) every tenth of a second while the finger is down, and
  once it has lifted. Content that moved more than 2 pt along the drag's axis panned, even if it sprang back. A frame
  has moved only as far as both its edges moved the same way, so a text whose words change as the page loads, which
  moves one edge, is not a pan.

A drag never starts in a viewport inside the one it judges (a carousel in a list: there the list scrolls the way the
carousel doesn't, so no axis is fixed), nor on a switch, slider, picker or field. It keeps off a line that starts and
ends on one button while another line is clear, since that presses the button, and a sheet it opens can show the same
words somewhere else (Poopalz's Me, 2026-12-25). A list is never dragged sideways,
and no sideways drag starts or ends on a row: a row slides to show its swipe actions, and a full swipe fires one,
which in a real app may delete something. So a list's sideways hold is judged by its overflow alone, and a list that
is the largest viewport never makes the drags could-not-check. A drag that changed what was on screen (most of what it watched was gone: a page turn, a new
screen) is noted as the app's own gesture and not judged, and ends that pose's drags. A viewport no drag could cross
(too small, or covered by what is inside it) is said in a note; when that is the largest viewport and nothing was
dragged at all, the check could not check.

Accessibility does not say which way a scroll view scrolls. A web view and a list of rows scroll up and down; another
scroll view scrolls sideways when its content runs past its sides and nowhere past its top or bottom, and each piece
past the sides is no wider than the viewport (a carousel's cards, a pager's next page in the tree), and up and down
otherwise: a line wider than its page is never a card. Declare a viewport the guess gets wrong, by
identifier or label in `scrolling:`. Findings on a guessed axis are marked as inference, and the report lists which were guessed. Run
it on a screen at rest, with no sheet up, since a sheet's drag moves it on purpose.

```swift
feel.expect(feel.viewportHolds())                                        // portrait, landscape, portrait again
feel.expect(feel.viewportHolds(scrolling: ["reader.pager": .horizontal], poses: [.current]))
```

From Gatefold, 2026-11-27: the reading page could be dragged sideways, cutting off the text's left edge, while every
check passed (Ari: "being able to mess with viewport is very much something ouro feel should be catching"). The
fixture's `viewport` page scrolls both ways with lines wider than the window in its bug build, and holds a sideways
shelf inside a page that scrolls up and down in both (`testViewportHoldsStill`).

### Chrome floats over content

Proves: in each pose, each piece of chrome you name (a glass pill, a floating bar, a button over the page) floats over
the content's viewport rather than beside it, and once the content is brought to its end, its last line lies wholly
inside the viewport and under none of that chrome.

- **At rest,** each piece of chrome must sit over the viewport: its middle inside the viewport's frame. Chrome whose
  middle is outside it, beside the viewport's edge, has taken that room from the content, and the report says how much.
- **At the end,** the content's last line (the lowest text or image in the viewport) must lie wholly inside the
  viewport and the window, on every side, and under none of the chrome. By default the check swipes up the viewport until that line holds still
  for two swipes, up to 15; pass `toEnd:` to bring it there yourself (a book's last page). Content that kept moving
  could not be checked. A last line still wholly outside the window once the swipes have moved the content and it
  holds still is one no finger can bring on screen, and fails (inference); after `toEnd:`, or swipes that moved
  nothing, it could not be checked.

`over:` names the viewport (a reader's page, a scroll view); by default it is the largest scroll view or web view on
screen. The content is every text and image inside it that is not chrome, or what you name in `content:`. Content with
no identifier is named by a fingerprint of its words, never the words. Chrome not on screen could not be checked, so
name only chrome that shows at rest. The chrome's frame is the one accessibility reports, so give a pill its padding
inside the button's label (`Button { Text(…).padding(…) }`), not outside the button, or the glass drawn around the
words is not seen. The fixture's own pill, padded outside its button, passed its bug build that way ([run 46030232275](https://github.com/ourostack/ouro-ui-apple/actions/runs/46030232275)). Lines in the middle of the page passing under the chrome are how floating works,
and are not judged; only the end must come clear. To do that, give the scroll content a bottom margin the height of the
chrome (`.contentMargins(.bottom, …, for: .scrollContent)`), and put the chrome in an overlay rather than a stack.

```swift
feel.expect(feel.chromeFloats(["reader.restart"], over: "reader.page"))
```

From Gatefold, 2026-11-27: a Liquid Glass "start from the beginning" pill shrank the reading area and hid its last
lines, instead of floating over the text. The fixture has both halves: `float`, whose bug build stacks the pill under
the page (`testChromeFloatsOverContent`), and `float-under`, whose bug build floats it with no room at the end
(`testChromeLeavesTheEndClear`).

### What you asked for lands in clear view

Proves: after a jump, its target (by identifier or label: the search hit, the linked passage, the chosen chapter's
heading) lies wholly inside the window, and inside the viewport named `over:` when given, under none of the chrome you
name and never under the status bar. It runs `jump`, waits up to `within` seconds (5 by default) for the target, then for its frame to hold still for
half a second, and reads the target and the chrome together. Chrome that is not on screen once the jump lands covers
nothing, and the report notes it. A target that never shows could not be checked. Give the hit its own element (a
search highlight with an identifier) so its frame is the hit's, not its paragraph's.

```swift
feel.expect(feel.landsInClearView("reader.searchHit", chrome: ["reader.backToPlace", "reader.toolbar"], over: "reader.page") {
    app.buttons["search.result.0"].tap()
})
```

From Gatefold, 2026-11-27 (ourostack/gatefold#652): a search landed with the hit on the second-to-last line, under the
"Back to where you were" pill. The fixture's `hit` page lands its hit under the pill in its bug build
(`testWhatYouAskedForLandsInClearView`).

### A notice gets out of the way

Proves: a banner, toast or notice shown while you read never stays over the content. It waits for the notice (by
identifier or label), reads it and the content, then runs `then` (a `FeelPlaceStep`, such as a page turn) or, with no
`then`, waits `after` seconds (5 by default), and reads again. It passes when the content made room for the notice (it
covered nothing), or when the notice has gone or moved clear by the second reading; a notice still over the content
then fails. The content is chosen as `uncovered(by:content:within:poses:)` chooses it, with the notice left out. A
notice that never showed could not be checked. A notice that must stay up (a sign-in that needs you) belongs in a
`safeAreaInset`, so the page makes room for it.

```swift
let turn = FeelPlaceStep("a page turn") { $0.app.swipeLeft() }
feel.expect(feel.noticeGivesWay("reader.signInNotice", within: "reader.page", then: turn))
```

From Gatefold, 2026-11-27 (ourostack/gatefold#654): the re-sign-in notice covered the first line of the page, and of
the next page after a turn. The fixture's `notice` page floats it over the first line in its bug build and insets the
page for it in its fixed one (`testANoticeGetsOutOfTheWay`).

### Words keep a margin from the sides

Proves: in each pose, every piece of text on screen is at least 16 points from the window's left and right sides
(`FeelMargins.minimum`; pass `minimum:` for another line). Text in the system's bars, keyboard and menus is left out,
and so is text in a row that scrolls sideways. A window wider than 1024 points is not judged. Name in `ignoring:` what
is meant to reach the side. Accessibility doesn't say where a notch is, so text under one in landscape still passes.

A frame can be wider than its words, so a frame too close to a side is checked against the picture of the screen, as
words are whole reads it: words drawn off the side pass. Where the picture has no words, the frame decides, except in a
web view, where another page's words can have a place on this one; a note counts those. Text under 4 points high, a
value an app leaves on screen for its own tests, is not judged.

```swift
feel.expect(feel.wordsKeepMargin(poses: FeelPose.roundTrip))
```

From a page of Ari's, 2026-12-22 (ourostack/ouro-ui#6922): an article's words ran along the edge of the phone. Ouro
check's `edge-gutter` holds web pages to the same 16. Anyhoo's reader, 2026-12-24, failed on frames alone: its book's
other pages and its tests' hidden values, with every word on screen 22 points or more from the sides. The fixture's `margins` page drops its side padding in its bug
build (`testWordsKeepAMarginFromTheSides`).

### Words are for people

Proves: no text on screen is a value the program meant for itself: an error by its own name (`CancellationError`,
`TypeError: …`), a bridged error's domain and code, an optional printed whole, an object's address, or a placeholder
nothing filled in (`%@`, unless a digit comes right before it). A sentence that names an error passes. A link in a line
of text is read for its address too: `Text("[Privacy](\(url))")` never fills the address in, so a tap does nothing. Feel
doesn't tap the link, so one that is dead for another reason still passes. Run it where the app can fail, such as with
the network off or on a canceled load, and name in `ignoring:` text people wrote themselves.

```swift
feel.expect(feel.wordsAreForPeople())
```

A miss Ari spotted by eye: a screen that said `CancellationError`. Ouro check's `leaked-value` holds web pages to the
same. The fixture's `words` page shows the error's name in its bug build (`testWordsAreForPeople`), and
its `links` page has the link that did nothing on Poopalz's sign-in screen (`testALinkThatGoesNowhereIsNamed`, #525).

### Content keeps clear of the chrome

Proves: in each pose, no words and no control sit under the status area, a rail of tabs or a floating control, and no
bar, row or card ends behind the clock's column or the rail. You name nothing: the check finds the chrome. It reads the
clock and battery's own frames from SpringBoard, wherever the device draws them, the open iPhone Duo's too; the system's
bars, measured by their controls when their frame is too thick to be a bar; and every control outside a scroll view that
sits over one. A control that covers the whole of one page, where the window shows several (an open iPhone Duo, an iPad's
split view), is a layer over that page: the check notes it and judges nothing against it, the clock included. One over the whole window is judged like any other, so name a
button you mean to be there in `ignoring:`.

Content in a scroll view may pass under a bar that runs across the window or across that scroll view (80% of its width
or more, not counting the clock's column), and under nothing else, because beside a rail or a button it doesn't come out
the other side. So each page of an open iPhone Duo can have its own bar (#486), as long as bars leave half the page's
height clear and the page can bring out what its bar hides. No frame says how far a page goes, so on iPhone and iPad the
check pulls the page a little, looks, and puts it back, or fails as "could not check". It pulls nothing while the keyboard
is up, and notes how much a page's own bar hides. A pass says nothing about the page's end, so leave room under the last row
for the bar (`safeAreaInset` or `safeAreaBar`). A page that fits, a pager, a shelf that scrolls sideways and a page
already at its end leave the row where it was, and it fails. Floating
controls side by side (24 pt apart or less), such as a search field and its Close, count as one bar. A row's words can
keep clear of the tabs while its colour runs under them, which no frame shows, so the check also reads one column of the
picture between the chrome and the screen's side: a flat colour that stops and another that starts is marked inference.
With the keyboard up it reads that column only above the keyboard, whose keys would look like rows ending.
A photo or a gradient there passes. A status area that is there but can't be placed is "could not check", which fails;
hidden, it is a note. An iPad app in a floating window is judged against the part of the status area that reaches over
its window, and a window clear of it is a note (#891).

On a Mac the system's own part is the window's close, minimize and zoom buttons. Nothing of the app's sits under them,
in its toolbar or out of it, and a page may scroll under them only behind a toolbar. In a full-screen window, which hides
them, that is a note. From Ouro MD, 2026-10-09: its page scrolled under the buttons and its sidebar button sat on them.
The Mac gallery runs it (`testContentKeepsClearOfTheWindowControls`).

Name in `ignoring:` a control meant to float over what scrolls, such as a reader's glass buttons, and give it to
`chromeFloats` instead.

With the keyboard up, the whole of the Ouro HX text field you are typing in is above it: its box and its error or
description, which the field's accessible frame leaves out. A field of your own is judged the same way once, while it has
the focus, it draws an accessibility element the size of what it paints, identified `ouro.painted.field`. That form can't say that you
scrolled the field away since you typed, so type before you look, or use the next one. If that element
would get in the way of a press, make it one point and give it the value `ouro.painted.field x y width height`, in screen
points. After them it can say where iOS told the app the keyboard starts, which can be above the keys a test can see (`-` when
it doesn't know), then the top and height of the line with the caret and of the box, then where the room it can be shown in
starts (a short scroll view may not come up to the bars), then `scrolled` once the person has scrolled since they typed.
A field too tall for the room is judged by that line and as much under it as fits, and is "could
not check" when it doesn't give one. So is a field that says nothing and ends just above the keyboard in a page that scrolls:
an app's own, or an Ouro HX one in an app started with `activate()`, by a link or by a notification, which `launch()` alone
tells to speak. A field that says nothing and is under the keys in a page that scrolls is "could not check" too, because you may
have scrolled it there. On a page that doesn't scroll it is judged by its frame: covered, it fails, and just above the keys it
passes, as a composer does. A search field or a web page's field just above the keys passes on any page. A floating keyboard
over the field is "could not check": move the keyboard off it. Text of several lines that starts above the keys
and runs on under them is "could not check", because nothing says which line you're on, and so is anything else that has the
keyboard and isn't a field to a test. Name a field in `ignoring:` to leave it out. The fixture's
`covered` page holds the bug (`testTheFieldYouTypeInIsAboveTheKeyboard`, from
[#765](https://github.com/ourostack/ouro-ui-apple/issues/765)).

While a panel that is meant to cover the page is up, name it in `on:`, here and in `wordsAreWhole`. What is on the panel is
judged and the page behind it is not. A panel that isn't on screen is "could not check". Without `on:`, every control on
Anyhoo's text settings counted as floating over the book ([run 51339209438](https://github.com/ourostack/anyhoo/actions/runs/51339209438)).
The fixture's `panel` page holds that case (`testAPanelIsJudgedAndNotThePageBehindIt`).

```swift
feel.expect(feel.clearOfChrome())
feel.expect(feel.clearOfChrome(on: "appearance.panel"))
```

From Poopalz on an iPhone Duo's cover, 2026-12-22 (Ari): the title bar ended behind the clock, rows ran under the tabs
and the + covered a heading. A tour had photographed all of it and passed: nothing asked for this check, and `uncovered`
knew only a status bar along the top. The fixture's `clear` page floats a + over its heading in its bug build
(`testContentKeepsClearOfTheChrome`).

### Words are whole

Proves: in each pose, no text on screen is cut short with an ellipsis its own words don't have. Accessibility always
gives a label in full, so the check reads the picture of the screen (Vision, on the device) and looks for a line ending
in "…" inside the label's frame. Reading a picture is inference, and marked so. Name in `ignoring:` a preview that is
meant to be cut. Text cut with no ellipsis is not caught.
A line half scrolled past the edge of its list is not judged: a sliver of letters can be read as dots.

```swift
feel.expect(feel.wordsAreWhole())
```

From the same report. The fixture's `whole` page holds a long name to one line in its bug build (`testWordsAreWhole`).
When three or more pieces of text are on screen and none can be read off the picture, the check says "could not check": the
app may never have been drawn ([#530](https://github.com/ourostack/ouro-ui-apple/issues/530)).

### Rows keep one rhythm

Proves: from one row's words or picture to the next is the same distance all the way down the list on screen, to within
6 pt or 30% of the usual gap. The picture says where a row's words are, because accessibility gives a SwiftUI text its
padding too. A heading between two rows parts them on purpose. It reads the list's cells; for rows in a
stack, give each an identifier with one `prefix`. Fewer than 4 rows is "could not check".

```swift
feel.expect(feel.rowsKeepRhythm())
```

From a recipe of Spoonjoy's, 2026-10-11 (Ari): rows had a minimum height and no padding, so an ingredient that wrapped sat
close to its neighbours. Ouro check's `uneven-rows` holds web pages to the same. The fixture's `rows` page has that row
in its bug build (`testRowsKeepOneRhythm`).

### What you send shows

Proves: words you just sent or saved are drawn within a second, top to bottom. Accessibility says where they are, and the
picture of the screen says whether anything is drawn there; over 80 pt down a message with nothing drawn fails. Send a
long message: a short one can draw where a long one leaves its room blank.

```swift
app.buttons["Send"].tap()
feel.expect(feel.sentWordsShow("Train is late again"))
```

From Tandem, 2026-11-25: the list made room for a long message and drew nothing in it. The fixture's `sent` page does that
in its bug build (`testWhatYouSendShows`).

### No loose letters in a bar

Proves: nothing sharp enough to be a letter shows in the gaps between a floating bar's pieces, while words are scrolled
behind it. Accessibility says where the pieces are, and the picture of the screen says what shows between them, so that
it is letters is inference. Name the bar's controls and call it with the bar up and still. One of them
missing, no gap to look in, or neighbours more than 40 pt apart is "could not check": 40 pt is our judgement, and pieces
further apart are separate controls. A gap is as tall as the taller piece. Anything sharp a piece draws outside its own frame counts too. Only the gaps are judged: words passing under the bar and out at its ends are how floating
works. Whether a letter falls in a gap depends on where the page has scrolled to, so scroll a little and call it again.

```swift
feel.expect(feel.noLooseLetters(between: ["reader.scrubber", "reader.contents", "reader.search"]))
```

A bar over words that scroll is best as one piece of glass. A bar over a page that keeps its band clear can be in pieces.

From Anyhoo's reader on an open iPhone Duo, 2026-12-27 ([anyhoo#1475](https://github.com/ourostack/anyhoo/issues/1475)):
a stray "d" of the book stood beside the Contents button. The fixture's `bar` page is in two pieces in its bug build
(`testNoLooseLettersInABar`).

### A sheet sits even

Proves: what is in the sheet that is open has the same room on its left and its right, give or take 8 points (our
judgement). `feel.look()` runs it whenever a sheet is open, so a walk that opens a sheet and looks has it already.

```swift
app.buttons["Edit"].tap()
feel.expect(feel.look())
```

A shut iPhone Duo keeps a strip down one side of the screen for the clock, for the whole height, so a sheet that opens far
below the clock still leaves the strip empty. Ouro HX's sheets fill it. A sheet that reaches up beside the clock keeps clear
of it and is not judged, nor is one with no control that runs from side to side, or any sheet on an iPad.

From Poopalz, 2026-12-25 ([#498](https://github.com/ourostack/ouro-ui-apple/issues/498)). The fixture's `sides` page keeps
the strip empty in its bug build (`testASheetSitsEven`).

### A page opens on whole lines

Proves: when a page is a line too long for the room above a button that stays put, that last line is not cut through its
letters as the page opens. `feel.look()` runs it on iOS, so a walk that looks at each page before scrolling has it already.

```swift
app.buttons["Send"].tap()
feel.expect(feel.look())
```

Text cut by an edge is normal while somebody scrolls, and something half seen can say there is more. So it fails a page
only when all of these hold, and passes everything else:

- nobody has scrolled the page (its scroll bar says 0%), and the keyboard is down;
- something that stays put, such as a button, sits below the page's end;
- at most 44 points of the page are left below that edge, too little to be worth a scroll;
- what is cut is text on its own, not a row's or a button's, and no other text shares its line;
- the picture shows letters, not just the tails of g and y, running into the edge and stopping there;
- pulled up, the page shows the whole line and nothing more. Only a page about to fail is pulled. It is put back, or the
  check says it could not be.

It can't judge a page that runs on under a solid bar (`safeAreaInset`), one that hides its scroll bar, one inside another
scroll view, a web page, or a sheet that isn't at its full height. It also passes a last line so large that more than 44
points of it are left. To fix a finding, move the line out of what scrolls, or make room for it.

From Poopalz, 2026-12-27 ([#562](https://github.com/ourostack/ouro-ui-apple/issues/562);
[decision](../decisions/2026-12-27-a-page-opens-on-whole-lines.md)). The fixture's `opens` page slices its last line in its
bug build (`testAPageOpensOnWholeLines`).

### An app says only what it knows

Finds: words and buttons an app shows while it waits for an answer, which the answer takes back. Open a screen with every
answer from outside held back, then let them in:

```swift
// The app's test server holds its answers until it is asked for this.
hold()
app.launch()
app.buttons["Studio"].tap()
feel.record(feel.saysOnlyWhatItKnows(when: "a remembered Mac") {
    release()
    return app.buttons["Control Studio"].waitForExistence(timeout: 20)
})
```

It reads the words and buttons on screen, lets the answers in, touches nothing, reads again, and names each one that went.
Do it on a first launch and on one with what the last launch remembered, for every screen that shows something from outside.

It reports, so use `record`, which never fails the test. Whether a line was a guess is for a person or an agent, from the
pictures it saves before and after. These pass:

- words that start by saying the app is still finding out: loading, connecting, checking; or a sentence, though not a button, that ends in "…".
  Not when they also say "no", as "Connecting isn't allowed" and "No Macs yet…" do;
- words that carry their time: "Last heard from it 5 minutes ago", "Updated 3:14 PM";
- anything the page still reads out afterwards. A lazy list (`List`, `LazyVStack`) leaves out rows far out of view, so a row the
  answers pushed that far is reported: the pictures show it.

It knows the words for waiting and for time in English only. A row is judged by the parts VoiceOver reads, so "Studio, Connecting…" becoming
"Studio, Up" passes, and "Studio, Offline" becoming "Studio, Up" is reported while another Mac is still offline. A count that
went up is reported too: name words like that in `ignoring:`. If the answers changed nothing, a note says to make sure they were
held back.

It compares words, so it can't see a switch that was off and turns on, a dimmed button that wakes up, or a picture's name.
Look for those in the two pictures.

To fix a finding, treat "not known yet" as its own state. Say what was last
known and when, or that it is loading.

From Housesitter, 2026-12-27 ([#666](https://github.com/ourostack/ouro-ui-apple/issues/666)). The fixture's `known` page says
it in its bug build (`testAnAppSaysOnlyWhatItKnows`). On the web, Ouro check's `first-paint-swap` catches a control that
changes in a page's first frames.

### Curves meet smoothly

A shape the app draws itself can bend where two of its lines meet: too much to look smooth, too little to look like a
corner. Poopalz's teardrop did, by 24 degrees, where its sides left its circle (Ari, 2026-12-25: "sorta janky no?").

This check reads the outline, not a picture of it, so it runs in a unit test and needs no simulator. Hand it each `Shape`
the app draws:

```swift
let path = Teardrop().path(in: CGRect(x: 0, y: 0, width: 100, height: 100)).cgPath
let result = FeelOutline.check(path, named: "Teardrop")
#expect(result.passed, "\(result.text)")
```

A joint fails when at least one side of it is curved and it turns between 5 and 50 degrees. Those two numbers are our
judgement. Smooth joints, sharper corners and shapes made only of straight lines pass. It can't see a lump in the
middle of one curve, so look at each shape at full size too ([taste rubric](taste-rubric.md)).

It reads only the shapes a test hands it. `feel-phones.yml` lists the ones nobody handed over in its build job's
summary, and never fails for them. To see the list yourself: `python3 -I scripts/feel-shapes.py <the app's folder>`.

### A chat, with the keyboard up

Run these on every chat, on the smallest screen it ships to (a folded iPhone Duo), with a conversation longer than the
screen. Name the list by its identifier or its VoiceOver label.

```swift
feel.expect(feel.listStaysFilled("Conversation", for: 4))      // as it opens
feel.expect(feel.listReachesTheSides("Conversation"))
app.textFields["Message"].tap()
feel.expect(feel.keyboardHasAWayDown(in: "Conversation"))
app.scrollViews.firstMatch.swipeDown(velocity: .slow)
feel.expect(feel.clearOfChrome())                              // nothing floats over the message you scrolled to
```

"A list stays filled" fails when no row is in view for half a second, or when the list rests with more than a quarter of
its height empty under its last row while there are rows above. A short list with room to spare passes. "A list reaches
both sides" excuses a list with something drawn beside it, such as a column. Both are iOS only.

From Ari's recordings of Housesitter's chat on a folded iPhone Duo, 2026-12-24. The fixture's `chat` page has Ouro HX
1.18's list in its bug build (`testAChatReadsWellWithTheKeyboardUp`).

## Posture changes re-lay out in place

When the device turns, folds or unfolds, the screen lays out as if it had launched that way: nothing lingers from the
old shape, and nothing runs across the fold. That your place survives a turn is place's promise, under "Your place is
yours".

| Check | What good feels like | Call |
|---|---|---|
| content clears the fold | In every fold posture nothing you read runs across the fold, and a device held open like a book shows a page on each side of it. | `feel.clearsTheFold(_:content:within:spread:posture:)`, `feel.clearsTheFold(at:content:within:spread:posture:)` |
| a turn lays out like a fresh launch | A few seconds after the device turns, folds or unfolds, the screen is laid out as a fresh launch in that posture lays it out: nothing lingers, nothing is missing. | `feel.laysOutFresh(after:within:keys:ignoring:reopen:)`, `feel.laysOutFresh(named:within:keys:ignoring:reopen:change:)` |

The screen-level side of a turn, that it never rests on a stretched, squeezed or blended picture on the way, is judged
from screenshots under motion: the screen shows only the before, the after or a veil.

### Content clears the fold

Proves: no text or image you read runs across the fold, and with `spread: true`, a fold that runs top to bottom (a
device held open like a book) has content on each side of it. The fold is the frame of an element your app puts over
its hinge, `ouro.fold` by default: a clear, accessibility-only view at OuroHX's `OuroFoldRegion.frame`. So the check
runs wherever the app knows its fold, from an iPhone Duo driven through Device Hub (OuroHXTesting's `OuroDuoHinge`) to a
fixture or preview that declares one, and needs no folding simulator; or pass the fold's frame with `at:`. With no fold
on screen it could not check. Run it once in each fold posture, naming it in `posture:`. The content is chosen as
`uncovered(by:content:within:poses:)` chooses it, leaving out bars' titles (which sit centred across a fold), and a
named element of `content:` or `within:` that is not on screen could not be checked. Text that reaches under the hinge
fails too, reported as under the fold rather than across it, since a hinge hides what lies under it. A fold that runs
across the screen (tabletop) is judged for crossing only; a spread is for a fold that runs top to bottom.

```swift
// In the app, over the fold: Color.clear.frame(width: region.frame.width, height: region.frame.height)
//     .position(x: region.frame.midX, y: region.frame.midY)
//     .accessibilityElement().accessibilityLabel("Fold").accessibilityIdentifier("ouro.fold")
feel.expect(feel.clearsTheFold(within: "reader.page", spread: true, posture: "half-open like a book"))
```

From Gatefold, 2026-11-27 (ourostack/gatefold#646): an iPhone Duo half-open with its hinge upright, held like a book,
laid the page out as one column straight across the fold. No simulator in CI folds, so this check's proof is its unit
tests and the fixture's `fold` page, which declares a fold down its middle and runs one column across it in its bug
build (`testContentClearsTheFold`); it has not yet run on a Duo.

### A turn lays out like a fresh launch

Proves: `within` seconds (3 by default) after each pose in `after` (landscape, then portrait again, by default), the
elements with an identifier (or those named in `keys`) are where a fresh launch in that pose puts them, with none left
over and none missing. For each pose it turns the device, waits, reads the layout, then terminates the app and launches
it again in the same pose with the same arguments, runs `reopen` to bring it back to the same screen if the launch does
not, waits as long again, and reads the same. Frames within 2 points match. Elements in a scroll view move with its
scroll, so run it on a screen as it opens, or name the page and its chrome in `keys`. Leave out what only a launch shows,
such as a "Back to where you were" pill or a welcome toast, with `ignoring:`. A launch that comes up in another window
size could not be checked, and nor could a turn that left the window's shape as it was (a portrait-only app, or a
platform with nothing to turn). For a change the test drives itself (folding or unfolding a Duo), use
`laysOutFresh(named:change:)`; the fresh launch is in whatever posture the change left.

```swift
feel.expect(feel.laysOutFresh(keys: ["reader.page", "reader.panel", "reader.close"],
                              reopen: { $0.app.buttons["library.book.0"].tap() }))
feel.expect(feel.laysOutFresh(named: "opening flat", keys: ["reader.page", "reader.panel"]) { _ in try? hinge.set(.open) })
```

From Gatefold, 2026-11-27: opening an iPhone Duo flat after holding it like a book kept the tabletop layout, the panel
up and the page cut off mid-line, for 10 s and more (ourostack/gatefold#647); an iPad took 6 to 7 s to land its new
layout after a turn (#649). The fixture's `relayout` page decides its portrait panel once, at launch, in its bug build
(`testATurnLaysOutLikeAFreshLaunch`).

## Motion and chrome never surprise

Nothing moves unbidden: things move once, on purpose, at the display's pace, and the screen only ever shows where it
was or where it is going. No ghost, no jump, no snap, no flicker, no stall.

| Check | What good feels like | Call |
|---|---|---|
| double-draw | Each piece of content is on screen once; nothing shows a ghost copy mid-transition. | `film.doubleDraws(of:)` |
| jump after landing | Once something lands it stays put; nothing nudges it afterwards. | `film.jumps(of:rest:limit:)`; at an open, from pixels, `feel.screenFilm(...).revealHolds(cover:until:)` |
| late or lingering chrome | Bars and controls hand over in one beat: never two states at once, never a blank between them. | `film.chrome(from:to:grace:)` |
| snap with no transition | Things that move travel there; nothing teleports across the screen. | `film.snaps(of:distance:appearing:)` |
| settle time | The screen comes to rest promptly after you act. | `film.settles(_:within:)` |
| flicker | Each thing changes once on its way to where it ends; nothing flips back and forth before it settles. With no input, nothing changes at all. | `film.flickers(of:within:changes:)`; for the whole screen, `feel.screenFilm(...).flickers(within:states:)`; with no input, `feel.stillWhileIdle(for:watch:poses:)` |
| a movement carries on when interrupted | Change your mind halfway and what is moving goes on from where it is: it never jumps, or stops and starts again. | `feel.keepsMoving(_:whenPressing:_:)` |
| hitches (a measure) | Motion runs at the display's pace with no visible stall. | `FeelHitches.analyze(timestamps:refresh:)`, `film.hitches()`, `feel.measureHitches(in:)` |
| the screen shows only the before, the after or a veil | Through a turn or a jump the screen rests only on the old view, the new one or a veil (a blank, or the old view dimmed): never a stretched, squeezed, shrunken or blended picture, a band, or another page. | `feel.beforeAfterOrVeil(_:veils:settle:)`, `film.beforeAfterOrVeil(veils:later:uniform:stable:merge:run:)` |
| the clock stays readable | The clock and battery stand out from what the app paints behind them, at rest and while the page scrolls. | `feel.clockStaysReadable(scrolling:swipes:)` |
| nothing jumps and comes back | While a tap is handled, what you didn't touch stays where it is: nothing makes room for a moment and takes it back. | `feel.nothingJumpsAndComesBack(for:ignoring:during:)`, `film.nothingJumpsAndComesBack(limit:ignoring:tabs:)` |
| one picture moves on to the next | Change what a picture shows and it moves or fades into the next: it never is one thing in this frame and another in the next. | `feel.picturesMoveOn(for:takes:during:)`, `feel.picturesMoveOn()` |

### The clock stays readable

Proves: each part of the status area stands out at 3:1 or more from what is painted behind it, at rest and while a
finger pulls the list past its top, then drags it up and down. While the page moves, one low picture between two
readable ones is iOS fading from one colour to the other; two in a row fail, and so does one at rest. If no picture
could be taken while the page moved, the result is "could not check". In a sheet it only drags up, because a drag down
closes the sheet. Don't call it on a page where the app hides the clock on purpose: with no clock to read, it can't
check. On a shut iPhone Duo iOS draws the battery as a ring around the Wi-Fi symbol and gives it no name, so its top
half is read by its place, as `battery`.

```swift
feel.expect(feel.clockStaysReadable())      // the biggest list on screen; `scrolling:` names another
```

From Ari's recording of Poopalz on a folded iPhone Duo, 2026-12-24: the clock turned black on the app's brown. iOS's
scroll edge effect picks the clock's colour from the rows passing behind, not from what an app paints over them. An app
that paints its own colour there hides the effect with `.scrollEdgeEffectHidden(true, for: .top)`: on a shut Duo
simulator (iOS 27.2) the clock then never changed, and with the effect left on it went black in every run
([probe](https://github.com/ourostack/ouro-ui-apple/actions/runs/51693245331)).

### Nothing jumps and comes back

Proves: through a tap and three seconds after it, no two things that start and end in the same place went up or down
together by 4 points or more in between, and that nothing on its own, at rest and keeping its width, went 20 points or more away in a single frame. The app films each frame it draws, because a picture before and after shows
nothing; one held for over 0.3 s could hide a jump, and one thing found elsewhere after nothing was drawn for over 0.06 s could have glided there, so then it says "could not check". Call it for the tap the app is opened for, on a page that stays open through it, or one that another page slides over, as what is still drawn behind that counts too:

```swift
feel.expect(feel.nothingJumpsAndComesBack { app.buttons["Send"].tap() })
```

The app films itself, so it needs [the recorder](#motion-double-draw-jump-after-landing-chrome-snap-settle), linked or
injected; without it, or on a device, the result says "could not check". It says nothing about a move that stays (a row
put in for good), one thing alone that moves less than that, glides there or goes on by a quarter or more within the next 0.1 s, gets wider or narrower, changes height first or keeps its top or bottom within 20 points, or had moved a little already (the button you pressed), a move only sideways, or a name shown in two places at once.
Nor about a jump that isn't back when the film ends: where a send takes longer than three seconds, pass a longer `for:`,
under 20 s with the tap. Name in `ignoring:` what is meant to move and come back, such as a card that bounces or a field that
rides the keyboard. Name the buttons of a tab bar you drew yourself there too: they stay put when a page is replaced, and the
check knows only the system's tab bar. And name there what moves on a page that something opaque already covered
before the tap: the check can take it for something you can see.

From Poopalz, 2026-12-27: as a poo was sent, "How was the … one?" appeared for a moment and everything under it jumped
([poopalz#285](https://github.com/ourostack/poopalz/pull/285)).

### One picture moves on to the next

Proves: when a picture on the screen becomes another one, something is drawn between the two. The poo in the middle of
Poopalz's wheel was another one from one frame to the next in build 76 (2026-12-29), and every check here passed it: no element moved.

```swift
if let recorder = OuroFeel.injectedRecorderEnvironment { app.launchEnvironment.merge(recorder) { $1 } }
app.launch()
feel.expect(feel.picturesMoveOn())                                   // on a screen with a wheel, a picker or pages: turns them
feel.expect(feel.picturesMoveOn(takes: 3) { app.buttons["Next"].tap() })   // for a tap or a swipe that changes a picture
```

The first asks nothing about the screen. The recorder inside the app turns every wheel, picker and set of pages one step on and one back, as
VoiceOver does, up to six of them, so a custom control needs its `accessibilityAdjustableAction` and an
`accessibilityValue`, which VoiceOver needs too: one already at its end is turned back and on again, but with no value nobody can tell, and it is left a step back. The system's slider is left out, since
what it changes goes with the finger. A slider you drew yourself is turned, and a step of it can read as a cut. With nothing to turn it passes and says so, which tells you nothing about the screen. The second is for a change you start another way, on a page that stays open: a tap that opens another page is let through. Check that the tap did its job too, since anything else that changes on screen can count as the change.

Meanwhile the recorder takes a small picture of the screen for each frame it can. A cut is a solid part of the screen, 80 by 80 points or more,
that held one picture for 0.1 s, held another in the very next picture taken, and kept it. These change at once and pass:

- words, which cover little of the room they take;
- nearly one even colour before or after: a photo arriving where a blank was, a swatch, a page that empties;
- another tab, another page (fewer than half of the places on it still hold something), and most of the screen at once, such as dark mode;
- a thing you pick or unpick, by its Selected trait: a custom card that lights up needs `.isSelected`, which VoiceOver needs too;
- what goes back to how it was within 0.6 s: a press, or a flicker, which has its own check;
- what goes on changing: a picture you press dims at once, then fades into the next;
- the edge of something on its way across, since the frames close by uncover what touches it.

It can't tell a cut from a quick movement when the app drew nothing for over 0.075 s across the change, or 0.12 s just before or after it, or when the film had only just begun, since something could have been halfway through a fade. Nor when the film shows the picture on its way to the new one within 0.3 s before the change, or going on the same way within 0.3 s after it: a busy Mac films one drawing of a fade twice, and then it looks held. Nor when the whole page moved in the film, as when the keyboard was still leaving as it began. It turns things again, three times in all, or
repeats your step as often as `takes` says (once, unless you know it can be done over). Then it notes that it couldn't tell and passes. The note and the measure `too slow to tell` say so. A busy Mac can still make it call a slide a cut, or a fade in which the old picture goes as the new one comes, when one drawing of it is filmed twice ([#1079](https://github.com/ourostack/ouro-ui-apple/issues/1079)). It misses a cut to a darker picture within 0.3 s of a dim, when the new picture is much like the old one in the dark. With Reduce
Motion on everything passes. The first four cuts are saved as two pictures side by side, with the whole film.

It misses a picture smaller than that, one that moves or shimmers all over as it cuts (a slow zoom, falling snow), one that bounces in after the cut,
one replaced by a picture nearly like it,
and two cuts within 0.6 s, as when a finger spins a wheel past several kinds. A picture that changes by itself, such as an animated GIF whose frames each last, counts as a cut: film a step that doesn't include it.

Usual causes: a drawing in a `Canvas` that switches on a state, `.id(…)` or a `switch` with no `.transition`, a change made outside `withAnimation`,
and `imageView.image = …` outside `UIView.transition`.

Prior art: Ouro UI for the web asks a model that reads recordings the same question (`missing-motion` in
[`classes.json`](https://github.com/ourostack/ouro-ui/blob/main/feel/critic/classes.json)); video editors find cuts by how much two frames differ
([PySceneDetect](https://www.scenedetect.com/docs/latest/api/detectors.html), borrowed: comparing neighbours; no code). Both look at whole pictures, where here
only a part of one changes.

### Motion: double-draw, jump after landing, chrome, snap, settle

A film samples the elements you name (identifiers or labels) from accessibility snapshots for a number of seconds;
every motion check reads the same film. The simulator can report a place a spring skipped once more, for one frame, as it
comes to rest: `jumps`, `flickers` and `settles` leave that frame out when the film shows the skip within the second before
and the element still for 0.1 s after.

```swift
let film = feel.film(["cook.cover", "Pancakes", "bar.full", "bar.compact"], for: 4)
feel.expect(film.snaps(of: "cook.cover"))
feel.expect(film.jumps(of: "cook.cover"))                 // > 2 pt after 0.3 s at rest, late frames aside
feel.expect(film.doubleDraws(of: ["Pancakes"]))         // samples at most 0.5 s apart (maxGap:)
feel.expect(film.chrome(from: "bar.full", to: "bar.compact"))
feel.expect(film.settles("cook.cover", within: 1.0))
```

**What a film can and cannot see.** XCUITest waits for the app to go idle after every tap, so a film started by a tap
(`film(_:for:every:during:)`) sees what happens after the transition (late jumps, lingering chrome, ghost copies that stay),
not the frames inside it. To film a transition itself, run it on the app's own clock
(below), so the test decides when each frame happens. Timing it from launch is fragile: under load, launching took
longer than the delay and the film began after the motion. A check
that sees no motion says "could not check"; it never passes. Nor does a double-draw check whose samples were ever
further apart than `maxGap` (0.5 s by default) and saw no copy: a copy shown for less than the gap could be missed.

**A film on the app's own clock.** A film timed by the runner's clock gets thinner as the machine gets busier: on
hosted CI runners samples came over a second apart, and a motion due late (a jump 2 s after landing) fell past the
film's end. When the app's motion can run on a clock the test controls, film it with
`film(_:steps:tick:clock:advance:stall:during:)`: the app moves its timeline one `tick` each time `advance` runs (for
example `FeelClock.darwinNotification("my.app.tick")`, which the app observes with
`CFNotificationCenterGetDarwinNotifyCenter`) and shows its tick count in the element keyed `clock`. The film samples
once per tick, after the app shows the new count, and stamps each sample with the app's time, so a slow machine films
the same frames as a fast one. If the app stops answering for `stall` seconds (30 by default), the film ends there
(`FeelFilm.stalledAt`) and every motion check on it says it could not be checked. Its reports say they were timed by
the app's own clock (`FeelFilm.timedBy`), not the runner's. The fixture's motion page works this way (`FixtureClock`).

```swift
let film = feel.film(["motion.card", "bar.full", "bar.compact"], steps: 35, tick: 0.1, clock: "motion.clock",
                     advance: FeelClock.darwinNotification("bot.ouro.feel.fixture.tick")) { play.tap() }
```

**A film recorded inside the app.** Even on the app's clock, a film taken from the test cannot see a push, a sheet
or any system transition: XCUITest's wait for an idle app holds the test, not the app, and those transitions run on
Core Animation's media clock, which no test can step. So the app films itself. Link the `OuroFeelRecorder` product
into the app (a debug or test configuration is enough) and call `OuroFeelRecorder.installIfRequested()` once at
launch; it does nothing unless the test launched the app with `OuroFeel.recorderEnvironment`. Then:

```swift
app.launchEnvironment.merge(OuroFeel.recorderEnvironment) { $1 }
app.launch()
let film = feel.recordedFilm(["recipe.title"]) { app.buttons["Tomato Toast"].tap() }
feel.expect(film.snaps(of: "recipe.title", appearing: true))
feel.expect(film.settles("recipe.title", within: 0.8))
```

The test posts a Darwin notification; the app starts a `CADisplayLink` and, every frame it draws, writes down where
each named element is drawn: its accessibility frame carried from where its view is laid out to where the view's
presentation layer draws it (a push, sheet or zoom moves and scales the layer, not the view), and left out while a
layer above it is hidden or transparent. A key that shows twice in a frame (the same title on both pages of a push)
is sampled once, from the frontmost, unless the test asks for every copy
(`recordedFilm(keys, copies: true)`, ouro-ui-apple 0.3.5 or later in both the test and the app; an older recorder
films one copy, and a pass on it proves nothing). Then `doubleDraws` counts copies on every frame the app draws,
stamped by its display clock rather than wall-clock snapshots; a frame the app drops is still a gap, and a gap
longer than `maxGap` still cannot be judged. Copies that overlap by half or more read as one drawing, so a keyed
container that only partly covers its keyed view reads as a second copy: key one of them. The test taps and posts stop; the app ends the film once everything it watches has held still for half a
second, since a tap can return to the test while its transition is still moving. Each sample is stamped with the display link's own time, and the report says
so. In the fixture, a push filmed this way held 67 frames about 0.019 s apart with the title in 21
places (three runs), and a push with animations turned off showed the title in one place: the snap check caught it
([fixture](../../Examples/OuroFeelFixture/UITests/FeelCatchesTests.swift), `testAPushFilmedInTheApp`).

**Without linking it into the app.** Xcode links a package product into every configuration of an app, Release
included, so a linked recorder ships inert in the App Store build. To keep it out, link the
`OuroFeelRecorderInjectable` product into the UI test target instead, drop the app's call, and launch with
`OuroFeel.injectedRecorderEnvironment`. That loads the recorder into the app with `DYLD_INSERT_LIBRARIES`, on the
simulator only, and it installs itself once the app runs (if the app still calls `installIfRequested()`, only the
first recorder installs). It is nil off the simulator or when the test bundle carries no such library;
merge it in only when it is there, or the films stall and every check on them says it could not be checked:

```swift
if let recorder = OuroFeel.injectedRecorderEnvironment {
    app.launchEnvironment.merge(recorder) { $1 }
}
```

**A movement carries on when interrupted.** With the recorder in, name what moves, what to press while it is on its way, and what sets it off:

```swift
feel.expect(feel.keepsMoving("drawer", whenPressing: "drawer.close") { app.buttons["drawer.open"].tap() })
```

The recorder presses the control itself as soon as the movement is under way, so a slow test runner can't press too late. The check fails when a frame moves the thing further than its speed that way explains (it allows half as far again, over one more frame, and 8 pt), and when it goes on the same way but nearly stops first. A film in which the app froze or nothing could be interrupted is taken again, up to five times, and then says it could not be checked. It follows the layer that draws the element, so it sees SwiftUI's offsets and transitions too.

Call it for each movement a person can change their mind about: a drawer, a panel, a keyboard, a page that slides in. It doesn't see a finger catching something mid-flight, and it judges only the place, not the speed, of a movement that turns back, because a spring sheds its speed within three frames. It misses a jump split evenly over two frames, and a quick movement that snaps ahead to where it was already going, or shows it for one frame, can pass. So can one frame back where it was when it was interrupted, which a busy simulator draws by itself, and one frame up to 16 pt back as it comes to rest, which the simulator reports without showing it. Something drawn in one place for longer than 0.075 s, in five frames or more and none of them late, has stopped, so going on again, or snapping somewhere else, fails. A stop seen in fewer frames, as on a slow simulator, can pass. A snap drawn by a late frame, or something that disappears the moment it is interrupted, reads as could not be checked: look at it yourself, because that can be a real snap. The fixture's `interruption` page has the bugs. Usual causes: a change made without an animation while another is running, `removeAllAnimations()` before a new one, and two halves of one change of which only one is animated.

Prior art: borrowed from [Smooth](https://github.com/fursonek/smooth)'s `interrupting_does_not_jump` test (the rule; no code), and beside Ouro UI for the web's `motionInterruption`, which measures a finger catching a drag as it settles.

What it cannot do:

- **It runs on the simulator only.** The test and the app share a folder under the test runner's temporary
  directory, which a simulator app can reach and an app on a device cannot. On a device, `recordedFilm` waits
  `timeout` seconds and returns a stalled film, so every check on it says it could not be checked; it never passes.
- **Frames the app does not draw are not in the film.** While the app's main thread is busy (laying out a new page,
  for example) the display link does not fire, so the film has a long frame. A page that arrives in full across a
  frame shorter than `maxGap` (0.15 s by default) is a snap; a longer one cannot be judged and the check says so.
- **`recordedFilm` sees UIKit-level motion, and SwiftUI's only through the accessibility frame.** Pushes, sheets, zooms and
  `UIView` animations move layers the recorder reads. An `.offset`, `.scaleEffect` or `.opacity` that SwiftUI
  applies inside its hosting view shows only as far as SwiftUI moves the element's accessibility frame, so put the
  identifier on the view that moves.
- **Walking the accessibility tree costs time each frame.** Name only the elements you judge; a long recording of
  many elements can slow the app it films. A film stops at 20 s and is then marked stalled, so no check passes on
  what came after.

What the samples show mid-transition (seen on the iOS 27.2 simulator): SwiftUI stretches an animating element's
accessibility frame from where it is drawn to where it is going, so a sample at another size than the element's resting
size is an in-between position. A snap is a big move between two samples at the resting size with the element still on
both sides. Sometimes a snapshot waits instead, and the move shows up inside one long gap in otherwise quick samples
(at least three times the usual gap). A transition and a snap with heavy layout both cause that, so the snap check
fails saying the move was not seen. When samples are usually more than 0.15 s apart (from watching too many elements,
or a busy machine) the snap and settle checks fail and say so. No motion check passes on an element it never saw.

Each snapshot holds the app's main thread while it answers, so a film samples every 0.05 s by default (`every:`);
in one run with back-to-back sampling a 0.8 s ease measured 1.84 s (we infer the sampling slowed it). Settle times are
timed on the test runner's clock and can run long under load, so leave margin in the limit. Settle fails when the
element was never seen moving (a film started by a tap begins after the motion is over) or was still moving when the
film ended. `jumps` counts moves after the first one, so start the film before the transition. To see every
frame of a transition, record it inside the app (above).

### Flicker

Proves: each named element changes once on its way to where it ends. It fails when an element blinks (shown, hidden,
shown, or the reverse, with the middle run at most `within` samples), when its words are taken back (A, B, A) or change
more than `changes` times within `within` samples, or when it leaves a resting place by more than `distance` points (seen
in at least one sample) and rests there again within `within` samples. A spring that overshoots never rests on its way,
so it is no flicker. Everything is counted in samples, never seconds, so `within`'s span in time follows the film's
clock: the default 30 is half a second recorded in the app and 3 s on a 0.1 s app tick (lower it for a film with a
short toast). The words are the accessibility label, not the value, and a page that shows "Loading" between two pages
changes twice. It could not be checked when an element was still changing in the film's last `hold` samples, or when
nothing flickered but samples were once more than `maxGap` (0.15 s) apart, so film it in the app (`recordedFilm`) or on
the app's own clock.

```swift
let film = feel.recordedFilm(["reader.location"]) { app.swipeLeft() }
feel.expect(film.flickers(of: ["reader.location"]))
```

**The whole screen, from pixels.** Content no element names (a web view's page, a canvas) can still flicker: the
screen shows A, then B, then A again where no label ever changes. `feel.screenFilm(steps:tick:clock:advance:)` takes
one screenshot per tick of the app's own clock, shrinks each to a 160-pixel grayscale thumbnail, and blanks the status
bar, the clock's label and any rect in `ignoring` (a slip the app means to show and take away). `flickers(within:states:)`
cuts the film into rests (at least 2 samples, each under 0.6 mean absolute difference from the rest's first), labels
each by its settled picture (rests under 1.5 apart share a label), and fails when:

- a label comes back after another within `within` samples (default 90, counted in ticks; the element check's 30 counts
  frames);
- the screen flashes away from a rest and back in samples too short to rest (one tick is plain to see), or reaches the
  next rest for a moment, goes back, then on again;
- the action rests in more than `states` different states (default 2, which covers a toggle; a contents jump that shows
  a veil, then the page, declares 3).

Frames between two different rests are otherwise not judged: a slide or scroll of real content is as far from both rests
as they are from each other, so pages spun through on the way to a new page are not caught here; judge such a page's
place with the element check. It cannot be checked when the clock stalled, when a sample came more than twice the usual gap after the last (a skipped
tick could hide a flash), when the pictures differ in size, or when the screen was still changing at the end. Only motion
that follows the app's clock is filmed deterministically: a web view's CSS or WebKit's own fades run on wall time, so
film those from a recording. The screenshot follows the accessibility tree's tick and can lag it by a frame on a slow
runner, so give each state a few ticks.

```swift
let film = feel.screenFilm(steps: 12, tick: 0.1, clock: "reader.clock",
                           advance: FeelClock.darwinNotification("app.tick")) { app.swipeLeft() }
feel.expect(film.flickers())
```

**Seeing what was judged.** Record a screen film's result with `feel.record(result, name:, screenFilm: film)`. When it
fails, a contact sheet is saved beside the report, as an attachment and in `OURO_FEEL_REPORT_DIR`: every sample in
order, a white strip under each sample that is part of a rest and a black one under each on its way or flashing
(`film.contactSheet()`), with the film's JSON.

### Still while idle

Proves (part of the flicker genre): with no input for a few seconds (`for:`, 3 by default), no enabled control and
nothing named in `watch:` (chrome that is no control, such as a running head) appears, goes or moves by more than half
a point, and the status bar neither shows nor hides. It looks at the screen as often as accessibility snapshots allow,
so a loop of a few changes a second fails within the first few looks. Call it once the screen has landed. A status bar
the system does not report is noted, and the controls are still watched. It judges only what the app draws in its
window: an element past the window's edge (a web view's content further down, a pager's next page) may come and go,
and what is inside a status bar (the system's, or one in the app's own tree) is skipped, since the bar is judged only
by whether it shows. A control with no identifier and no label is named by its kind, such as "a link with no name",
and a control that appears or goes is reported with where it was. Accessibility can lose a control that is still drawn,
so when something comes or goes once and stays that way, its place in a picture from the start is compared with one from
the end; if they look the same, it is a note and not a failure, and `feel-phones.yml` shows it as a warning, since VoiceOver may
have lost the control too.

```swift
feel.expect(feel.stillWhileIdle(for: 3, watch: ["reader.runningHead"]))
```

From Gatefold's reader on the open iPhone Duo (2026-11-15): with no touch, its close button and the status bar took
turns several times a second, and the controls jumped between two places. Showing or hiding the status bar changes the
safe area, which moved the chrome, which flipped the status bar again.

### The first page shown after an open holds

`film.revealHolds(cover:until:)` is jump after landing at an open, judged from the same screen film as whole-screen
flicker. `cover` is a picture of the cover (a launch screen, a placeholder, a picture of the page) taken while it is
surely up, with `feel.screenPicture(clock:)`: the judge never guesses which rest is the cover, since a film that started
after the cover had gone would take the wrong first page for it and pass the very jump this is for. The first thing the
screen rests on after the cover must be what it rests on up to sample `until` (the next scripted mark, not itself
included; the film's end by default): another rest after it, the cover coming back, or a flash away and back fails. It
catches a wrong first page even when the app's own report of the place is right, as on Gatefold build 20's relaunch,
which showed another page for about 10 s and then jumped to his. Counted in samples. It cannot be checked when no rest
looks like the cover (start the film while it is up), when nothing but the cover rests, or when the screen is still
changing at `until`. Only what follows the app's clock is filmed deterministically; a relaunch's wall-time wait needs a
clock the app keeps through it.

```swift
let cover = feel.screenPicture(clock: "reader.clock")!
let film = feel.screenFilm(steps: 40, tick: 0.1, clock: "reader.clock",
                           advance: FeelClock.darwinNotification("app.tick")) { app.buttons["Open"].tap() }
feel.expect(film.revealHolds(cover: cover))
```

### A screen film for an app with no clock of its own

An app that runs on the system's animations (UIKit transitions, a web view, a reader engine such as Readium) has no
clock a test can step, so it can't use the films above without a test-only seam in its own code.
`feel.screenFilm(reads:atLeast:settle:during:)` films it as it plays instead: one screenshot per XCUITest read, as fast
as they come, shrunk and blanked as the clock film's are (the status band and `ignoring`). It reads for at least
`atLeast` seconds after the action, then stops once the last `settle` reads look the same, or after `reads` reads. Set
`atLeast` past the slowest step you expect, so a page that rests a moment before it jumps is filmed when it jumps.
`flickers(within:states:)` and `revealHolds(cover:until:)` judge it in reads. The film is marked `byReads`: an uneven gap
between reads is how screenshots go, so it is not a reason the film can't be checked, and `timedBy` says how many reads
covered how long. A flash shorter than one read is not seen, so this is weaker than a film on the app's clock: use the
clock where you have one. Take the cover with `feel.screenPicture()`. The fixture's `reveal-reads` page is the same open
as `reveal`, run on wall time (`testRevealHoldsByReads`).

```swift
let cover = feel.screenPicture()!
let film = feel.screenFilm(atLeast: 4) { app.buttons["Open"].tap() }
feel.expect(film.revealHolds(cover: cover))
```

Or let the film shoot its own cover. With `cover: true`, either screen film first takes a picture of the screen as it
is, before the action, with the film's own size and blanking, and keeps it in `film.cover`. `film.revealHolds()` then
judges against it. A cover taken separately with other settings can only make the judge say "could not check", so
this way the two always compare. Start the film while the cover is up.

```swift
let film = feel.screenFilm(cover: true, atLeast: 4) { app.buttons["Open"].tap() }
feel.expect(film.revealHolds())
```

### The screen shows only the before, the after or a veil

`feel.beforeAfterOrVeil(film)` judges a screen film shot with `cover: true` around a turn or a jump: every state the
screen rests on must be the before (the cover), the after, or a veil. The after is the rest the film ends on, which must
reach its last sample and match a later picture, which `feel.beforeAfterOrVeil` shoots `settle` seconds (1.5 by
default) after the film, so a wrong picture that outlasts the film is not taken for the after; with a film judged on
its own, pass `later:` to `film.beforeAfterOrVeil`. A veil is a picture at least 98% one shade (a blank; the film's
black status band is left out), the before dimmed or washed evenly (a scrim, or a light veil, over the old page while
the next loads), or one that looks like a picture you pass in `veils:`. A skeleton, a spinner over a blank or a blurred
material is none of those on its own, so pass a picture of it (`feel.screenPicture()` while it shows) in `veils:`.
Anything else it rests on fails: a stretched, squeezed or shrunken page, two layouts blended, a band, or another page.
Rests are the same as the other screen-film checks' (`run` samples each under `stable` apart), so frames on their way
between two rests, a turn's animation or a cross-fade, are not judged; a wrong state too short to rest for `run`
samples is not seen, which on a film by reads means one shorter than two screenshots. Pictures are compared only with
pictures of their own size, since a turn changes the screen's shape, and the contact sheet of a failing film gives each
sample a cell as big as the largest. It cannot be checked without a cover, when the film stalled or skipped, when the
screen was still changing at its end, or when the later picture differs from its end. The later picture is blanked
where the film's samples were (`FeelScreenFilm.blanked`: its status band, its `ignoring:` and the clock's places on a
film by the app's clock), so a ticking clock is not read as a change.

```swift
let film = feel.screenFilm(cover: true, atLeast: 4) { XCUIDevice.shared.orientation = .landscapeLeft }
feel.expect(feel.beforeAfterOrVeil(film))  // before turning back, so the later picture is of the landscape after
let jump = feel.screenFilm(cover: true, atLeast: 4) { app.buttons["search.result.0"].tap() }
feel.expect(feel.beforeAfterOrVeil(jump, veils: [skeletonPicture]))
```

From Gatefold, 2026-11-27: an iPad turn showed the portrait page stretched to landscape for about 2.5 s, then a tiny
layout, then two layouts at once (ourostack/gatefold#649); turning the open Duo showed clipped columns, a grey band and
the next chapter over the page (#648). A search jump that drew two pages at once, then a page that was neither, before
the target (#653) breaks the same promise, but its wrong states lasted about 0.2 s each, under two screenshots, so this
check does not catch it yet: that needs a film at the display's pace. The fixture has both cases this does catch:
`landing`, whose bug build holds another page for 1.5 s on the way to the target and whose fixed build shows a plain
veil first (`testTheScreenShowsOnlyTheBeforeTheAfterOrAVeilAtAJump`), and `turn-film`, whose bug build draws the page
squeezed for 3 s after a turn (`testTheScreenShowsOnlyTheBeforeTheAfterOrAVeilThroughATurn`).

### Hitches

`FeelHitches.analyze(timestamps:refresh:)` turns display-link timestamps (from a probe in your app, such as the HX
gallery's `FrameProbe`) into a hitch ratio: under 5 ms/s is good, over 10 is critical (WWDC20, "Eliminate animation
hitches with XCTest"). `feel.measureHitches(in: self) { … }` wraps `XCTHitchMetric` (iOS 26 and later); its figures go
to the result bundle. On the simulator these numbers are a proxy that depends on the Mac; gate on a device.

A film the app made on its own display (`FeelRecording`, one sample per frame) carries its own timestamps:
`film.hitches()` reads them, at the film's own pace unless you pass `refresh:`, and names the longest stall in one
finding ("the app stalled 0.567 s at 1.133 s, 33 refreshes late (limit 2)"). Use it beside the motion checks, which
judge how something moved and so can pass while the app froze around it. A film not made by the in-app recorder is not
one sample per frame, so it could not be checked.

## Cold starts

```sh
scripts/ouro-feel-cold.sh --project App.xcodeproj --scheme App --test AppUITests/FeelTests/testTheWayBack --runs 5
# AppUITests/FeelTests/testTheWayBack on iPhone 17 Pro (com.apple.CoreSimulator.SimRuntime.iOS-27-2), simulator: cold 5 of 5 passed
```

It builds once, then runs the test on a fresh simulator each time and deletes each one. `--warm` uses one simulator:
run 1 is cold and the rest are reported apart as warm. `--udid` erases and reuses a simulator you own. Every report
from those runs says `cold start (fresh simulator)` or `warm start`; a run the script did not start says the start is
not labelled and should be treated as warm. Never pass `-retry-tests-on-failure`: a retry hides the failure Feel
exists to find.

## The shared report

Core's [Ouro Feel spec](https://github.com/ourostack/ouro-ui-core/blob/main/standard/feel/feel.md) names scenarios, measures and launch marks once for every platform, so the same thing run on the web and on Apple can be read side by side. `FeelScenario` holds its ids, `FeelMessage.conversation(seed:count:first:)` makes the words the web driver's pages have, and `feel.report` writes `feel-report.json` in the spec's shape to `OURO_FEEL_REPORT_DIR`. It holds counts and timings, never what was on the page.

**A cold launch.** Mark the stages in the app, with `OuroFeelRecorder` linked:

```swift
Shell().feelMark(.firstFrame).feelMark(.firstLayout)
RecipeRow(recipe).feelMark(.firstRow)                       // on the first row a person can read
FeelLaunch.mark(FeelMark(rawValue: "spoonjoy.signedIn"))    // your own, reported among the marks
```

Then time it, on a simulator (`.feelMark` is for iPhone and iPad apps):

```swift
let runs = (0..<3).map { _ in OuroFeel.launchRun(app) }
let entry = OuroFeel(app).report(.launchCold, runs: runs, limits: ["launchToFirstRowMs": 1500])
XCTAssertTrue(entry.pass, entry.text)
```

Times start at the kernel's record of the process's start. `launchToRowMs` starts when the test asked for the app. A time is judged on the median of at least 3 runs, and a count or a distance on every run. With no `limits` a launch only reports: the spec sets none. A run waits for `firstRow` and then until a second passes with no new mark. It reads none after that, so name any you make later (`launchRun(app, waitingFor: [.authReturn])`). When a mark never comes, or time runs out before that quiet second, the entry in the file says `settled: false`, and its `settleFailures` says for each such run whether marks were missing, and which, or its time ran out (`timeout`). Each mark is also a signpost in Instruments, in your app's subsystem and the category `feel`.

**Older messages above a reader.** Film the list and every row, those that arrive too, then judge the row being read:

```swift
let film = feel.recordedFilm(["chat.list"] + ids) { app.buttons["Load older"].tap() }
let entry = feel.report(.historyPrepend, component: "message-list", runs: [film.readersPlace(in: "chat.list", rows: Set(ids))])
```

`history-prepend` and `launch-cold` run today, in the fixture's `SharedScenarioTests`. The other ids are named for apps to report under. A measure the spec names and Apple can't take (`longestFrameMs`, `forcedLayouts`, `firstRowMs`) is in the report with why.

## Reading a report

```
FAIL the way back: 3 of 4 reachable screens have a way back and a gesture back
  - launch › nav.settings: no gesture back (a swipe moved the screen, then it settled back where it was)
  measured: good=3, screens=4
  on simulator (iPhone 17 Pro, iOS 27.2), cold start (fresh simulator); timed by the test runner's wall clock, sampling accessibility snapshots
```

Every report names where it ran (simulator or device), how it started, and which clock timed it; a finding marked
`(inference)` goes beyond what was measured. A finding marked `(not checked)` is something the check could not judge
(the element was never on screen, samples were too far apart, the app was busy through a move, a swipe back moved
nothing even when sent slower): the check fails, its
summary starts "could not check:", and it is never counted as a bug (`result.detections` holds only the bugs). Fix the
test or rerun; do not report it as jank found. The one exception to look at first is a gesture back that moved nothing:
the gesture may be off on that screen (see the way back). Say the same when you quote it.

### Waiting for content, and "never became ready"

A check that measures what you read waits for it first, so it never scores an empty page. Each waits on its own read of
the screen, the same read it then scores, before each pose, and all the poses of one call share one timeout:

- Covered content (`uncovered(by:within:)`) waits for a text or image with words inside the window, inside `within:`
  when given, or for the content elements you named.
- Viewport holds still waits for anything its walk reads on screen: texts, images or enabled controls. Chrome floats
  over content waits for the content's viewport to be on screen, with content in the window.
- Still while idle waits for something to sample, and the look that finds it is the watch's first.

- The place checks (`place(across:)`, `placeHeld`, `placeFights`) wait for `read` to return something.

The checks not listed here, such as inside the window and the screen film, don't wait yet. Give the app's own signal too, and
every check above waits for it as well:

```swift
var feel = OuroFeel(app)
feel.ready = { ($0.descendants(matching: .any)["reader.pageReady"].firstMatch.value as? String) == "1" }
feel.readyTimeout = 120   // the default: generous, since a loaded runner can be very slow
```

Query the signal with `descendants(matching: .any)`: a SwiftUI `Text` used as a signal is not an `otherElements` match.
It polls the screen on a signal, never a fixed sleep, so content already there costs one look. Content that never
comes within `readyTimeout` fails the check with a summary that starts "never became ready:". It says whether no content
came (and why, when the walk can tell: the snapshot failed, or the element named in `within:` was not on screen or held
nothing in the window) or the app never signalled, and how long it waited. The finding is marked `(never ready)`: it is
not a bug found (`result.detections` leaves it out), and it is not a "could not check" either, because the screen itself
never got there. Look at the app's launch or the runner's load before the check. A call that times one look, such as
`stillWhileIdle(for: 0.001, every: 0)`, still takes one look when the screen is there; once `ready` is set, that time
also includes one read of the signal.

Gatefold's reader met this in [gatefold run 46076998864](https://github.com/ourostack/gatefold/actions/runs/46076998864)
(attempt 1, job duo-feel-closed). `testClosedPaged` started at 23:24:14 and its first Feel line came at 23:25:34, after
the reader's own ready probe had passed (`settled()` fails the test otherwise). One look took 0.8 s, and at 23:25:46
covered content failed. The log withholds the check's own text, so that it found no text in `reader.page` is
unverified here (it was reported to us as "no content was on screen"), and that the page's words were not yet in the
snapshot is inference.
Only iOS is proved on the fixture. On a Mac, `viewportHolds` and `chromeFloats` are proved on one app, Ouro MD: its
current build passes both, a page wider than its window fails the first, and an older release whose toolbar took room
from the page fails the second. They scroll there instead of dragging, because a drag selects text. The other checks are
unverified on macOS.

## Proof

`Examples/OuroFeelFixture` has a page for each check with a known bug behind `-bug 1`. Its UI tests
(`FeelCatchesTests`) prove each check fails on the bug and passes without it; CI runs them on `main`,
unless the same inputs passed there or on a branch in the last 24 hours (the required "Ouro Feel catches every genre's bug").
