# Writing SwiftUI for Ouro

Use this guide with [AGENTS.md](../../AGENTS.md), core's [component claims](https://github.com/ourostack/ouro-ui-core/blob/main/standard/hx/components.md),
and [Ouro Feel](../ouro-feel/README.md). Core's proposed [motion and craft standard](https://github.com/ourostack/ouro-ui-core/pull/154)
is still in review; its rules below are not evidence that an existing component conforms.
The [agent skill](SKILL.md) turns this guide into a working checklist.

## Structure and state

- Start with an Ouro component when it fits. Follow its web name, palette, contrast and claim coverage; do not edit
  generated tokens. Keep platform-independent behavior and new tokens in core, released and pinned here as AGENTS.md
  describes. Respect the package's iOS 18 and macOS 15 floors and SDK availability fences.
- Keep `body` a description of the current state. Extract a subview when it has its own identity, state, accessibility
  boundary or a meaningful responsibility, not merely to shorten a file. Prefer concrete value types and typed
  `ViewBuilder` composition to unnecessary `AnyView` or protocol and class hierarchies.
- Give each piece of state one owner. Use private `@State` for view-owned state, `@Binding` for a child's edits to
  its parent's state, and environment values for shared context. Model mutually exclusive states with an enum. Use
  stable model IDs in collections so updates preserve identity, focus and local state.
- Make a page you push in `OuroPushedPage`: `.navigationDestination(for: Recipe.self) { recipe in OuroPushedPage { RecipePage(recipe) } }`.
  A pushed page that had an `@Environment` itself was rebuilt thousands of times while SwiftUI's background layout work
  was held up, and the app froze: on iOS 27.2 with SwiftUI's own values (`\.dismiss`, `\.dynamicTypeSize`), and on iOS 26.5
  with the app's model (`AppModel.self`). So was one with an `@OuroKeptState` or a `@ScaledMetric`. Inside a view that reads
  nothing it was built once or twice (measurements: [27.2](https://github.com/ourostack/ouro-ui-apple/issues/598),
  [26.5](https://github.com/ourostack/ouro-ui-apple/issues/598#issuecomment-8145369252),
  [the two wrappers](https://github.com/ourostack/ouro-ui-apple/actions/runs/52250551334)).
  It doesn't stop every stall: on iOS 26.5, Poopalz's push of one line of text under its own top bar still
  [stalled for about 20 seconds](https://github.com/ourostack/poopalz/actions/runs/52286485657) with that work held up.
  `feel-phones.yml` fails on each push it can follow to such a page; `scripts/pushed-pages.py` lists what it can't follow.
- Give "not known yet" its own state. Until something from outside has answered, show what was last known and when, or
  that it is loading, never the "no", "none" or "not allowed" version. `feel.saysOnlyWhatItKnows`
  finds what an answer takes back ([Ouro Feel](../ouro-feel/README.md#an-app-says-only-what-it-knows)).
- Keep UI state on the main actor; isolate UI-facing model mutations explicitly when the compiler does not infer
  isolation. Do not assume `async` moves CPU work off the main actor. Measure expensive work, move it to an
  appropriate isolated service, and send safe values across isolation boundaries.
- Prefer `.task(id:)` for work tied to a view and `async let` or task groups for scoped parallel work. For a task
  created by an action, give its owner a cancellation strategy. Cancellation is cooperative: handle a cancelled
  sleep or request, check cancellation before publishing a result, and revalidate assumptions after `await`. Do not
  use detached tasks or unchecked sendability to silence isolation errors. `LoadingMetricsTests` checks both the
  completed and cancelled skeleton delay (`Tests/OuroHXTests/ComponentTests.swift`).

## Motion and interaction

- Motion must explain a change, maintain context or acknowledge an action. Instant keyboard input and its usable
  result must not wait for an animation. Move a container and its content together; do not use completion as the
  only path to a committed action.
- Open a sheet, alert, cover, popover or permission question only from something the person pressed, never from
  `onAppear`, `task`, a launch, a timer or data arriving. Put news and tips where they matter instead: core's
  [things open when asked](https://github.com/ourostack/ouro-ui-core/blob/main/standard/hx/opens-when-asked.md).
- Choose an existing role from `OuroMotion` and the released `OuroTokens.Duration` and `OuroTokens.Ease` rather
  than introducing per-view timing values. `OuroMotion.step` exposes choices for tests
  (`Tests/OuroHXTests/MotionAndHapticsTests.swift`). The existing native spring roles are platform choices, not
  newly released shared spring presets: core's draft says additional shared presets require web-first release and
  parity. Do not describe a native spring as identical to a CSS curve.
- Track a drag directly, without easing the finger's position; use the release position and velocity to settle.
  Retarget from the current visible state and test reversal and interruption. Choose an appropriate existing
  `OuroMotion` spring where it fits; a new cross-platform spring begins in core, not a local token.
- Read `accessibilityReduceMotion` or use the Ouro helpers. Remove travel, scale and bounce under Reduce Motion;
  an immediate result or a restrained opacity change must preserve the same content, focus and action. A fade
  applied to an offset or scale does **not** make that movement accessible: choose the reduced geometry too.
  Test settings changing while a view is present as well as the initial setting.

## Accessibility and performance

- Prefer semantic controls (`Button`, `Toggle`, text fields) to a gesture on a decorative view. Give controls
  meaningful labels, values, traits and hints where needed; hide decoration, preserve focus, and make the same
  action available to VoiceOver and keyboard users. Check large Dynamic Type, narrow windows, light and dark,
  Increase Contrast and touch targets. Component palette and claim tests and the gallery accessibility audits
  are described in [AGENTS.md](../../AGENTS.md#components).
- Name every control in words a person can say, by core's accessible-name rule (`name.well-formed`). Ouro's components check their names where they are built; check a control of your own the same way with `OuroAccessibleName.check(_:visible:as:)`, and build a button that shows only an icon with `OuroButton(name:…)`.
- Keep repeated body evaluation cheap: avoid synchronous I/O, decoding and costly sorting in `body`; compute or
  cache at an appropriate model boundary. Use stable IDs and lazy containers for genuinely large collections.
  Measure on the target renderer with Instruments and `FeelHitches`; do not assume a modifier is cheap or
  compositor-backed. Prefer opacity and transforms for motion, then verify the rendered result and clipping.
- Run the relevant component claims, snapshots and gallery UI tests for component changes. In apps, run Ouro Feel
  on every primary screen and supported posture. Use its film and stillness checks for the behavior they actually
  sample, and inspect interruption, keyboard immediacy, reduced motion and visual quality separately where no
  check proves them. Never raise a budget or skip a failing test to make the change pass.

## Prior art

Borrowed ideas, expressed for Ouro's package and toolchain: [write-swift](https://github.com/emilkowalski/skills/blob/f2a50de0df80919bea4a498af1c7d2b38bce5ebf/skills/write-swift/SKILL.md)
(MIT), especially value modeling, actor isolation, structured tasks, cancellation and measurement. Its generic
library naming and toolchain defaults do not override Ouro's names, deployment floors or package settings.
