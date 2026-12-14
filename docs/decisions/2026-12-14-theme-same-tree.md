# 2026-12-14: The gallery proves a theme never changes the accessibility tree

Status: accepted. Apple's side of ouro-ui-core's
[2026-12-13: a theme never changes the accessibility tree](https://github.com/ourostack/ouro-ui-core/blob/main/docs/decisions/2026-12-13-theme-same-tree.md)
(#311).

## Context

Core's theme rule ([`standard/hx/same-tree.md`](https://github.com/ourostack/ouro-ui-core/blob/main/standard/hx/same-tree.md),
the claim `theme.same-tree`, ourostack/ouro-ui-core#202) says that in every theme, in light and in dark, and with
increased contrast, each component reads the same accessibility tree: the same roles, names, states, actions and focus
order, node for node. Core ships the comparison (`src/same-tree.mts`) and its cases (`standard/hx/same-tree.cases.json`);
each kit reads its own components' trees under core's 14 settings and compares them. Until this change, core's
`checks.apple` for the claim said Apple didn't check it.

## Decision

1. **Port the comparison, and pass core's cases.** `OuroSameTree` (`Sources/OuroHXTesting/OuroSameTree.swift`) is
   `src/same-tree.mts` in Swift, down to its sentences: names are quoted as `JSON.stringify` quotes them, and states
   and extra settings are sorted by UTF-16 code unit, as JavaScript's `sort()` sorts them. The cases are vendored as
   `Tests/OuroHXTests/Specs/same-tree.cases.json`. No core release has them yet (v1.14.10 is the latest, and #202 merged
   after it), so `core-provenance.json` pins them at the commit that merged #202, until a release tag holds them.
   `SameTreeTests` runs every case and ports core's tests.
2. **Read the running gallery, one launch per page.** `testEveryPageReadsTheSameTreeInEveryTheme` launches each
   component page once with `-settings 1`, then switches the page through core's 14 settings (`GallerySetting`) by
   posting a Darwin notification for each, rather than launching it 308 times (22 pages, 14 settings). The gallery
   sets the theme with `.ouroTheme`, and Dark Mode and Increase Contrast as the system does, for the whole window
   scene (`traitOverrides.userInterfaceStyle` and `traitOverrides.accessibilityContrast`), which SwiftUI reads as
   `colorScheme` and `colorSchemeContrast`. Not with `.preferredColorScheme`, which sets "the nearest enclosing
   presentation, like a popover, a sheet, or a window"
   ([SwiftUI's documentation](https://developer.apple.com/documentation/swiftui/view/preferredcolorscheme(_:))): the
   sheet page's open sheet is a presentation of its own, and in a local run it stayed light under every dark setting.
   A `GallerySettingMarker` in the page's header, and one in that sheet, shows the setting as it reads it from its
   environment (only with `-settings 1`). The test reads a page once every marker shows the setting and two readings
   0.3 s apart agree.
3. **Read what VoiceOver gets, in XCUITest's words.** From one snapshot of the app: an element's type is its role,
   its label its name, and UIKit's traits, selected, not enabled, value and placeholder its states. Its custom actions
   are its actions, in order. Each accessibility element that isn't inside another is numbered in the order the tree
   lists it, as its place in the focus order: VoiceOver never moves into an element. The gallery's own chrome
   (identifiers starting `gallery.`), scroll bars and the keyboard are left out.
4. **Read custom actions through XCUITest's private attributes, and fail when they're gone.** XCUITest has no public
   API for an element's custom actions or for whether it is an accessibility element. The reader asks XCUITest's
   accessibility client for `XC_kAXXCAttributeCustomActions` and `XC_kAXXCAttributeIsElement`. When a later Xcode
   drops the client, the reader throws with the fix. When it stops reporting either attribute, the test fails with the
   fix, because every page has a node VoiceOver moves to and the toasts page's stack offers Show all as a custom
   action. Each page's line in the log counts both (`2 VoiceOver stops, 1 with custom actions`).
5. **Name the proof before the claim set holds the claim.** The vendored claim set (0.9.0) has no `theme.same-tree`.
   `ClaimCoverageTests.ahead` names both tests until a claim set that holds it is vendored, and fails then until they
   move into `proofs`.

## Prior art

Checked 2026-12-14.

| Prior art | Verdict | What we take |
|---|---|---|
| Core's comparison, [`src/same-tree.mts`](https://github.com/ourostack/ouro-ui-core/blob/main/src/same-tree.mts), and its cases | adopt | Ported line for line; the cases are vendored by hash |
| [cashapp/AccessibilitySnapshot](https://github.com/cashapp/AccessibilitySnapshot) | borrow | The reading: label, value, traits and custom actions in VoiceOver's order. Not its parser: it runs in a hosted unit test and would add a dependency to the package, where XCUITest reads the tree the running app hands VoiceOver |
| [appium/WebDriverAgent `XCTestPrivateSymbols.m`](https://github.com/appium/WebDriverAgent/blob/master/WebDriverAgentLib/Utilities/XCTestPrivateSymbols.m) | adopt | The attribute names `XC_kAXXCAttributeCustomActions` and `XC_kAXXCAttributeIsElement`, which Appium reads the same way |
| [`XCUIApplication.performAccessibilityAudit`](https://developer.apple.com/documentation/xctest/xcuiapplication/performaccessibilityaudit(for:_:)) | ignore | It audits one screen under one setting and compares nothing across settings; the gallery already runs it |
| Web's reading of each case under every setting ([ourostack/ouro-ui#6195](https://github.com/ourostack/ouro-ui/issues/6195)), Windows' ([ourostack/ouro-ui-windows#97](https://github.com/ourostack/ouro-ui-windows/issues/97)) and Android's ([ourostack/ouro-ui-android#104](https://github.com/ourostack/ouro-ui-android/issues/104)) | watch | The same rule on the other platforms, from core's `checks` |

## Consequences

- A component that picks a view, its words, role, states, actions or focus order by the theme, the colour scheme or
  the contrast setting fails the gallery test with core's sentence, and the page's readings are attached to the
  result bundle.
- The test runs in gallery shard 3 (`scripts/ui-shards.py`).
- When a core release carries the cases and claim set 0.10.0: pin the cases at its tag, vendor the claim set, and move
  `theme.same-tree` from `ClaimCoverageTests.ahead` into `proofs`.
