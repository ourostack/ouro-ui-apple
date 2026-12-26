# Releasing

Releases are tags `vX.Y.Z` on `main`, published as GitHub releases.

1. Merge everything for the release through pull requests, and wait for `main`'s CI to pass, the `xcode-27`
   jobs included. `main` runs CI for one commit at a time, and a newer merge replaces a commit still waiting, so its run
   shows as cancelled. Release the newest commit that passed. To release a replaced commit instead, rerun its run
   (`gh run rerun <run id>`): nothing replaces a rerun.
2. **Run the component claims on iOS 27, locally.** CI proves them on iOS 26 only: the free `macos-26` image has
   Xcode 26.6, whose newest simulator runtime is iOS 26.5, and the `xcode-27` runner's jobs on `main`
   don't include these claims (README, CI). iOS 27 is what people run, so this step is required. On a Mac with Xcode 27 and an iOS 27
   runtime, from a clean checkout of the commit you will tag:

   ```sh
   udid=$(xcrun simctl create ouro-hx-ios27 "iPhone 17 Pro" com.apple.CoreSimulator.SimRuntime.iOS-27-2)
   sh scripts/ios27-claims.sh "$udid" .build/ios27-claims-vX.Y.Z.txt
   xcrun simctl delete "$udid"
   ```

   It refuses a checkout with changes. To use another Xcode, set `DEVELOPER_DIR` (never `xcode-select`). Every claim
   must pass. A failure is a bug to fix before the tag, not something to rerun past.

   Without a quiet Mac with Xcode 27 (a loaded machine stalls the test runner before any claim runs), run the same
   script on the `xcode-27` runner (iOS 27.2, Xcode 27.2), and use its log:

   ```sh
   gh workflow run ios27-claims.yml -f ref=<commit>
   gh run download <run id> -n ios27-claims -D .build   # .build/ios27-claims.txt, attached in step 3
   ```
   macOS jobs run only on `main`, never on a pull request, so the `Release gate` workflow (`scripts/release-gate.sh`) requires CI's push run on `main` to have passed for the exact tagged commit. A tag on an unproven commit is deleted, and a release published on one goes back to a draft. A red `main` is reverted by ourostack/.github's central auto-revert.
3. Check the next free tag (`git ls-remote --tags origin`), then tag and publish:

   ```sh
   git tag -a vX.Y.Z -m "vX.Y.Z: <one line>" <commit>
   git push origin vX.Y.Z
   gh release create vX.Y.Z --title vX.Y.Z --notes-file <notes> --verify-tag
   gh release upload vX.Y.Z .build/ios27-claims-vX.Y.Z.txt
   ```

   The log, attached to the release, names the commit, the Xcode and the runtime it ran on.
4. Set the install line (`exact:`) in the README and in `docs/ouro-feel/README.md` to the new tag. ui.ouroboros.bot states this version too, and its `Apple release` check (ourostack/ouro-ui, `scripts/apple-release.mjs`) fails until the site's Apple pages and Platforms pages name the new tag.
5. Wait for the release's `X-ray our apps` run to pass (`xray-apps.yml`, which runs only on releases). CI does not run again for a tag or a release. A failure with no open issue is a bug: file it before anything is rerun.

When GitHub's free image ships Xcode 27 with an iOS 27 runtime, move this step into the gallery job on `macos-26`
and drop it from here.
