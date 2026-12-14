# ``OuroHXTesting``

Test helpers for apps that use Ouro HX: snapshots, accessibility audits and the iPhone Duo hinge.

## Overview

- ``OuroSnapshot`` renders a view in light, dark and increased contrast and compares it with a recorded PNG. Set
  `OURO_SNAPSHOT_RECORD=1` to record. It does not need XCTest.
- `XCUIApplication.ouroAccessibilityAudit(for:knownIssues:)` runs Xcode's accessibility audit and fails on every issue
  you have not named. On iOS it waits for a system notification's banner to leave before it reads the screen.
- ``OuroHXClaims`` is ouro-ui-core's HX component claim set (`components.claims.json`, vendored by hash): what every
  component promises, and how each platform proves it.
- ``OuroSameTree`` is ouro-ui-core's theme rule (`theme.same-tree`): read a screen's accessibility tree under each of
  core's 14 settings (every theme in light and dark, then Pearl with increased contrast in both) and it says, in core's
  words, where a reading differs from Pearl in light's. It ports core's `src/same-tree.mts` and passes core's cases; the
  gallery's `testEveryPageReadsTheSameTreeInEveryTheme` runs it on every component page.
- ``OuroDuoHinge`` folds and opens the iPhone Duo simulator from a UI test. A Mac job runs
  `swift run ouro-devicehub serve "$DIR"` and the test gets `TEST_RUNNER_OURO_DUO_POSTURE_DIR=$DIR`.

Credit: the Duo request files are Spoonjoy's `DuoHinge`; `ouro-devicehub` is the `devicehub.swift` that Spoonjoy and
Gatefold each carried.

## Topics

- ``OuroSnapshot``
- ``OuroHXClaims``
- ``OuroSameTree``
- ``OuroDuoHinge``
