---
name: ouro-swiftui
description: Write or review SwiftUI for Ouro UI on Apple platforms, including state, concurrency, motion, accessibility and performance.
---

# Write SwiftUI for Ouro

1. Read [the SwiftUI guide](README.md), [AGENTS.md](../../AGENTS.md), the relevant existing component and its tests,
   and core's [component claims](https://github.com/ourostack/ouro-ui-core/blob/main/standard/hx/components.md).
   Check core's [motion and craft work](https://github.com/ourostack/ouro-ui-core/pull/154) for its current status.
2. Choose the existing Ouro component and released tokens where they fit. Make state ownership and stable identity
   explicit; keep UI mutations main-actor isolated and view-lifetime work cancellable. Recheck state after suspension.
   Push a page through a small view that reads nothing from the environment, not even the app's model, so the page can't
   freeze as it opens.
3. Give motion a purpose. Use Ouro motion roles, track gestures directly and test retargeting. Check keyboard
   immediacy and Reduce Motion, including geometry and a setting change during an interaction.
4. Exercise semantic controls with VoiceOver, keyboard, large text, narrow windows and contrast settings. Measure
   rendering and use the applicable Ouro Feel checks; distinguish measured coverage from manual review.
5. Add a regression test for behavior changed and run the checks required by AGENTS.md. Report failures, missing
   platform access and existing deviations rather than claiming an unrun check passed.
