# OuroApp

`OuroApp` runs an app whose behaviour is shared code. You write the rules once and compile them for each platform; on Apple, `OuroApp` tells them what happened, shows the screen they give back and does the work they ask for.

**It's a preview.** Its API can change in any release until an app has shipped with it on iPhone, Android and the web.

Use it when separate copies of the rules would have to agree exactly, such as merging a log between phones. An app on one platform, or one with few rules, is simpler with [Ouro HX's components](../../README.md) alone.

The rules every platform's host follows are core's [app-host.md](https://github.com/ourostack/ouro-ui-core/blob/main/standard/hx/app-host.md). Why Apple's is built the way it is: [the decision](../decisions/2026-12-29-ouro-app.md).

## Start

Link the `OuroApp` product. Then make one host for the whole app and show it:

```swift
import OuroApp

@main struct ListApp: App {
    @State private var host = Self.makeHost()

    var body: some Scene {
        WindowGroup {
            OuroApp(host) { screen in
                ListScreen(screen: screen)
            } fallback: { page in
                FallbackPage(page: page)
            }
        }
    }

    private static func makeHost() -> OuroAppHost {
        let store = OuroAppStore(folder: .applicationSupportDirectory.appending(path: "List"), keychainService: "com.example.list")
        let brain = ListBrain()
        return OuroAppHost(store: store, rules: ListRules()) { await brain.reply(to: $0) }
    }
}
```

[`Examples/OuroAppExample`](../../Examples/OuroAppExample) is this app whole: a shopping list that adds, asks before it deletes, saves, and opens again as it was.

You give the host four things:

- **The shared code**, one async function that takes an `OuroAppMessage` and gives an `OuroAppReply`. It gets one message at a time, away from the main thread. If it comes from another language, `OuroAppReply(json:)` reads core's JSON.
- **A store**, where it saves.
- **Rules** (`OuroAppScreenRules`): which parts may be on the screen, and what a person can do to each. A screen that breaks them isn't drawn, and the one before stays.
- **Views**: one that draws the screen, and one for when it can't show.

`OuroApp` doesn't draw the parts itself yet. Ouro's own screen parts are [#777](https://github.com/ourostack/ouro-ui-apple/issues/777).

## What the shared code does

It answers `.start` by reading what it saved, and answers every later message with whatever changed: a new screen, jobs, words for a screen reader. `.start` can come again, so forget everything when it does.

| Job | What it does | It's stopped after |
|---|---|---|
| `.request` | Calls a server | 30 seconds |
| `.fileRead`, `.fileWrite`, `.fileDelete` | A file in the store | 10 seconds |
| `.settingRead`, `.settingWrite` | A small value | 5 seconds |
| `.keyRead`, `.keyWrite` | A secret in the Keychain | 5 seconds |
| `.random` | Random bytes, up to 65,536 | 1 second |
| `.action` | One of your app's actions | 30 seconds, or what you say |
| `.app` | Your own kind, named `App.` and a word | 30 seconds, or what you say |

Every job is answered once. A failed one says why (`OuroAppFailure`). Tell the person when a save fails; and when a file can't be read, don't save over it.

You add actions and kinds of your own:

```swift
var jobs = OuroAppJobs()
jobs.kind("App.Photo", limit: .seconds(60)) { input in try await camera.photo(input) }
```

## Nothing is lost

- **A save is whole or it didn't happen**, even when the app is killed in the middle of it.
- **A link or a push is kept** until the shared code names it in `errandsDone` and its saves have landed. It can come twice, with the same id.
- **One process at a time has the store.** A push extension gives the same folder in the app group and calls `store.leaveErrand(_:)`; the app gets it at once if it's running, or when it opens.
- **The store is let go of before iOS suspends the app**, because iOS ends an app that still holds a lock in an app group.

## When the screen can't show

Your fallback page gets the reason:

| Reason | What to say |
|---|---|
| `.storeInUse` | Another copy of the app is open. `page.carryOn` carries on here instead. |
| `.version` | The app needs an update. |
| `.brainStopped` | Something went wrong. Opening the app again starts afresh. |
| `.badStarts` | It went wrong twice in a row, soon after starting. Opening it again tries once more; say how to get help. |

Shared code that hasn't answered in 10 seconds has stopped. A crash in it is a crash of the app, so the host counts each start in the store beforehand. After one that stops within a minute, links and pushes wait until the next has proved good, and one that two starts stopped with waits for an update of the app.

`report:` gives you what went wrong, in words, for your error reports.

## Pushes and work in the back

Give a push to `host.push(_:)`; it opens the host if no screen has. For other work in the back, call `host.open(inBack: true)`. `OuroApp` passes on the links SwiftUI gives it.
