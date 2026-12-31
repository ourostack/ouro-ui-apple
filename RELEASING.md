# Releasing

**Releases go out by themselves.** Merge your pull request and stop there. Don't hold a merge for a release, start one or tag one.

When CI ends on `main`, [`release.yml`](.github/workflows/release.yml) looks for the newest commit whose own run passed. If something
apps get has changed since the last release, it:

1. takes the log of the component claims on iOS 27 from that run ([`ios27-claims.yml`](.github/workflows/ios27-claims.yml)). CI's other
   jobs prove them on iOS 26 only, and iOS 27 is what people run. If that run has no passed claims, the release runs them first.
2. tags the commit and publishes it, with the merged pull requests as its notes and the claims' log attached.
3. starts [`xray-apps.yml`](.github/workflows/xray-apps.yml) and [`see-it-working.yml`](.github/workflows/see-it-working.yml), and
   merges the new install line (`exact:`) into the README and `docs/ouro-feel/README.md`.

The site ([ui.ouroboros.bot](https://ui.ouroboros.bot)) and the apps follow by themselves, through
[`kit-pin.yml`](https://github.com/ourostack/ouro-ui/blob/main/.github/workflows/kit-pin.yml) and
[Ouro Current](https://github.com/ourostack/ouro-ui/blob/main/scripts/current/README.md) in ourostack/ouro-ui.

## What to know

- **A merge never disturbs a release.** A push doesn't cancel a run on `main` that has started, and the release is the commit that
  passed, however much has merged since.
- **Don't cancel a started run on `main` to make room.** Until the next one ends, nothing can be released. If it must go, start it again
  afterwards with `gh run rerun <run id>`. One kind may go for good: a run that has failed on the code itself, once the fix is
  merged and the run waiting behind it contains that fix. Look at the waiting run's commit first: if it's an older one, that one
  starts and fails the same way. A run that failed on a broken runner doesn't count, because a rerun can still pass.
- **A failed run on `main` winds itself down.** Once a job has failed, each Mac job that starts after it ends at once, red, with
  "Not run: this main run had already failed". Jobs already testing finish. Then, if a newer push is waiting, the run is
  cancelled within about two minutes, so jobs still queued for a Mac don't hold the fix back
  ([`scripts/ci-stop-failed-run.py`](scripts/ci-stop-failed-run.py)). GitHub shows such a run as cancelled, but it failed: read the
  job that failed first. The ones that say "Not run" tested nothing.
- **The version follows what changed** ([`scripts/next-release.py`](scripts/next-release.py)): new public API makes a minor release, a
  pull request titled `Breaking:` a major one, and anything else a patch. It can't see a new requirement in a public protocol, which
  breaks the apps that adopt it, so title that `Breaking:`.
- **A README, test or example alone releases nothing.** `SHIPPED` in the same script lists what counts.
- **Its notes are the pull requests' titles,** so write a title an app's builder can understand. To say more, such as an upgrade step,
  edit the release afterwards (`gh release edit vX.Y.Z --notes-file <notes>`).

## When one doesn't go out

An issue titled "An Ouro UI for Apple release didn't go out by itself" says why. It opens when a step fails, or when merged work has waited
12 hours without a commit to release. It closes when a release goes out.

- A claim that failed is a bug: fix it on `main`, and the next passed commit is released.
- If the Mac or the network failed, start the failed jobs again: `gh run rerun <run id> --failed`. It carries on where the release stopped.
- Claims that failed twice in the Release workflow on a commit aren't tried on it again by themselves. `gh workflow run release.yml` tries once more.
- A version tag with no release stops the next one: publish it, or delete the tag.
- If `X-ray our apps` fails after a release and no open issue has the cause, file it before you rerun anything.

To start a release without waiting for CI to end: `gh workflow run release.yml`. It keeps every check.

A tag pushed by hand still has to pass the [release gate](.github/workflows/release-gate.yml), which takes back a tag on a commit whose
own CI run on `main` didn't pass. Such a release needs the claims' log attached and the README's install line moved by hand.

## The claims on your own Mac

On a Mac with Xcode 27 and an iOS 27 runtime, from a clean checkout. To use another Xcode, set `DEVELOPER_DIR` (never `xcode-select`).

```sh
udid=$(xcrun simctl create ouro-hx-ios27 "iPhone 17 Pro" com.apple.CoreSimulator.SimRuntime.iOS-27-2)
sh scripts/ios27-claims.sh "$udid" .build/ios27-claims.txt
xcrun simctl delete "$udid"
```

When GitHub's free image ships Xcode 27 with an iOS 27 runtime, move the claims into the gallery job on `macos-26` and drop them from
`release.yml`.
