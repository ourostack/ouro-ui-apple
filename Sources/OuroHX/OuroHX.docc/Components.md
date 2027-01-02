# Components

Button, Badge, Card, Item, TextField, SegmentedControl, Checkbox, Separator, DescriptionList, Avatar, Skeleton, Spinner, Progress, PageHeader, EmptyState, Banner, SyncStatus, Sheet and Toast: the same components as Ouro HX for web (and ImmersiveControls, Apple's first), drawn in SwiftUI and at
their best with no options: buttons that answer on touch-down, Liquid Glass toasts and sheet controls on iOS
26, and springs you can interrupt everywhere.

## Overview

A small settings screen with a main action, an empty state and a confirmation toast:

```swift
import OuroHX
import SwiftUI

@main
struct NotesApp: App {
    var body: some Scene {
        WindowGroup {
            SettingsScreen()
                .ouroToaster()       // once, at the root: shows toasts sent from anywhere below
                .ouroTheme(.pearl)   // outermost, so the toasts are themed too
        }
    }
}

struct SettingsScreen: View {
    @Environment(\.ouroToast) private var toast
    @State private var devices: [String] = []

    var body: some View {
        VStack(spacing: 16) {
            if devices.isEmpty {
                OuroEmptyState("No devices yet", systemImage: "iphone", description: "Sign in on another device to sync.")
            }
            OuroButton("Save settings", systemImage: "checkmark", fullWidth: true) {
                toast("Settings saved", tone: .success)
            }
        }
        .padding()
    }
}
```

| Web | Apple | What it is |
|---|---|---|
| `Button` | ``OuroButton``, ``OuroButtonStyle`` (`.buttonStyle(.ouro())`) | Any action. Tones, variants (`solid`, `soft`, `outline`, `plain`, `glass`), sizes and a `pill` shape. `role: .destructive` draws the destructive tone. `.ouroAction(light:dark:)` paints solid primary buttons in the app's own main-action colours, web's `--ouro-action`. |
| `Badge` | ``OuroBadge`` | A short label or a count beside something else. Tones and variants (`solid`, `soft`, `outline`); secondary solid by default, as on web. It is words, not a control: a chip someone presses is an ``OuroButton`` at size `.sm`. |
| `Card` | ``OuroCard`` | A surface that groups one thing: a title (a heading for VoiceOver), a description, an action beside them, a body and a footer. `outline` (the theme's card colour with an edge) or `plain`; `md` or `sm` padding. The action goes under the title at the accessibility sizes. No media slot yet. |
| `Item`, `ItemGroup` | ``OuroItem``, ``OuroItemGroup`` | A row: a title, a description, leading media (an icon tile or a picture at `sm`, `md` or `lg`) and trailing actions. A row with `onPress` is one button, at least 44 points tall; a tap anywhere on the row presses it, except on its actions, which stay their own (a badge there lets the tap through; give other words or pictures there `.allowsHitTesting(false)` to do the same). The row fills under a pointer and while it is held. At the accessibility sizes the actions go under the words and a picture above them. A group names its rows with a label (a heading) and divides them (`divided`), frames them (`outline`) or neither (`plain`). |
| `Avatar` | ``OuroAvatar`` | A person's or a thing's picture (`url` or `image`), or their initials on a colour that is theirs: the same hue web picks for the same name (`colorful`), or `brand` or `neutral`. Sizes `xs` to `xxxl` (24 to 112 points; web's `2xl` and `3xl` are `xxl` and `xxxl`); `circle`, `square` or `agent`; a presence dot with its own glyph. VoiceOver reads the name, then the presence; `alt: ""` when the name is beside it. |
| `Separator` | ``OuroSeparator`` | A line between groups: horizontal or vertical, a word in its middle (`label: "or"`), an accent `tone`. Silent to VoiceOver; a label is read as text. |
| `DescriptionList` | ``OuroDescriptionList`` | Pairs of a term and its details. Stacked below 448 points of its own width (`stackBelow: .md` is 512) and at the accessibility sizes; side by side above, terms in a `min(40%, 224)` column. Each pair is heard as one. |
| `TextField` | ``OuroTextField`` | A labelled field for a line of text. Its label stays above it and names it (`hideLabel` keeps the name and hides the words); a description, an error that says what is wrong, `required`; `type` (`text`, `email`, `password`, `tel`, `url`, `search`) sets the keyboard and autofill, and `password` adds a show button; `clearable`; `outline` or `plain`; `md` (44 points) or `lg` (56). A date or time is SwiftUI's `DatePicker`. |
| `OtpField` | ``OuroOtpField`` | A one-time code from a text or an email: one field of large, spaced digits (web draws a slot for each), with the number pad and iOS's offer of the code. It keeps digits only, so a pasted "123 456" works; `length` (6); `onValueComplete` when the last digit lands; the label, description, error and `required` of a text field. |
| `SegmentedControl` | ``OuroSegmentedControl`` | Two to five equal segments with a thumb that slides to the pressed one, for switching how a view shows its content. 44 points to touch; stacks at the accessibility sizes; a selection haptic. |
| `Checkbox` | ``OuroCheckbox`` | A box and what checking it means, with `description`, `error`, `required` and `indeterminate` (a dash, "Mixed"). The whole row is a 44-point target; the box fills, then the tick draws, or fades under Reduce Motion. ``OuroCheckboxMark`` is the box alone, for a row an app lays out itself. |
| `Field` | ``OuroField`` | A label above that stays, a description, your control and an error under it, for a control that is not a text field (a stepper, a `DatePicker`). VoiceOver names the control by the label (with required), then reads its error and description as its hint. |
| `Switch` | ``OuroSwitch`` | A setting that takes effect at once, its label to the right, with `description`, `error`, `required` and `hideLabel`. A 52 by 32 track to touch (40 by 24 with a pointer) in a 44-point row; the thumb springs across and stretches while pressed; a light tap to feel. VoiceOver hears the label, "On" or "Off", as a toggle. |
| `Select` | ``OuroSelect`` | A labelled list of ``OuroSelectOption``s that opens as the system's menu from a box drawn like ``OuroTextField``'s, with a `placeholder` for no choice yet, `description`, `error` and `required`. VoiceOver hears the label, the choice (or "No selection") and the hint. |
| `Tabs` | ``OuroTabs`` | Tabs that switch the panel beneath in place, a line sliding to the selected one, 44 points to touch, arrows, Home and End on a keyboard (skipping disabled tabs). VoiceOver finds a tab bar of selectable tabs that say their place ("Tab 2 of 3"). |
| `Ring` | ``OuroRing`` | **A preview.** Things round a centre, turned until one clicks into place at the top, by core's [Turn](https://github.com/ourostack/ouro-ui-core/blob/main/standard/hx/turn.md) rule: drag it, flick it, or tap a thing. An option can show a `mark`, such as a letter or an emoji, for its name. An app with a wheel of its own look draws each thing itself and sets the `diameter`; `hideLabel` leaves the label to VoiceOver. A selection tick for each thing that passes the top, no coast under Reduce Motion, the arrow keys, Home and End. The middle turns nothing. VoiceOver hears one adjustable control, with its label and the chosen thing or "No selection". |
| `ReactionRing` | ``OuroReactionRing`` | **A preview.** A round button that opens a ring of ``OuroReactionRingItem``s beside it, over the page, with the app's own art in the middle. The button becomes the close button. More than ten reactions, or a window too small for the disc, wrap on a panel that scrolls. Pressing one tells the app once and shuts the ring; Escape or a press outside only shuts it. Focus goes to the person's own reaction, stays inside, and comes back to the button. |
| `Sidebar` | ``OuroSidebar`` | The column of links down the side of an app, in sections, the current page marked with a fill and a bar at the start edge (distinct from hover and press), badges read after the label ("Inbox, 12"), one level of nested items, and a collapse to a rail of icons. 44 points to touch; VoiceOver hears "Current page". |
| `ConversationList` | ``OuroConversationList`` | Conversations to choose from: avatar, title, time and a line of the latest message, an unread dot and bold title, a draft, sections that open and close, the open row marked. Up, Down, Home and End move between rows. VoiceOver hears "Ana Lind, unread, 9:41 AM, Lunch?". |
| `Message` | ``OuroMessage`` | One message: the person's own at the end in the primary colour, a reply at the start on the page with its avatar, a centred system note. `streaming` pulses three dots (a still ellipsis under Reduce Motion); `.pending` shows a clock once a send takes a second, `.failed` says "Not sent" with Retry, Edit and Delete, `.unconfirmed` says it may not have been sent, with no Retry; text and edges land on whole pixels; mirrors in right-to-left. |
| `MessageList` | ``OuroMessageList`` | A labelled, scrolling conversation that opens at the newest message, follows new text while the reader is at the end, and otherwise shows "Jump to latest" in a row of its own under the messages. Scrolling puts the keyboard away, and opening it keeps the end in view. Sending shows your own message when `sent` has its ID. `announcement` is read once, politely. |
| `Composer` | ``OuroComposer`` | A message box that grows from one line, in one frame with one focus ring inside it. Return sends, Shift+Return starts a line (or Command+Return sends); Send becomes Stop while a reply is written; `sendDisabledReason` says why sending is off; slots for actions and attachments. On iPhone and iPad, "Hide keyboard" shows while you type. |
| `ReactionBar` | ``OuroReactionBar`` | Reaction pills with counts, the person's own tinted and selected, quick reactions and "Add reaction". A toggle to VoiceOver ("Like, 3"), a selection tick and "Added Like" announced; read-only without `onReact`. |
| `Markdown` | ``OuroMarkdown`` | An agent's reply written in Markdown: headings, lists, quotes, tables, code with Copy, bold, italic, strikethrough and links to web and mail addresses only. HTML shows as text and images as links. Web's `streaming` and `onLinkClick` have no counterpart: use SwiftUI's `openURL` for links. |
| `Table` | ``OuroTable`` | A caption, column headers and rows that scroll sideways in their own region. A sortable header sorts ascending then reverses, and says "Sorted ascending" to VoiceOver; numbers sort as numbers; `striped`, `dense`, `hideCaption`. |
| `Dialog` | ``OuroDialog`` | A panel with a title, description, content and actions, presented with `.ouroDialog` over a scrim: Escape, VoiceOver's escape and an outside press close it, and `onClose` hears which. It is modal to VoiceOver, and on a Mac Tab stays inside it, focus goes back to what had it when the dialog opened, and its title and description are announced. `hideTitle` hides the title from view and still names the dialog. Fades and grows over `slow`; only fades under Reduce Motion. |
| `ConfirmDialog` | ``OuroConfirmDialog`` | A question that names its action, with Cancel focused first, presented with `.ouroConfirmDialog`. An outside press does not close it; `onConfirm` may be async, showing progress, closing on success and staying open on failure; a destructive `tone` warns with a haptic. |
| `Skeleton` | ``OuroSkeleton`` | The outline of what is loading, in its place: `rect`, `text` (lines, the last shorter), `circle`, `row` (an ``OuroItem``'s height) or `card`. Holds still for a second, then breathes; still under Reduce Motion. VoiceOver hears one "Loading". |
| `Spinner` | ``OuroSpinner`` | The system's activity indicator at web's sizes (16, 20, 32 points), named by what it waits for. |
| `Progress` | ``OuroProgress`` | How far along some work is: a label, a value from `min` to `max` (`nil` while unknown, which slides, or pulses under Reduce Motion), `showValue`, a tone. VoiceOver hears the label and the percentage. |
| `Page` | ``OuroPage`` | A whole page: a bar with its title, and what it holds, which scrolls. `fill` colours the bar, with black or white words, whichever reads better. `inset` gives margins and gaps; `edge` lets rows run from side to side. With `onRefresh`, a pull, Command-R, the action VoiceOver offers, and a button where there is a pointer ask once until it has returned. Rows that come in above leave what someone reads where it is. It brings the bar and the scrolling, so give it no `NavigationStack` or `ScrollView` of your own. |
| `PageHeader` | ``OuroPageHeader`` | The top of a page or a section: its title (a heading, level 1 or 2), an `eyebrow` above it, a `description` under it, more under that (badges, a byline), the page's actions beside it where they fit and under it where they don't, a picture above, and an optional `divider`. `md` or `lg`. |
| `Empty` | ``OuroEmptyState`` | What a list or page shows when it has nothing in it. |
| `Alert` | ``OuroBanner`` | An inline message in the page. On Apple an "alert" is SwiftUI's modal `.alert`, so it is a banner here. |
| `SyncStatus` | ``OuroSyncStatus`` | One line that says where changes are: saved, saving, offline or not saved, each with its symbol, and Retry on a problem. Spoken only when a problem starts and when it clears; keeps its longest state's size. |
| `Sheet` | `.ouroSheet(isPresented:title:…)` | A panel from the bottom edge with a title, a body, an actions row and a close button. |
| `toast`, `Toaster` | `@Environment(\.ouroToast)`, `.ouroToaster()`, ``OuroToast`` | A short message that VoiceOver reads once and that dismisses itself. |
| `ImmersiveControls` | `.ouroImmersiveControls(isPresented:top:bottom:)` | A top and a bottom bar of controls over a page, photo, video or map that fills the screen, standing in the bands the status bar and the home indicator already take, beside any camera housing. The content never moves, scales or reflows for them. Apple only for now. |

`OuroEmpty` and `OuroAlert` are not types: they are unavailable names whose compiler error names the Apple one.

### What every component promises

These are the claims in ouro-ui-core's [`standard/hx/components.md`](https://github.com/ourostack/ouro-ui-core/blob/main/standard/hx/components.md), vendored here as `OuroHXTesting`'s `components.claims.json`, and `name.well-formed`, which core added after the claim set vendored here. `Tests/OuroHXTests/ClaimCoverageTests.swift` fails when a claim has no test here.

- **44-point targets** on a touch screen (`target.touch`): every size of ``OuroButton``, and every close, dismiss
  and action control. With a pointer, buttons step down to desktop density (28, 32 and 40 points).
- **No motion under Reduce Motion** (`motion.reduced`): no press scale, banners and toasts crossfade instead of
  unfolding or sliding, and a sheet appears without sliding up. A toast still follows a finger dragging it. See
  ``OuroAppearance``.
- **VoiceOver names and traits** (`name.spoken`): titles are labels and headings, icons are decorative and hidden,
  close buttons are named ("Close", "Dismiss"; pass your own words to translate them).
- **Well-formed names** (`name.well-formed`): each component checks every name VoiceOver speaks for it, its pictures and its options where it is built, with core's rule (``OuroAccessibleName``). A name is there, is one line, holds a letter or a number, holds no machine id, and includes the words the control shows. A debug build stops on a bad name and says whose it is, what is wrong and how to fix it; a release build checks nothing. A button that shows only a symbol can't be built without its name: `OuroButton(name: "Close") { close() } label: { Image(systemName: "xmark") }`.
- **Large text wraps** (`text.reflows`): no label, title or message has a line limit; at the accessibility sizes an
  empty state's action spans the width and a toast's action moves under its words.
- **Contrast** (`contrast.text`): every label reads at 5:1 on what is behind it in all six themes, light and dark,
  and 7:1 under Increase Contrast. That is a margin over WCAG's 4.5, because Xcode's audit measures antialiased
  pixels. A glass button's label is measured against the page's background; over a photo, check it yourself. The
  palettes (``OuroButtonPalette``, ``OuroBannerPalette``, ``OuroToastPalette``,
  ``OuroEmptyStatePalette``, ``OuroSheetPalette``) raise a theme colour only where it falls short.
- **Announcements by urgency** (`announce.urgency`): destructive banners and toasts and warning banners interrupt
  VoiceOver; the others, warning toasts included, wait. See ``OuroTone/announcementPriority(for:)``.
- **A toast with an action waits** (`toast.action-stays`): it stays until dismissed unless you give it a duration.
  Any toast's countdown waits while VoiceOver, Switch Control or a pointer is on it, and starts over when they leave.
  Up to three toasts show at once, one at the accessibility text sizes, so a stack never hides the screen. Toasts
  show on an open `.ouroSheet`, in room it leaves for them so they cover nothing in it, and one sent with the id of a toast already showing replaces it as a new
  showing: VoiceOver hears it and its countdown starts over.
- **A banner speaks once** when it arrives, and again only when its words change, not each time it scrolls back
  into view.
- **A close control** (`dismiss.reachable`) on every sheet, dismissible banner and toast.

### In your own screen

What the components don't do for you, and how to match them:

- **Your own text.** The components raise their text to 5:1 on whatever is behind it; a theme pair such as
  `mutedForeground` on `card` is not promised to reach that. Pass your own secondary text through
  ``OuroColor/readable(_:on:contrast:)`` with the environment's `colorSchemeContrast`.
- **Names from data.** A component checks a name that comes from people's data too, such as a chat's title or a person's name, so a debug build stops on one that holds no words ("", "🎉"). Give such a name a fallback before it reaches the component: `OuroAccessibleName.problems(title).isEmpty ? title : "Untitled chat"`. Check a control of your own where you build it, with the words it shows: `OuroAccessibleName.check(name, visible: title, as: "RecipeRow's name")`.
- **Choosing a theme.** Six, each light and dark: `.pearl`, white with Apple's blue, the neutral default; `.cookbook`,
  warm paper and toasted brown, for food and home; `.brass`, cream and deep leather brown; `.chart`, parchment and
  navy, for maps, data and planning; `.coral`, warm sand and coral red, dark on deep green; `.abyss`, pale aqua and
  deep teal. The gallery shows each.
- **Rows and switches.** There is no row or toggle component yet. Use SwiftUI's `Toggle`, `Form` or `List` with the
  colours from `\.ouroColors`, and give each row at least `\.ouroTouchTarget` points of height. Give a toggle its
  plain title, `Toggle("Metric units", isOn:)`: a `Label` with an icon as a toggle's title is read by Xcode's audit
  as text that clips at large sizes, though it wraps.
- **A screen that is the whole app.** `.ouroToaster()` and `.ouroTheme(_:)` can go on the screen itself instead of in
  `@main`, but `@Environment(\.ouroToast)` only reaches views inside the toaster: a toast sent from the same view's
  body is dropped, with a fault in the log. Put the content in a child view and send from there. A toaster inside
  another one takes over for the views inside it.
- **A page you push.** Make it in ``OuroPushedPage``, with its modifiers inside. A page pushed by `navigationDestination`
  that has an `@Environment` itself could freeze for as long as SwiftUI's own background work was held up: on iOS 27.2
  with `\.ouroToast`, `\.dismiss` or `\.dynamicTypeSize`, and on iOS 26.5 with the app's model (`AppModel.self`), in
  [6 of 6 opens](https://github.com/ourostack/poopalz/actions/runs/52250500009).
  ``OuroKeptState`` and `@ScaledMetric`, which read the environment inside, did the same, and making the page `Equatable`
  didn't help. ``OuroPushedPage`` reads nothing from the environment, so the page inside it can read what it likes.
  It stops the rebuilding, not every stall: with that background work held up on iOS 26.5, Poopalz's push of one line of
  text under its own top bar still [stalled for about 20 seconds](https://github.com/ourostack/poopalz/actions/runs/52286485657), and why isn't known yet.

  ```swift
  .navigationDestination(isPresented: $inSettings) {
      OuroPushedPage { SettingsPage().navigationTitle("Settings") }
  }
  ```
- **A sheet with a field.** At the accessibility sizes the whole sheet scrolls, title and actions too; while the
  keyboard is up, the field being typed in stays in view wherever it sits, and the actions under it when they fit,
  never cut by the keyboard's edge. In a note taller than the sheet, the line being typed stays in view. Once someone
  scrolls, the sheet stays where they put it, until they type in a note again. Below those sizes the title and
  actions stay put above the keyboard and the body scrolls between them. The gallery checks this for a fitted
  sheet and for one at the `.large` detent. Use `TextField(_:text:prompt:axis: .vertical)` so long
  words wrap instead of running out of the field.
- **Disabled buttons** all look the same: a muted chip with an outline and a label that still reads at the target,
  not web's half opacity, which Xcode's audit fails. SwiftUI tells VoiceOver they are dimmed. A `loading` button is
  disabled too but keeps its tone: it is busy, not unavailable.
- **Plain buttons** are only words, on the page's margin. The shade of a press and the disabled chip reach 8 points
  past them on each side and move nothing, so leave that much beside one and 20 between two. With `fullWidth` that
  room is inside.
- **Auditing.** In a UI test, `OuroHXTesting`'s `ouroAccessibilityAudit()` runs Xcode's audit and excuses only the
  "Text clipped" it reports inside a sheet that iOS draws at 96% (``OuroSheetMetrics/drawnScale``), a sheet below
  full height on iOS 26 and later, which it recognises by its close button being drawn small. That leaves real
  clipping there unchecked, so audit the sheet once more at full height: present it with `detents: [.large]` from a
  launch argument your app reads.

### How they move and look

Everything moves on springs (``OuroMotion``), never fixed durations, so a change mid-way turns around from where it
is instead of jumping. The defaults are the designed version; options are for the exceptions.

- **Buttons** are squircles at the theme's control radius, as web's are (18 points in Pearl; Cookbook's 9999 makes a
  squircle capsule, since the corner never exceeds half the height), 50 points tall at the medium size (34 drawn small, 56 large, each with at least a 44-point
  target). `shape: .pill` makes a capsule in any theme. When a label wraps onto several lines, its corners stop
  where they would cut into the words: 26 points on a plain button, 35 small, 44 medium and 49 large (44 on a pill). Outlines
  are drawn in their tone at 50%, secondary's in the page's foreground at 25% (two points of the full tone under
  Increase Contrast), and an icon sits on the label's first line. A plain button's words sit on the layout margin,
  its target still 44 points. A press answers on touch-down: it shrinks to 97% and springs back on a critically damped
  spring that lands where web's 160 ms ease out does, never overshooting, and its shade fades in over 150 ms as web's. A plain tap plays no haptic; pass `haptic:` for a moment that earns one.
- **An empty state** is open, like the system's `ContentUnavailableView`: a 60-point one-tone symbol (44
  inline, at most 80 at large text sizes) that bounces once as the state cascades in, line by line, 40 ms apart, semibold in the theme's secondary
  colour, so the title carries the state and an action the colour; a bold title and a line of description in a 340-point column. `variant: .outline` draws a dashed
  edge, for a drop zone. `media:` puts the app's own picture (a mascot, an illustration) where the symbol goes, as
  web's `EmptyMedia` does: drawn at the size it gives itself, 16 points above the title, hidden from VoiceOver, rising
  in first with no bounce.
- **A banner** is a soft tint with a fine edge in its tone (two points of the full tone under Increase Contrast),
  16-point corners; its words
  are the page's own colours and the tone is in the wash and the icon. Give it
  `isPresented:` rather than an `if` around it: changed inside `withOuroAnimation(.layout, …)` it folds away at its
  top edge as the page closes up, its words gone by 60% of the way, and unfolds again, turning around smoothly if changed mid-way. A stack's spacing
  still leaves a gap where a folded banner was.
- **A sheet** is the system sheet on the theme's surface (its raised popover colour in dark), with a solid 44-point
  close disc and a Title 2 title, a hairline rim in dark, and a grabber only when it has several heights to drag between.
- **Toasts** are 56-point glass capsules over the theme's surface, edged with a hairline and casting one soft shadow, at the top centre, at most 420 points wide, that drop in on a
  bouncy spring that visibly overshoots and lift away without one, shrinking to 96%. The icon grows with the words. Swipe one up to dismiss it; dragged down, it gives a little and comes back. Up to three stack,
  the older ones shaded a step deeper and tucked 12 and 22 points behind the newest with only a hairline edge and no shadow of their own, their words
  fading in 0.1 s as they tuck, so two sets of words never share a place. A tucking toast keeps its own size until the newest is measured,
  then takes that size on the arrival's spring, and older toasts fade out as the stack empties. Each keeps its own glass edge. A tap fans them out, and VoiceOver and Switch Control see them
  fanned out from the start; the region's "Show all" action fans them out for Voice Control and Full Keyboard
  Access. The glass sits over the theme's opaque surface, so the page never reads through, and the words take the
  system's vibrant label styles; under Increase Contrast or Reduce Transparency, and before iOS 26, the toast is solid
  with an edge, in the theme's colours. An action is tinted words after a hairline, not a button in the capsule. A toast's icon bounces as it lands; give
  one its own with `systemImage:`.

The measurements, and the apps they were studied from, are in decision 15 of `docs/decisions/2026-11-04-hx-components.md`.
Radii elsewhere come from the theme (``OuroTheme/radius(_:)``).

### Where they came from

- ``OuroButton``'s `glass` variant and `pill` shape: Spoonjoy's `KitchenTableActionButtonStyle` (capsules on
  interactive Liquid Glass, labels that wrap at accessibility sizes) and Gatefold's glass buttons (`.glassProminent`,
  `glassEffect(.regular.interactive())`).
- ``OuroEmptyState``: Spoonjoy's `KitchenTableEmptyTile` (a heading title, a hidden icon, a full-width action at the
  accessibility sizes) and Gatefold's `EmptyShelf` (centred, one action).
- ``OuroBadge``: web's `Badge`, and the chips Spoonjoy (`CookTimerChip`, `RecipeStepDurationCue`) and Gatefold (`FontChip`, `AccountBadge`) draw by hand. `OuroA2UI`'s catalog `Badge` draws with it.
- ``OuroCard``: web's `Card`, and the surfaces Spoonjoy (`KitchenTablePage`, `CookingNowPlate`, `ImportStatusPanel`), Gatefold (`HighlightCard`) and Ouro MD (`GlassSurface`) draw by hand. `OuroA2UI`'s catalog `Card` draws with it.
- ``OuroAvatar``: web's `Avatar` (its sizes, shapes, presence glyphs and hue hash), and the avatars and thumbnails Spoonjoy draws by hand (`ChefAvatar`, `ProfileAvatar`, `RecipeInitialTile` and five more).
- ``OuroTextField``: web's `TextField`, and the fields Spoonjoy (`EditorField`, `SignInFieldStyle`, `SearchFieldChrome` and three more), Gatefold (`PasswordField`) and Ouro MD (`FindBar`) draw by hand. The password's show button and the 3:1 edge come from Gatefold's `PasswordField` and web's `TextField`.
- ``OuroSkeleton``, ``OuroSpinner`` and ``OuroProgress``: web's `Skeleton`, `Spinner` and `Progress`, and the loading states and bars Spoonjoy (`KitchenTableLoadingStateView`, `ArrivingFromLoading`, `CookingNowProgressRule`, `JourneyStillProgressViewStyle`), Gatefold (`OpeningPlaceholder`) and Ouro MD (`UpdateProgressView`) draw by hand.
- ``OuroPage``: web's `Page`.
- ``OuroPageHeader``: web's `PageHeader`, and the headers Spoonjoy draws by hand (`KitchenMasthead`, `KitchenSectionHeader`, `KitchenTableHeader`, `KitchenEyebrowTracking` and three more).
- ``OuroItem``: web's `Item`, and the rows Spoonjoy (`RecipeIndexRow`, `ShoppingReceiptRow`, `SettingsRowLabel` and nine more) and Gatefold (`SettingRow`, `PressedRow`, `StillRow` and two more) draw by hand.
- ``OuroSeparator`` and ``OuroDescriptionList``: web's `Separator` and `DescriptionList`, Spoonjoy's `RecipeIndexRowSeparator` and `NotificationDiagnosticsDisclosure`, and the private views `OuroA2UI` drew A2UI's `Separator` and `DescriptionList` with; it draws them with these now.
- ``OuroSegmentedControl`` and ``OuroCheckbox``: web's `SegmentedControl` and `Checkbox`, and the pickers and ticks the apps draw by hand.
- ``OuroBanner``: Spoonjoy's `HeldChangeBanner` (a titled message with its way out) and web's `Alert`.
- ``OuroSyncStatus``: web's `SyncStatus`, and Gatefold's `SyncStatusLine`, Spoonjoy's `OfflineStatusView` and Ouro MD's `DocumentStatusBar`.
- The sheet and the toast follow web's `Sheet` and `Toaster`; neither app had a toast.
- `.ouroImmersiveControls`: Gatefold's reader controls (build 53, where showing them stepped the page back and laid
  paper over half its words), laid out the way Apple Books lays its reader's controls in iOS 27.2 (Close top leading,
  Bookmark top trailing, the rest along the foot), and the way Photos and Safari lay theirs over content that holds still.

## Topics

### Button

- ``OuroButton``
- ``OuroButtonStyle``
- ``OuroButtonVariant``
- ``OuroButtonSize``
- ``OuroButtonShape``
- ``OuroButtonPalette``
- ``OuroButtonMetrics``
- ``OuroColor/readable(_:on:contrast:)``

### Badge

- ``OuroBadge``
- ``OuroBadgeVariant``
- ``OuroBadgePalette``
- ``OuroBadgeMetrics``

### Card

- ``OuroCard``
- ``OuroCardVariant``
- ``OuroCardSize``
- ``OuroCardPalette``
- ``OuroCardMetrics``

### Item

- ``OuroItem``
- ``OuroItemGroup``
- ``OuroItemVariant``
- ``OuroItemSize``
- ``OuroItemMediaSize``
- ``OuroItemGroupVariant``
- ``OuroItemPalette``
- ``OuroItemMetrics``

### Avatar

- ``OuroAvatar``
- ``OuroAvatarSize``
- ``OuroAvatarShape``
- ``OuroAvatarColor``
- ``OuroAvatarPresence``
- ``OuroAvatarPalette``
- ``OuroAvatarMetrics``

### Display

- ``OuroSeparator``
- ``OuroSeparatorOrientation``
- ``OuroSeparatorPalette``
- ``OuroDescriptionList``
- ``OuroDescriptionItem``
- ``OuroDescriptionListBreakpoint``
- ``OuroDescriptionListPalette``
- ``OuroDisplayMetrics``

### Text field

- ``OuroTextField``
- ``OuroTextFieldType``
- ``OuroTextFieldVariant``
- ``OuroTextFieldSize``
- ``OuroTextFieldPalette``
- ``OuroTextFieldMetrics``
- ``OuroTextContentType``

### Choices

- ``OuroSegmentedControl``
- ``OuroSegment``
- ``OuroSegmentedControlPalette``
- ``OuroCheckbox``
- ``OuroCheckboxMark``
- ``OuroCheckboxPressStyle``
- ``OuroCheckboxPalette``
- ``OuroChoiceMetrics``
- ``OuroField``
- ``OuroFieldMetrics``
- ``OuroSwitch``
- ``OuroSwitchPalette``
- ``OuroSwitchMetrics``
- ``OuroSelect``
- ``OuroSelectOption``
- ``OuroSelectMetrics``
- ``OuroRing``
- ``OuroRingOption``
- ``OuroRingPalette``
- ``OuroRingMetrics``

### Tabs and dialogs

- ``OuroTabs``
- ``OuroTab``
- ``OuroTabsPalette``
- ``OuroTabsMetrics``
- ``OuroDialog``
- ``OuroDialogCloseReason``
- ``OuroConfirmDialog``
- ``OuroDialogMetrics``

### Chat, navigation and data

- ``OuroSidebar``
- ``OuroSidebarItem``
- ``OuroSidebarSection``
- ``OuroSidebarPalette``
- ``OuroSidebarMetrics``
- ``OuroConversationList``
- ``OuroConversation``
- ``OuroConversationSection``
- ``OuroConversationDensity``
- ``OuroConversationListPalette``
- ``OuroConversationListMetrics``
- ``OuroMessage``
- ``OuroMessageRole``
- ``OuroMessageLabels``
- ``OuroMessageList``
- ``OuroMessagePalette``
- ``OuroMessageMetrics``
- ``OuroComposer``
- ``OuroComposerSendKey``
- ``OuroComposerReturnAction``
- ``OuroComposerPalette``
- ``OuroComposerMetrics``
- ``OuroReactionBar``
- ``OuroReaction``
- ``OuroReactionBarPalette``
- ``OuroReactionBarMetrics``
- ``OuroReactionRing``
- ``OuroReactionRingItem``
- ``OuroReactionRingMetrics``
- ``OuroMarkdown``
- ``OuroMarkdownPalette``
- ``OuroTable``
- ``OuroTableColumn``
- ``OuroTableSort``
- ``OuroTableAlignment``
- ``OuroSortDirection``
- ``OuroTablePalette``
- ``OuroTableMetrics``

### Loading

- ``OuroSkeleton``
- ``OuroSkeletonShape``
- ``OuroSpinner``
- ``OuroSpinnerSize``
- ``OuroProgress``
- ``OuroLoadingPalette``
- ``OuroLoadingMetrics``

### Sync status

- ``OuroSyncStatus``
- ``OuroSyncState``
- ``OuroSyncStatusLabels``
- ``OuroSyncStatusPalette``
- ``OuroSyncStatusMetrics``

### Pushed page

- ``OuroPushedPage``

### Page

- ``OuroPage``
- ``OuroPageLayout``
- ``OuroPagePalette``
- ``OuroPageMetrics``

### Page header

- ``OuroPageHeader``
- ``OuroPageHeaderSize``
- ``OuroPageHeaderPalette``
- ``OuroPageHeaderMetrics``

### Empty state

- ``OuroEmptyState``
- ``OuroEmptyStateAlignment``
- ``OuroEmptyStateVariant``
- ``OuroEmptyStatePalette``

### Banner

- ``OuroBanner``
- ``OuroIcon``
- ``OuroBannerPalette``
- ``OuroBannerMetrics``

### Sheet

- ``SwiftUICore/View/ouroSheet(isPresented:title:description:hideTitle:detents:closeLabel:onDismiss:content:footer:)``
- ``OuroSheetPalette``
- ``OuroSheetMetrics``

### Toast

- ``OuroToast``
- ``OuroToaster``
- ``OuroToastAction``
- ``OuroToastDuration``
- ``OuroToastQueue``
- ``OuroToastPalette``
- ``OuroToastMetrics``

### Immersive controls

- ``SwiftUICore/View/ouroImmersiveControls(isPresented:safeArea:occlusions:top:bottom:)``
- ``OuroImmersiveControlsPlacement``
- ``OuroImmersiveControlsMetrics``

### Shared

- ``OuroTone``
- ``OuroToneComponent``
- ``OuroAnnouncementPriority``
- ``OuroAppearance``
- ``OuroInput``
- ``OuroAccessibleName``
