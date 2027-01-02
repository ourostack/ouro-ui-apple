<!-- ourostack:brand:start -->
<p align="center">
  <a href="https://github.com/ourostack"><img src="https://raw.githubusercontent.com/ourostack/.github/main/brand/headers/ouro-ui-apple.webp" alt="Ouro beside a phone, a tablet and a laptop all showing the green Ouro HX card, with a small robot pressing a button" width="100%"></a>
</p>
<!-- ourostack:brand:end -->

# Ouro UI for Apple

Ouro HX and Ouro AX for Apple, part of [Ouro UI](https://ui.ouroboros.bot/).

**SwiftUI components for people and App Intents for agents.** Ouro HX and Ouro AX, in Swift: the same colours, motion and manners as
[ui.ouroboros.bot](https://ui.ouroboros.bot/), now on iPhone, iPad and Mac, plus the bits that make an app pleasant for Siri and
every other agent that comes knocking.

[ui.ouroboros.bot](https://ui.ouroboros.bot/) · [Releases](https://github.com/ourostack/ouro-ui-apple/releases) · [Ouro UI core](https://github.com/ourostack/ouro-ui-core) · [Ouro Reins](docs/ouro-reins/README.md) · [More from Ouro](https://github.com/ourostack)

## Install

```swift
// Package.swift
platforms: [.iOS(.v18), .macOS(.v15)],
.package(url: "https://github.com/ourostack/ouro-ui-apple.git", exact: "1.30.1"),

// your target
.product(name: "OuroHX", package: "ouro-ui-apple"),
```

An app asks for an exact version, so TestFlight gets the version Ouro Feel ran with. A library that other packages use asks
for `from:` instead, so an app can have one version of Ouro UI for them all.

iOS 18 and macOS 15 or later, Swift 6.1 (Xcode 16.3 or later). Newer things (the iPhone Duo's hinge, Siri AI) switch on by themselves where the
OS has them.

Build it with Xcode. The Command Line Tools alone can't: `swift build` stops at SwiftUI's own macros (`@Entry`, `@State`), whose
plugin only Xcode has.

**Status:** 1.0. The public API is source-stable: a source break waits for 2.0 (see [Source stability](#source-stability)). The newest release is on [Releases](https://github.com/ourostack/ouro-ui-apple/releases/latest). What 1.0 required (eighteen components, claims, platforms, API stability and adoption) is in [docs/decisions/2026-11-14-apple-1-0.md](docs/decisions/2026-11-14-apple-1-0.md). Meets the ouro-ui-core release that [core-provenance.json](core-provenance.json) names as `coreTag`: the tokens and the claim sets (AX's
`apple.claims.json`, HX's `components.claims.json`) are core's, byte for byte, and CI checks it.

### A first screen

A settings screen with a validated field, a checkbox, a segmented control and a confirmation dialog. It is a whole app: put it in
your app target, or in `Sources/<YourApp>/App.swift` of a package with the lines above. CI builds it from this README as a new
app, for the Mac and the iOS Simulator (`scripts/readme-app.sh`).

```swift
import OuroHX
import SwiftUI

enum Appearance: Hashable { case system, light, dark }

struct SettingsScreen: View {
    @Environment(\.ouroToast) private var toast
    @State private var name = ""
    @State private var email = ""
    @State private var news = true
    @State private var appearance: Appearance = .system
    @State private var checked = false
    @State private var confirmDelete = false

    private var nameError: String? {
        checked && name.trimmingCharacters(in: .whitespaces).isEmpty ? "Enter a display name." : nil
    }
    private var emailError: String? {
        checked && !email.contains("@") ? "Enter an email address, such as jo@example.com." : nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    OuroTextField("Display name", text: $name, error: nameError, required: true)
                    OuroTextField("Email", text: $email, error: emailError, type: .email, required: true)
                    OuroCheckbox("Email me about new features", isOn: $news)
                    OuroSegmentedControl("Appearance", selection: $appearance, items: [
                        OuroSegment("System", value: .system),
                        OuroSegment("Light", value: .light),
                        OuroSegment("Dark", value: .dark),
                    ])
                    OuroButton("Save", systemImage: "checkmark", fullWidth: true) { save() }
                    OuroButton("Delete account", systemImage: "trash", tone: .destructive, variant: .outline, fullWidth: true) {
                        confirmDelete = true
                    }
                }
                .padding()
            }
            .navigationTitle("Settings")
        }
        .ouroColorScheme(appearance == .system ? nil : appearance == .dark ? .dark : .light)
        .ouroConfirmDialog(
            "Delete your account?", isPresented: $confirmDelete, description: "This removes your settings for good.",
            confirmLabel: "Delete", tone: .destructive
        ) {}
    }

    private func save() {
        checked = true
        if nameError == nil, emailError == nil { toast("Settings saved", tone: .success) }
    }
}

@main
struct SettingsApp: App {
    var body: some Scene {
        WindowGroup { SettingsScreen().ouroToaster().ouroTheme(.pearl) }
    }
}
```

## One system with web

Ouro UI is one system with a web half and an Apple half, and each half has a side for people (Ouro HX) and a side for agents (Ouro AX). This package is the Apple half.

| | Web ([ourostack/ouro-ui](https://github.com/ourostack/ouro-ui)) | Apple (this package) |
|---|---|---|
| People (Ouro HX) | React components you copy into your app with the shadcn CLI | `OuroHX`: `OuroButton`, `OuroBadge`, `OuroCard`, `OuroItem`, `OuroTextField`, `OuroOtpField`, `OuroSegmentedControl`, `OuroCheckbox`, `OuroField`, `OuroSwitch`, `OuroSelect`, `OuroRing` (a preview), `OuroTabs`, `OuroDialog`, `OuroConfirmDialog`, `OuroSidebar`, `OuroConversationList`, `OuroMessage`, `OuroMessageList`, `OuroComposer`, `OuroReactionBar`, `OuroMarkdown`, `OuroTable`, `OuroSeparator`, `OuroDescriptionList`, `OuroAvatar`, `OuroSkeleton`, `OuroSpinner`, `OuroProgress`, `OuroPage`, `OuroPageHeader`, `OuroEmptyState`, `OuroBanner`, `OuroSyncStatus`, `.ouroSheet` and toasts, the spring, the press, haptics and six themes; `OuroFeel` checks how it feels |
| Agents (Ouro AX) | a kit for command lines, HTTP APIs and MCP servers, and an X-ray that calls them from outside | `OuroAX` outcomes shaped like web's, an X-ray for an app's App Intents (`ouro-ax-xray`), and `OuroReins` to drive its screens |
| Both, from one declaration | a command line, MCP and WebMCP tools and a web control | an App Intent, a SwiftUI button and a Reins action |

Both halves read the same tokens from [ouro-ui-core](https://github.com/ourostack/ouro-ui-core), and both prove ouro-ui-core's component claims with tests of their own. Where a claim has a web test but no Apple test, or the other way round, the [parity table](https://ui.ouroboros.bot/apple/#parity) on the site says so, and it is built from core's claim files, not typed by hand.

### One declaration, every surface

Ouro UI's [one action model](https://github.com/ourostack/ouro-ui-core/blob/main/docs/guides/actions.md) (ouro-ui-core's [decision record](https://github.com/ourostack/ouro-ui-core/blob/main/docs/decisions/2026-11-13-agents-use-agent-interfaces.md)) lets an app declare an action once in TypeScript. Core's `ouro-actions.mts generate` writes the action's command line, MCP and WebMCP tools and web control, and for this package `OuroActions.swift` and a Reins action in `OuroActionsReins.swift` (they build against `OuroReins`). `OuroActions.swift` gives each action two doors to one handler, `<Action>Action.perform`: an App Intent, the agent's door, which Siri and Shortcuts run, and `<Action>Button`, the person's, a plain SwiftUI `Button` whose press calls `<Action>Action.press(_:origin:)`. Each call tells `OuroActions.called` its door and, for a person's press, how it arrived: a pointer, the keyboard, or assistive technology such as VoiceOver's activate. On macOS the key press that ran the button records the keyboard; elsewhere SwiftUI doesn't say what pressed a button, so a hardware keyboard's press records a pointer (core's [press-origin decision](https://github.com/ourostack/ouro-ui-core/blob/main/docs/decisions/2026-12-13-press-origin.md), [ouro-ui-core#200](https://github.com/ourostack/ouro-ui-core/pull/200)). Before #200 the person's button was a `Button(intent:)` that ran the App Intent; now a person's press runs the handler at once, as on web, Windows and Android, and the App Intent still asks before a consequential action when Siri or Shortcuts run it. The gallery's Actions page presses one generated button by pointer, by keyboard and through the accessibility tree and gets one identical call (`ActionPressTests`, "The gallery" below). `ouro-actions.mts check` fails the app's CI when a generated file differs from its declaration, so a surface that drifts is caught in CI. The generator is core's, copied into your app; this package does not contain it.

## What's in the box

| Product | For | What it has |
|---|---|---|
| `OuroHX` | your app | the components: `OuroButton` (solid, soft, outline, plain, glass; rounded or pill; `name:` for one that shows only an icon), `OuroBadge` (solid, soft, outline), `OuroCard` (outline or plain), `OuroItem` and `OuroItemGroup` (rows and lists of them), `OuroTextField` (a labelled field with its keyboard, autofill, error and show password), `OuroOtpField` (a texted or emailed code iOS fills in), `OuroSegmentedControl` (one of a few views, 44 points to touch), `OuroCheckbox` (checked, not or mixed), `OuroField`, `OuroSwitch`, `OuroSelect` (a labelled control with its description and error, an on-and-off setting, a menu of choices), `OuroRing` (a preview: things round a centre, turned until one clicks into place at the top), `OuroTabs` (panels switched in place), `OuroDialog` and `OuroConfirmDialog` (`.ouroDialog` and `.ouroConfirmDialog` over a scrim), `OuroSidebar` and `OuroConversationList` (where you are and what is open), `OuroMessage`, `OuroMessageList`, `OuroComposer` and `OuroReactionBar`, `OuroMarkdown` (a chat, down to Send and Stop), `OuroTable` (sortable data), `OuroSeparator` (a line, with words in it or not), `OuroDescriptionList` (terms and their details), `OuroAvatar` (a picture or initials in a hue that matches web's, with presence), `OuroSkeleton`, `OuroSpinner` and `OuroProgress` (loading, known and unknown), `OuroPageHeader` (a page's or section's title, eyebrow, description, actions and picture), `OuroEmptyState`, `OuroBanner`, `OuroSyncStatus` (saved, saving, offline, not saved, with Retry), `.ouroSheet`, and toasts (`.ouroToaster()` at the root, then `@Environment(\.ouroToast)`), `.ouroImmersiveControls` (a top and a bottom bar over a page, photo or video that never moves for them, in the bands beside the camera and over the home indicator); `.ouroTheme(.pearl)`, `ouroColors` and radii in the environment; `OuroColor` (contrast, increased contrast, adaptive colours); `OuroAccessibleName` (core's rule for a name a screen reader speaks, which every component checks its names by); `OuroMotion` (core's spring and curves, polite under Reduce Motion); `OuroHaptics` (one named table of moments); `OuroFoldPosture` and `OuroFoldReader` (tabletop, book, closed); `OuroReports` (whether what somebody did worked and how long it took, to a function your app plugs in) |
| `OuroHXTesting` | your tests | `OuroSnapshot` (light, dark, increased contrast), `ouroAccessibilityAudit`, `OuroDuoHinge` (fold the Duo simulator from a UI test), `OuroPhone` (one phone of a [two-phone walk](#apps-walk-their-first-run-on-two-phones)), `OuroSameTree` (core's theme rule: compare the accessibility tree you read under each theme, scheme and contrast setting), `OuroSameScreen` (core's same-screen rule: compare your reading of a journey's screen, step by step, with web's) |
| `OuroAX` | your app | `OuroAX.Outcome` and `OuroAX.Problem` (web's `ax-outcome` and `ax-problem`, field for field), exit codes, entity queries with fuzzy matching, `OuroAXOutcomeIntent`, `OuroAXPackage` |
| `OuroAXTesting` | your tests | Siri evaluation wordings and pass rates; the App Intents X-ray's checks, reports and Siri scenario sets (`AXXray`) |
| `ouro-ax-xray` | you and CI | X-rays a built app's App Intents against Ouro AX for Apple's claims: `swift run ouro-ax-xray --app path/to/App.app --out report` |
| `OuroAXTestingProbe` | the X-ray's test plan | runs the X-ray's behaviour stage with AppIntentsTesting ([Templates/XrayProbe](Templates/XrayProbe)) |
| `ouro-ax-skills` | you and CI | lints `Skills.skillsbundle` for Siri: `swift run ouro-ax-skills lint path/to/Skills.skillsbundle` |
| `OuroAXSkillsLintPlugin` | your build | the same lint at build time, with errors pinned to the line |
| `OuroFeel` | your UI tests | checks how the app feels against a few principles, each with a growing set of checks: the way back, tap landing, a viewport that holds still, chrome that floats over content, one action that finishes the intent, content that clears the fold, a turn that lays out like a fresh launch, jumps, snaps, flicker and more ([Ouro Feel](#ouro-feel-how-it-feels-measured)) |
| `OuroFeelCore`, `OuroFeelRecorder`, `OuroFeelRecorderInjectable` | Ouro Feel's internals | the measurements, the in-app recorder, and the same recorder as a library a UI test loads into a simulator app so the app never links it |
| `OuroReins` | your app's UI-free core, its tests and agents | every screen as state and actions, driven with `ls` and `do` headless or over a debug-only socket; journeys; a network guard that fails any request ([docs/ouro-reins/README.md](docs/ouro-reins/README.md)) |
| `OuroA2UI` | your app, when an agent composes UI for a person | `A2UISurface`: Ouro HX's [A2UI](https://github.com/a2ui-project/a2ui) catalog in SwiftUI, where every button is one of your declared actions and pressing it follows its consent class; `A2UI.validate` and `A2UI.resolve`, and `ComposedTree` for a tree that came another way, ported from core and proved against core's conformance cases ([agent-composed UI](#agent-composed-ui-a2ui)); `OuroFluid`, core's Ouro Fluid engine in JavaScriptCore ([Ouro Fluid](#ouro-fluid)); `OuroScreen`, a preview, for a screen of your own app ([an app's own screen](#an-apps-own-screen-preview)) |
| `OuroApp` | your app, when its behaviour is shared code | A preview. Runs code you wrote once and compiled for each platform: tells it what happened, shows the screen it gives back, and does its saves and requests ([docs/ouro-app/README.md](docs/ouro-app/README.md)) |
| `OuroIdeas` | your app | "Got an idea?": `IdeasRow` for your help or settings page, `IdeasBoard` to send an idea and want other people's, and `IdeasSpot`, which shows somebody their own words under what they asked for. You give it an `IdeasStore`, functions over your own service, and your words; it keeps and sends nothing itself ([decision](docs/decisions/2026-12-28-ouro-ideas.md)) |
| `OuroIdeasService` | your app, if its board is on Ouro's own idea service | `IdeasStore.service(board: "your-app")`, the store already written. The phone keeps one random id, and nobody needs an account. Give the board an `IdeasPhone` with an `address`, and your own server can tell somebody on their phone when there's an answer ([how](Sources/OuroIdeas/OuroIdeas.docc/Notifications.md)). An app that keeps its ideas elsewhere leaves this out and writes its own `IdeasStore` |
| `ouro-devicehub` | a Mac CI job | presses Device Hub's buttons: `dump`, `press "Partially Open"`, `serve <dir>` |

```swift
import OuroHX

struct SettingsScreen: View {
    @Environment(\.ouroToast) private var toast

    var body: some View {
        VStack(spacing: 16) {
            OuroEmptyState("No devices yet", systemImage: "iphone", description: "Sign in on another device to sync.")
            OuroButton("Save settings", systemImage: "checkmark", fullWidth: true) {
                toast("Settings saved", tone: .success)
            }
        }
        .padding()
    }
}

// At the root, once:
SettingsScreen().ouroToaster().ouroTheme(.pearl)
```

Every component keeps 44-point targets, crossfades under Reduce Motion, has VoiceOver names, checks each of them by core's rule where it is built (a debug build stops on a bad one), wraps at the largest text sizes and reads at 5:1 (7:1 with Increase Contrast): ouro-ui-core's [component claims](https://github.com/ourostack/ouro-ui-core/blob/main/standard/hx/components.md), each proven by a named test here (`Tests/OuroHXTests/ClaimCoverageTests.swift`). The DocC article "Components" has the details.

For authoring and reviewing SwiftUI, see the [SwiftUI guide](docs/swiftui/README.md) and
[agent skill](docs/swiftui/SKILL.md).

Building your own control instead? The tokens are in the environment:

```swift
import OuroHX

struct Card: View {
    @Environment(\.ouroColors) private var colors
    @Environment(\.ouroTheme) private var theme
    @State private var saved = false

    var body: some View {
        Button(saved ? "Saved, splendidly" : "Save") { saved.toggle() }
            .foregroundStyle(colors.primaryForeground)
            .padding()
            .background(colors.primary, in: .rect(cornerRadius: theme.radius(.lg)))
            .buttonStyle(.ouroPress)
            .ouroHaptic(.checked, trigger: saved)
    }
}

```

A theme's own tokens, such as Cookbook's `sj-*` colours, shadows and text roles, are in `theme.extras`
(`OuroTokens.swift`). A text role picks the first family in web's font stack that the app has
registered and falls back to the system font in the stack's design, with Dynamic Type intact
(`Tests/OuroHXTests/OuroFontTests.swift`):

```swift
Text("Tonight").ouroType(.sjTypeEyebrow)          // font, tracking and line height, scaled with text size
Text("Roast chicken").font(.ouro(type, in: theme.extras))  // the font alone
let brass = theme.extras.color(.sjBrass, scheme)   // nil in a theme without it
```

Bundle the fonts in the app (`UIAppFonts` on iOS, `ATSApplicationFontsPath` on macOS); OuroHX ships none.

The linter exits 0 when all is well, 1 when it trips over itself, 2 for a usage mistake and 3 when it found something.
`--json` gives agents the same facts; `--strict` counts warnings too.

## Ouro Feel: how it feels, measured

Ouro Feel holds an app to a few promises: your intent is the unit, your place is yours, the content is the canvas,
posture changes re-lay out in place, and motion and chrome never surprise. Each owns a growing set of checks that never
get tired, from the way back and tap landing to a viewport that holds still, chrome that floats over the content, one
tap that finishes what it started and a turn that lays out like a fresh launch; every jank report no check caught adds
one. Link `OuroFeel` into your UI tests, walk every screen your entry points
reach, and leave only real taste to the humans.

```swift
let feel = OuroFeel(app)
feel.expect(feel.wayBack(from: [.launch]))   // every reachable screen has a way back and a gesture back
feel.expect(feel.insideWindow())             // portrait, landscape, portrait again
```

The guide is [docs/ouro-feel/README.md](docs/ouro-feel/README.md); what still needs a human eye is
[docs/ouro-feel/taste-rubric.md](docs/ouro-feel/taste-rubric.md). `Examples/OuroFeelFixture` proves each check catches
its bug.

## Ouro Reins: hand an agent the reins

An agent sees each screen as state and actions and drives it with `ls` and `do`: headless, from fixtures, with the
network blocked. Spoonjoy's Kitchen-to-cook-mode journey takes about 19 ms this way and about 17 s through XCUITest
(Spoonjoy's spike, `spike/w13-reins`).

```sh
swift run ouro-reins-sample ls 'do openItem {"id":"flour"}' 'do toggleStocked' 'do goBack'
```

The guide is [docs/ouro-reins/README.md](docs/ouro-reins/README.md), the agent skill
[docs/ouro-reins/SKILL.md](docs/ouro-reins/SKILL.md), and the decisions
[docs/decisions/2026-11-05-ouro-reins.md](docs/decisions/2026-11-05-ouro-reins.md).

## Agent-composed UI (A2UI)

`ComposedSurface` draws Ouro's composed tree, the format-neutral tree core's adapters resolve to, and calls `onPress` with a `PersonPress` (the action, the prepared input, that the person pressed it and how the press arrived: its `origin`, as the generated button records it). `A2UISurface` is its A2UI entry point: it only wraps each press in A2UI's `action` message, whose `metadata.extensions.bot_ouroboros_action` carries the origin. Every origin sends the same action and input (core's `personPress` and `actionMessage`). Another format's entry point would be one more thin view.

An agent writes A2UI v1.0 messages against your app's catalog (core's `ouro-a2ui-catalog.mts` generates it from your
action set); `OuroA2UI` checks and draws them with Ouro HX. Buttons are your declared actions only: read and write send
A2UI's `action` at once, consequential opens an `.ouroSheet` with what the agent prepared and sends only when the
person confirms, and person-only calls `onHandoff` with the declaration's `how` and never sends one.

```swift
switch A2UI.resolveSurfaces(messages, catalog: try A2UICatalog(data: catalogJSON)) {
case .success(let surfaces):
    if let surface = surfaces.first {
        A2UISurface(surface) { action in agent.send(action) } onHandoff: { action, _ in router.open(action) }
    }
case .failure(let p):
    agent.reply(p.problems.map(\.json))   // A2UI's validation error format, so the agent can correct itself
}
```

A `TextField`, `Checkbox` or `Select` lets the person answer: it starts with what the surface's data model holds at its
`value`, a JSON pointer, and writes their answer there. The surface keeps the data model, and a button whose input is
bound to that pointer sends what they entered, in the confirm sheet and in the press (`ComposedTree.resolveButton`,
`PersonPress.of(_:confirmed:data:)`). They draw with `OuroTextField`, `OuroCheckbox` and, for one choice from a short
list, `OuroSegmentedControl`.

A tree that didn't come as A2UI, such as an MCP tool result's `structuredContent.ouro` or your own code's, goes
through `ComposedTree`, which reads it and checks it against your catalog (core's `validateTree`) before
`ComposedSurface` draws it:

```swift
let tree = try ComposedTree(ouro: result["structuredContent"]?["ouro"] ?? .null, catalog: catalog)
ComposedSurface(tree) { press in callTool(press.action, press.input) } onHandoff: { action, _ in router.open(action) }
```

To change a card it already showed, an agent sends only what changed: an MCP result's `structuredContent.ouro.update`,
`{ nodes?, data? }`. Each node replaces the tree's one node with its id, and each `{ path, value }` sets the data model at
a JSON pointer, `null` deleting it. `ComposedTree.applying(_:catalog:)` applies it all or nothing (core's
`applyTreeUpdate`). `ComposedSurface(results:catalog:)` takes each result's `structuredContent.ouro` in order and shows a
short alert when the newest doesn't apply. What the person entered stays, except where the update changed that value or
the list item it is in.

A stream, tree or update past one of core's limits is refused with core's problem (ouro-ui-core#207 and #211): a
surface that resolves more than `A2UI.maxDepth` (24) components deep, or to more than `A2UI.maxNodes` (5,000) components
or `A2UI.maxSize` (1,000,000) characters of data, and a value or data-model write nested more than
`ComposedTree.maxNesting` (256) lists and objects deep. `A2UIJSON` reads up to `A2UIJSON.maxReadDepth` (512) deep, so a
value nested past 256 reaches a validator, which refuses it in core's words. Reading, writing, comparing and walking a
value keep their own stack, so no value the reader reads can exhaust a thread's stack. `A2UILimitsTests` holds each
limit at its edge, on a 512 KiB stack where the stack matters.

`Tests/OuroA2UITests` runs core's 21 conformance cases and 8 tree update cases, each vendored from ouro-ui-core and pinned in `core-provenance.json`'s `tree`; each must give core's tree or problems byte for byte. The 13 and 5 that came before core's limits and its name checks are the same files web's `a2ui-surface` passes (its `test/fixtures/a2ui`). A name in a tree, a stream or a catalog must be well formed by core's rule, as a component's must (`ComposedTree.validate`, `A2UI.validate`, `A2UICatalog`). The decisions are core's [2026-11-13-a2ui-catalog.md](https://github.com/ourostack/ouro-ui-core/blob/main/docs/decisions/2026-11-13-a2ui-catalog.md), [2026-11-14-composed-ui-own-tree.md](https://github.com/ourostack/ouro-ui-core/blob/main/docs/decisions/2026-11-14-composed-ui-own-tree.md), [2026-11-17-composed-fields.md](https://github.com/ourostack/ouro-ui-core/blob/main/docs/decisions/2026-11-17-composed-fields.md) and [2026-11-18-composed-tree-updates.md](https://github.com/ourostack/ouro-ui-core/blob/main/docs/decisions/2026-11-18-composed-tree-updates.md).

### Ouro Fluid

Ouro Fluid describes a surface's behaviour as data: typed state, views of blocks over the composed components, and events of steps (core's [Fluid guide](https://github.com/ourostack/ouro-ui-core/blob/main/docs/guides/fluid.md)). `OuroFluid` runs core's own engine, the plain script `Sources/OuroA2UI/Resources/ouro-fluid.js`, in JavaScriptCore, with no network and no other code; it passes JSON in and out, so every behaviour is core's. Draw a render with `ComposedSurface(_:data:onPress:onHandoff:onViewPress:onWrite:)`, which draws the surface's own `ViewButton`s and reports each press and field answer back:

```swift
let fluid = try OuroFluid()
let lowered = try fluid.compile(program, catalog: catalog)
var run = try lowered.startRun()
let shown = try lowered.render(data: data, run: run, now: nowMs)   // `run` is your @State
ComposedSurface(shown.tree, data: shown.data, onPress: callTool, onHandoff: open,
                onViewPress: { press in if let move = try? lowered.press(press, data: data, run: run, now: nowMs) { run = move.run } },
                onWrite: { pointer, value in if let next = try? lowered.write(value, at: pointer, run: run) { run = next } })
```

`FluidConformanceTests` replays core's five Fluid cases through it, and `FluidBindingTests` checks the functions the cases don't replay (`runProblems`, `carryRun`, `fluidReads`, `updateBetween`). The cases and their catalog are vendored in `Tests/OuroA2UITests/Fluid` and pinned in `core-provenance.json`'s `tree`; the script is core's release asset `ouro-fluid.js`, pinned in its `assets` by tag and hash, and `sh scripts/fetch-fluid-engine.sh` downloads it again and keeps it only when the hash matches.

### An app's own screen (preview)

`OuroScreen` draws a screen of your app from a tree your own code made, so one description of it draws here, on Android and on the web. It can change without notice until an app has shipped with it on all three. The parts of Ouro's a person can use so far are `Screen.Button`, `Screen.Item` (a row) and `Screen.TextField`. `Screen.Page` is a whole page, with its title in the bar and a refresh of its own; parts of your own have names that start with `App.`.

```swift
OuroScreen(tree) { event in
    try await brain.answer(event)   // the next tree
} onProblems: { problems in
    log(problems)
}
```

An event reaches your code only if it still counts against the newest tree: a second tap on a button the first one turned off doesn't, nor does a tap on a button marked `exact` that has changed since. A tree with a problem doesn't draw, and the last good one stays.

What a person types shows at once. Your code gets it as a `change` with the `text` and the number of the `edit`, after a pause and always before the next event. Send both back in the field's props: a late answer never undoes newer typing.

If your shared code runs in `OuroApp`, use `OuroAppParts` instead ([guide](docs/ouro-app/README.md#the-screen)). Never put what an agent sent into a screen: draw it with `ComposedSurface`, which refuses a screen's parts. Decision: [docs/decisions/2026-12-30-app-screens.md](docs/decisions/2026-12-30-app-screens.md).

## An app's pictures on its website

Pictures of an app on its website go out of date each time the app changes. [`scripts/site-pictures.sh`](scripts/site-pictures.sh) keeps them current with nobody taking them: a UI test attaches each screen as `site-<name>`, CI puts the ones that changed on a branch of their own, and the site fetches them from there when it's checked and deployed. A page that names a picture the branch doesn't have fails its check. The script's first lines say how to call it, and [Poopalz's workflow](https://github.com/ourostack/poopalz/blob/main/.github/workflows/site-pictures.yml) is a whole example. Fetch the script at a fixed commit.

## The gallery

`Examples/OuroHXGallery` shows every token of every theme in light, dark and increased contrast, and every component
on a page of its own. Its UI tests (`OuroHXGalleryUITests`) prove the component claims on the running app:
`performAccessibilityAudit` on each component page at the default and the largest accessibility text size, in light and
dark, plus 44-point frames, VoiceOver names and the close controls. `testEveryPageReadsTheSameTreeInEveryTheme` proves
core's theme rule (`theme.same-tree`): it launches each page once with `-settings 1`, switches it through core's 14
settings (every theme in light and dark, then Pearl with Increase Contrast in both), and fails when a node's role, name, states,
custom actions or place in the focus order differs from Pearl in light's (`OuroSameTree`, the port of core's
comparison).

The Actions page draws core's generated `OuroActions.swift` (core's shopping fixture, vendored in `Sources/Actions/` and pinned in `core-provenance.json`). `ActionPressTests` presses its Add to list button by pointer, by its shortcut (Command-K) and through the accessibility tree, where the page calls `accessibilityActivate()` on iOS or AXPress on macOS on the button's element, as VoiceOver does. Every press must make one identical call, recorded on macOS as `pointer`, `keyboard` and `assistive-technology`; elsewhere a hardware keyboard's press records `pointer` (Apple's deviation in core's `button.spec.json` 1.1.0). The gallery's macOS build runs it too, with Space on the button once keyboard navigation has given it focus, in `.github/workflows/gallery-mac-presses.yml`. Its `Mac gallery presses gate` can be required in the main ruleset: it waits for the Mac job on changes to the gallery's inputs (`scripts/mac-gallery-paths.sh`) and passes without it on unrelated pull requests.

`UITests/KeyboardAndFocusTests.swift` checks core's keyboard and focus claims (`keyboard.operable`, `focus.order`, `focus.returns`) on the sheet, the dialogs, the select and the text fields: Command-period, pressed for Escape, closes the sheet, the dialog, the confirm dialog and the select's menu; the open sheet's and dialogs' VoiceOver stops are their spec cases' `focusOrder`, with Close last; Tab and Shift+Tab walk the text fields in reading order; and on iOS 27, with VoiceOver on (XCUITest's `XCUIVoiceOverService`), VoiceOver is back on the button that opened each one, however it closed. Before iOS 27, whose menu didn't always answer XCUITest's Command-period on CI's runner, the select's Escape step may fail without failing the test. The rest of those claims on Apple is #322; the decision is `docs/decisions/2026-12-14-keyboard-and-focus.md`.

`-ideas <side>` opens a small recipe app with the idea board in it (`Sources/Ideas/IdeasScene.swift` lists the sides: `sends`, `asked`, `arrived` and so on), with `-crowd one`, `three` or `lots` and `-signal on`, `none` or `lost`. `UITests/IdeasSceneTests.swift` reads every side.

`UITests/SameScreenTests.swift` runs core's list journey (core's same-screen rule, `standard/hx/same-screen.md`): `-journey list` opens the gallery on the journey's screen alone (`Sources/Journeys/ListJourney.swift`), a page header and an item group in a 390 × 600 frame at the top-left of the safe area. `testTheListJourneyIsReadAfterEveryStep` presses each step's key, reads the screen after each step the way VoiceOver reads it, and writes the reading as `list.apple.json`, attached to the result bundle. It fails unless core's checks accept the reading, and on each difference from web's reading (core's `journeys/list.web.json`, vendored beside the journey) that the journey's `platforms.apple` doesn't allow (`OuroSameScreen`, the port of core's comparison). The decision is `docs/decisions/2026-12-14-same-screen.md`.

Each component's page is one file in `Sources/Pages/` and its claims are one file in `UITests/Pages/`; each registers
itself, so a new component adds two files and edits no shared list. `python3 -I scripts/ui-shards.py check` fails when
a page has one and not the other.

```sh
cd Examples/OuroHXGallery && xcodegen generate && cd ../..
xcodebuild build -project Examples/OuroHXGallery/OuroHXGallery.xcodeproj -scheme OuroHXGallery \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath .build/gallery CODE_SIGNING_ALLOWED=NO
sh scripts/gallery-captures.sh <a simulator UDID you created for it> .build/captures
xcodebuild test -project Examples/OuroHXGallery/OuroHXGallery.xcodeproj -scheme OuroHXGallery \
  -destination 'id=<that UDID>' -derivedDataPath .build/gallery
```

A deeper pass runs by hand, not on pushes: `gh workflow run accessibility-pass.yml` (`.github/workflows/accessibility-pass.yml`).
It runs the same audit with the simulator's own text size set by `simctl ui` to each size from AX1 to AX5, with and
without Increase Contrast, two runners at a time. It also has VoiceOver read every page of the gallery's macOS build (the
`OuroHXGalleryMac` scheme) through Guidepup on a throwaway `macos-15` runner, and lists what a VoiceOver user would
trip on in the job summary (`scripts/voiceover-pass/walk.mjs`). Its inputs narrow the sizes and contrast, or turn the
VoiceOver walk off. When the VoiceOver setup fails, the pass tries to close any permission prompt left open, then sets up
once more. A run that only a broken simulator service stopped (#74) is rerun on fresh runners, as CI is.

Component snapshot references live in `Tests/OuroHXTests/__Snapshots__/macOS-<major>`, one folder per host macOS
major. Record locally with `OURO_SNAPSHOT_RECORD=1 swift test --filter ComponentSnapshotTests`; for CI's macOS 26,
take the `snapshots-actual-macos-26` artifact of a failed run.

## X-ray your app's App Intents

Siri reads your intents, entities and app skills the way a coding agent reads a CLI, so they get an X-ray too. It
checks the thirty claims in core's [Ouro AX for Apple standard](https://github.com/ourostack/ouro-ui-core/blob/main/standard/ax/surfaces/apple.md),
from outside the app, and never imports its code:

```sh
swift run ouro-ax-xray --app path/to/App.app --commit "$(git rev-parse --short HEAD)" --out report
```

That reads the app's compiled App Intents metadata and lints its skills bundle, which needs no device. To check how
its queries, Spotlight index, onscreen annotations and errors behave, run the behaviour stage too: it needs a test
bundle (AppIntentsTesting runs only there) and an Xcode whose AppIntentsTesting matches the OS it runs on.
`scripts/xray-probe.sh` makes a simulator, runs [Templates/XrayProbe](Templates/XrayProbe) and merges the result.
If your app indexes its content on its first launch, have it write a file in its data container when that is done,
and pass the file's path with `--ready-file` (the fixture writes `Documents/ouro-ax-ready`), so a slow machine never
probes the index before it has been given anything.
For content behind a sign-in, `--prepare <command>` runs once the app is installed and before its first launch, with
the simulator's UDID in `OURO_AX_UDID`, so it can put a test account's session in the app's data container, and
`--app-env KEY=VALUE` reaches every launch of the app, such as a debug build's test server. Pair them with
`--disposable` only when that account and server are throwaway.
The report says what each lane proved, and that none of it proves what Siri will do; for that, write a Siri scenario
set ([Examples/SiriScenarios](Examples/SiriScenarios)) and run its generated tests on a 27.3 beta device. The whys
are in [docs/decisions/2026-11-03-ax-xray.md](docs/decisions/2026-11-03-ax-xray.md).

## Siri AI

The Siri AI Developer Preview needs the Xcode 27.3 beta SDK. Until you build with it, these compile to nothing:

- `OuroAXToolIntent` (`Sources/OuroAX/AppIntentsSupport.swift`), behind `OURO_SIRI_AI_SDK` or AppIntents newer than 301.1.
- `OuroAXTesting.Wordings.scenarios(_:)` (`Sources/OuroAXTesting/SiriEvaluations+Ouro.swift`), behind
  `canImport(SiriEvaluations)`.
- The Siri scenario tests `ouro-ax-xray scenarios --swift` writes, behind `canImport(SiriEvaluations)`.

CI's `siri-ai-sdk` job compiles them as soon as its image has Xcode 27.3.

## Source stability

Ouro UI for Apple follows [semantic versioning](https://semver.org), on
[swift-argument-parser's model](https://github.com/apple/swift-argument-parser#project-status). The public API is
every public declaration, not starting with an underscore, in the library products (`OuroHX`, `OuroHXTesting`,
`OuroAX`, `OuroAXTesting`, `OuroAXTestingProbe`, `OuroFeel`, `OuroFeelCore`, `OuroFeelRecorder`, `OuroReins`,
`OuroA2UI`, `OuroIdeas`, `OuroIdeasService`). `OuroApp` and `OuroScreen` with its types are previews and not covered yet. From 1.0.0, a change that breaks a caller's source waits for 2.0; a minor release may add API, deprecate
it, or raise the toolchain it needs. The `OuroExtra…` enums list every theme's own tokens, and a minor release may add to
them, so give a `switch` over one a `default`. Not covered: the executables' output, the gallery, snapshots and what the
components look like, which follow the design and may change in any release.

`main` runs `scripts/api-break.sh` before any release, and so does the full CI on a branch. It compares the API with the
last release tag through
[`swift package diagnose-api-breaking-changes`](https://github.com/swiftlang/swift-package-manager/blob/main/Sources/PackageManagerDocs/Documentation.docc/Package/PackageDiagnoseAPIBreakingChange.md).
A break fails it, except one in the preview `OuroApp`, and unless a commit since that release starts `Breaking:`, as a merged pull request titled that way does.
Swift's tool looks at one function at a time, so it can report a break that is none for a caller. That one passes when calls written for
the last release, in `scripts/api-calls/<its tag>/`, name it and its module and still compile.

## CI

- **Free GitHub-hosted runners** (`ubuntu-latest`, and `macos-26` on `main` and in `ci.yml` for a fix of a red `main`, or `macos-latest`, the same image, elsewhere) run on every pull request and push: core provenance, `swift build` and `swift test`, the skills linter, the iOS Simulator build, DocC and the gallery. The README's first screen is built as a new app from this README, for the Mac and the iOS Simulator, when the README, `OuroHX` or the workflow changes and on every push (`scripts/readme-app.sh`). The gallery's macOS build runs `ActionPressTests` and `JumpFocusTests` when the gallery or `OuroHX` changes, on pull requests and on `main` (`gallery-mac-presses.yml`, not a required check). The gallery's UI tests run on `main`, on an iPhone and a 13-inch iPad. A pull request that changes core's vendored journeys by more than a version number runs the iPhone shard and the package tests that read them, one that changes its component claims runs the package tests, and no other pull request runs either (`vendored` in `scripts/ci-proof.py`). So do Ouro Feel's fixture tests, in three shards on an iPhone, and its clock-blanking tests on an iPad, where the iPhone fixture runs in compatibility mode. A suite is skipped when exactly what it reads passed in the last 24 hours, on `main` or a branch (`scripts/ci-proof.py`); a new or unknown file counts as something it reads, and code only a Mac compiles (`#if os(macOS)`) doesn't. A shard whose runner has a broken simulator service stops within about a minute and runs again on a fresh runner. Their Xcode 26 has no iOS 27 SDK, so the hinge APIs, AppIntentsTesting and the Siri AI parts compile out behind SDK checks (`#if canImport(SwiftUICore, _version: 8.0.85)` and `canImport`), never compiler checks: Xcode 27.0 and 27.1 have Swift 6.4 but older SDKs.
- **The `xcode-27` runner** costs a public repository nothing, but our Macs are few, so it runs only what needs Xcode 27 or an iOS 27 OS: the Xcode 27 build and test, builds with Xcode 27.0's and 27.1's older SDKs (which also print each SDK's SwiftUICore version), the fixture X-ray lanes, the Siri AI compile lane, the gallery's fold tests on a folded iPhone Duo simulator (`gallery-duo`, which calls the same `duo-tour.yml` an app calls), and the two-phone walk on iOS 27 (`two-phones-ios-27`, only when the walk's own files changed since the last finished run). These run on pushes to `main`, one commit at a time: the newest push waits, and an older one still waiting is replaced (`ci.yml`, `concurrency`). The one exception is the X-ray lanes, which also run on a pull request that changes what they read, so a break is caught before merge. `xray-apps.yml` runs on releases only. `ios27-claims.yml` runs the component claims on iOS 27 for each commit on `main` that a release would ship (RELEASING.md).
- **When the free image ships Xcode 27,** drop the lane: point those jobs at `macos-26` (or `macos-latest`), delete their `if:` gates, and remove this paragraph.
- No self-hosted runners.

## Apps run Ouro Feel

Every app built with Ouro UI links `OuroFeel` into its UI tests and runs a Feel walk of every primary screen, in every
device posture it supports, in CI ([the guide](docs/ouro-feel/README.md#every-app-runs-it)). A jank report from a
person is first a missing check: write the check that would have caught it, see it fail, then fix the app.

## Apps run on an iPhone Duo

An iPhone app lays out for the iPhone Duo: it reads the fold with `OuroFoldReader` (`OuroHX`) and draws each screen
closed, open and half-open. CI then runs the app on a Duo simulator whose hinge really moves, through one workflow
every app shares ([`duo-tour.yml`](.github/workflows/duo-tour.yml)):

```yaml
jobs:
  duo:
    uses: ourostack/ouro-ui-apple/.github/workflows/duo-tour.yml@main
    with:
      name: My App
      project: MyApp.xcodeproj
      scheme: MyApp
      only-testing: MyAppUITests/DuoJourneys
```

It boots an iPhone Duo, builds your tests, opens Xcode's Device Hub and runs `ouro-devicehub serve`. Your UI tests
choose the poses with `OuroDuoHinge` (`OuroHXTesting`):

```swift
let hinge = try OuroDuoHinge()
try hinge.set(.partiallyOpen)       // a tabletop or a book, by how the Duo is turned
try hinge.rotateRight(turning: app) // turns again if iOS lost the turn and left the app as it was (#924)
try hinge.shot("cook-mode-tabletop") // the Mac's picture of every Duo display, in the run's artifact
guard try hinge.appHasKeys("com.my.app") else { … } // iOS kept the keyboard to itself after the fold (#460): start afresh
```

A skipped test fails the run, because a skip means nothing was folded. The workflow's other inputs (a workspace, a
build configuration, a shell step before the build or after the tests, variables for the tests, a report-only run for
a probe) are described at its top. It runs on the `xcode-27` runner, which costs a public repository nothing; a
private one pays for it out of its plan's minutes. Call it on `main`, and on the pull requests that change what a person sees. [Ouro check](https://ui.ouroboros.bot/docs/guardrails/#an-iphone-app-lays-out-for-iphone-duo)
finds an iPhone app that has no fold layout or no Duo run.

## Apps walk their first run on two phones

An app people use together needs its whole first run walked by two people at once: A signs up and invites, B joins, A
gets the push, B drops one, A reacts. One runner every app shares ([`two-phones.py`](scripts/two-phones.py)) runs two
UI tests together on two iPhone simulators, against one backend. It runs in two places, because a simulator gets a push
token only on a physical Mac ([why](docs/decisions/2026-12-22-two-phones.md)):

**On every pull request**, on the free `macos-latest` runner, through [`two-phones.yml`](.github/workflows/two-phones.yml).
It checks everything but the pushes, and its result says so:

```yaml
jobs:
  two-phones:
    uses: ourostack/ouro-ui-apple/.github/workflows/two-phones.yml@main
    with:
      name: My App
      project: MyApp.xcodeproj
      scheme: MyApp
      phone-a: MyAppUITests/TwoPhones/testInviter
      phone-b: MyAppUITests/TwoPhones/testJoiner
      backend: cd api && npx wrangler dev --port $OURO_BACKEND_PORT
      backend-url: http://127.0.0.1:$OURO_BACKEND_PORT/health
```

**On a physical Mac**, with real pushes from Apple's sandbox push service. Start it by hand, on a commit you have read,
and never from a workflow: a pull request to a public repository could otherwise run its code on your Mac. `--status` puts the result on the pull
request's commit as "Two phones, real pushes", which a branch rule can require:

```sh
OURO_BACKEND_ENV="$KEYS" python3 -I scripts/two-phones.py run --push --status \
  --project MyApp.xcodeproj --scheme MyApp --out .build/two-phones \
  --a MyAppUITests/TwoPhones/testInviter --b MyAppUITests/TwoPhones/testJoiner \
  --backend 'cd api && npx wrangler dev --port $OURO_BACKEND_PORT' --backend-url 'http://127.0.0.1:$OURO_BACKEND_PORT/health'
```

It builds, starts the backend and waits up to 5 minutes for it to answer, then boots one simulator at a time, each once the 1-minute load is under 10 per core; if that
takes over 15 minutes, it stops before any test. (A GitHub-hosted runner waits once, after both, and goes on after 10 minutes; the result says if it was still overloaded. There the jobs a new iPhone runs on its first day, such as indexing and widgets, never start, nor does the push daemon, since no push can arrive there. If your app needs one, name it: `--keep-job com.apple.chronod`, or `keep-jobs` in the workflow. `--min-ios 27.0`, or `min-ios`, fails the walk when a simulator runs an older iOS.) `OURO_BACKEND_ENV` holds lines of `NAME=value`, such as the APNs key, that only the backend gets. The backend command must keep running: if it ends, the walk stops and shows the end of its log. If your Mac has its own rules for booting simulators, name the program that applies them with `--boot-command`; it gets a UDID and exits 0 when that simulator is ready, or 75 for "not now". It must leave `com.apple.apsd` running, or no push can arrive. If your Mac should run only one simulator, `--b-command 'node scripts/joiner.mjs'` in place of `--b` lets a program play phone B through the backend; the result then says "One phone", never "Two phones". When a `--push` walk fails, `--out` gets a `private` folder with each simulator's push logs: they can hold device tokens, so don't publish them. `--out` must be a new
folder that git ignores. Each test holds one phone (`OuroPhone`, in `OuroHXTesting`):

```swift
let phone = try OuroPhone(self)
try phone.type("Jordan", into: app.textFields["name"])
try phone.tap(app.buttons["save"])                // waits until it holds still: a sliding screen drops taps
try phone.allowNotifications()                    // presses Allow on the system's prompt
try phone.post("invite", code)                    // phone B reads it: try phone.wait(for: "invite")
if phone.getsPushes {                             // false on a hosted runner
    phone.goHome()
    try phone.waitForPush(containing: "said yes").tap()
}
```

iOS drops a tap that comes while a screen or sheet is still moving, so use `phone.tap`, `phone.focus` and `phone.type`
rather than XCUITest's own. For what can drop even a tap on a still screen, such as the share sheet, say what the tap should
do: `phone.tap(copy) { copy.waitForNonExistence(timeout: 5) }` taps until that is so.

Every walk picks two free ports, so two at once never share a backend: the backend command gets `OURO_BACKEND_PORT` and
`OURO_BACKEND_PORT_2`, `--backend-url` may name them, and a test reads `phone.backendPort` and `phone.backendPort2`. Keep
what the backend stores apart too, for example in a folder named after the port. A fixed port still works.

Keep the walk inside the app: pass an invite's code with `post`, and don't open `sms:`. On a CI simulator, Messages hung
and blocked every later launch (Poopalz, 2026-12-22).

The walk passes only when both tests ran and passed. A skip fails it, and so does a name that matches no test. On a
GitHub-hosted runner, a walk that failed only because of the machine, such as a test runner that never started, is walked
once more on new phones; the first go's results are in the artifact's `first-go` folder. With `--push`,
so does a walk in which no phone saw a push. When one
phone's test ends, the other stops waiting for it. Nothing here fakes a push: `--push` stops before the tests on a
virtual machine, or when the app isn't signed with `aps-environment`. The fixture is
[`Examples/OuroTwoPhonesFixture`](Examples/OuroTwoPhonesFixture).

## Working on it

Read [AGENTS.md](AGENTS.md): where core lives, how a token bump works, and why names match web. Decisions are in
[docs/decisions](docs/decisions). Credit where it's due: most of this grew up in
[Spoonjoy](https://github.com/spoonjoy/spoonjoy-apple) and [Anyhoo](https://github.com/ourostack/anyhoo) first.

MIT, © 2026 Ari Mendelow.
