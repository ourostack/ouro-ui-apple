# 2026-12-22: Two simulators walk an app's first run together

Status: accepted.

## Context

Poopalz asked for notifications only after two people had already paired, so the first person's phone had no push token
when the second one joined, and no push came. Every single-phone test passed. The gap shows only when two phones walk
the first run together.

## Decision

1. **One runner, two UI tests at once.** `scripts/two-phones.py` creates two simulators, builds once, starts the app's
   backend, and runs phone A's test and phone B's as two `xcodebuild test-without-building` processes. It passes only
   when both results hold a passed test, no failure and no skip.
2. **The phones talk through files.** `OuroPhoneSignals` writes one file per signal in a folder both test runs can read,
   as the Duo hinge's requests do (`OuroDuoRequests`). The runner writes `<phone>.ended`, so a phone never waits out its
   whole timeout for one that has already failed.
3. **Real pushes come from a physical Mac; a hosted walk says it checked none.** Measured on 2026-12-22 with one app,
   built on `macos-26`, signed to run locally with `aps-environment`:

   | Host | Result |
   | --- | --- |
   | `macos-26` (virtual) | No token and no error in 180 s ([run](https://github.com/ourostack/ouro-ui-apple/actions/runs/51162542598)). The simulator's `apsd` reaches `courier.sandbox.push.apple.com`, then logs `Could not get certificate from simulator … MobileActivation … Code=-25 "Client is not supported."` ([run](https://github.com/ourostack/ouro-ui-apple/actions/runs/51166686190)) |
   | `xcode-27` (virtual, `kern.hv_vmm_present: 1`) | The same `apsd` error ([run](https://github.com/ourostack/ouro-ui-apple/actions/runs/51173161547)). Only the daemon was checked here, not an app |
   | A physical M1 Pro, iOS 27.2 simulator | A token, and APNs answered a push to it with 200. Later a whole Poopalz walk passed there, with one phone and a script: phone A saw both of its pushes ([commit status](https://github.com/ourostack/poopalz/commit/87a3791a48ecb565385e25848f2c27b1c2217107)). No walk with two simulators has passed with real pushes |

   So `--push` refuses a virtual machine, a walk without it reports "Pushes: not checked", and a test reads
   `OuroPhone.getsPushes`. `--status` puts a physical Mac's result on the commit, so a pull request can require it
   without a self-hosted runner. The walk is started by hand on a commit someone has read, and `--push` refuses to run in
   GitHub Actions, because a pull request to a public repository could otherwise run its code on that Mac. A `--push` walk
   in which no phone saw a push fails. This repository allows no self-hosted runner, either (AGENTS.md).
4. **On a Mac of someone's own, it touches only its two simulators.** `ci-simulator.py` restarted CoreSimulator
   when `simctl` hung, which ends every other session's simulators. A walk did that on a shared Mac on 2026-12-22, so it
   no longer restarts anything. However a walk ends, it first ends
   every process it started, then deletes its two simulators by UDID. There is no lock: each walk
   has its own simulators, output folder and backend ports, and waits for the Mac to settle before it boots one.
   A hosted runner boots them one at a time too. Booting both while it built was tried first: two walks passed, then one
   [ran out of time launching the app](https://github.com/ourostack/ouro-ui-apple/actions/runs/51208332791) and one
   [never booted phone A](https://github.com/ourostack/ouro-ui-apple/actions/runs/51209627263), on its 3 cores.
   After that, most hosted walks passed, but some still started their tests with the load in the hundreds, and failed on a
   tap that [timed out](https://github.com/ourostack/ouro-ui-apple/actions/runs/51222960547) or an app that
   [never launched](https://github.com/ourostack/poopalz/actions/runs/51250875469). The load is a new iPhone's first-day
   work: indexing, photo analysis, widgets. So a hosted walk removes those jobs with `launchctl bootout` once each phone is
   up, and waits for the load to fall under 10 per core. Without an app, that left the load at 10 after 5 minutes, against 381
   [with the jobs left on](https://github.com/ourostack/ouro-ui-apple/actions/runs/51250816441). The first
   [three walks](https://github.com/ourostack/ouro-ui-apple/actions/runs/51259125729) with it passed, each starting its
   tests at about 29, and took 18 to 26 minutes. Two things made up most of that
   ([#388](https://github.com/ourostack/ouro-ui-apple/issues/388)). The load is an average that fades, so it stays over the
   limit for more than 2 minutes after the work has ended; the walk now works out how many threads are waiting at that moment, and
   does so after both phones, not before phone B as well, which
   [saved nothing](https://github.com/ourostack/ouro-ui-apple/actions/runs/51297938291). It must be low twice in a row, since
   one count can catch a lull. And the push daemon, which can't get a certificate on a virtual machine, retries without a
   pause: [without it](https://github.com/ourostack/ouro-ui-apple/actions/runs/51303712133) a simulator logged about 13,000
   lines a minute instead of 130,000. No push can arrive there, so a hosted walk removes the daemon too, unless
   `keep-jobs` names it. The app isn't told: with the daemon it got neither a token nor an error in 180 s, and without it neither
   in the 4 s the fixture was watched after Allow. The first
   [three walks](https://github.com/ourostack/ouro-ui-apple/actions/runs/51311425321) with both changes took 12 to 17 minutes.
   On `main` the fixture also walks with Xcode 27.2 on iOS 27, when a push changes the walk's own files: both what a new
   iPhone does on its first day and the push daemon's name can change with iOS. It fails if either phone runs an older one.
   If a walk still starts overloaded, its result says so. Tried and left out: `simctl boot --disabledJob`, which
   [does nothing](https://github.com/ourostack/ouro-ui-apple/actions/runs/51234821464), and removing the jobs earlier or
   copying a quiet phone, which were [no clear gain](https://github.com/ourostack/ouro-ui-apple/actions/runs/51256592073).
   Prior art: [Gatefold's CI](https://github.com/ourostack/gatefold/blob/main/scripts/ci-simulator.py) removes them the same way.
   The backend starts before either phone: on a shared Mac still busy from booting two, one took over 2 minutes to answer.
   A Mac with its own rules for booting simulators can give the walk a program to boot them with (`--boot-command`).
5. **The backend's secrets reach only the backend.** They come in `OURO_BACKEND_ENV`, leave the runner's environment
   before the build starts, and are taken out of the backend's log before it is uploaded.
6. **One phone and a script is a lesser check, and says so.** On a shared Mac two simulators were too much for everyone
   else on it. There `--b-command` lets a program play phone B through the backend while phone A gets the real pushes. The
   report and the commit status say "One phone", since phone B's screens were never used. The hosted walk still uses both.
7. **Taps wait for the screen to hold still.** iOS drops a tap made while a screen or sheet is moving, which failed two
   Poopalz walks. `OuroPhone.tap`, `focus` and `type` wait until a control is in the same place twice in a row.

## Prior art

- **Borrow:** [Mussel](https://github.com/UrbanCompass/Mussel) drives pushes from a UI test and reads the banner in
  SpringBoard. This reads the banner the same way, but Mussel's push is a local one, so it can't show that APNs delivers.
- **Watch:** [Apple Developer Forums 796868](https://developer.apple.com/forums/thread/796868) and
  [actions/runner-images#12747](https://github.com/actions/runner-images/issues/12747) report the same missing token on
  hosted arm64 runners. GitHub closed the second as an external problem for Apple to fix. If Apple does, let the hosted walk take pushes, and keep the push daemon there.
- **Ignore:** `xcrun simctl push` puts a payload on a simulator without APNs, so it passes when the app has no token,
  which is the bug this exists to catch.
- **Ignore:** [Appium's XCUITest driver](https://github.com/appium/appium-xcuitest-driver) is another way to drive
  several devices. It would bring a second UI test stack beside the XCUITests every app already has.
