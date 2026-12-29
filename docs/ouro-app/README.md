# OuroApp

`OuroApp` runs an app whose behaviour is shared code. You write what the app does once and compile it for each platform. On Apple, `OuroApp` tells that code what happened, shows the screen it gives back and does the work it asks for.

**It's a preview.** Its API can change in any release until an app has shipped with it on iPhone, Android and the web.

Use it when separate copies of the behaviour would have to agree exactly, such as merging a log between phones. An app on one platform, or one that does little, is simpler with [Ouro HX's components](../../README.md) alone.

This guide calls two things by short names: the **host** is the part of `OuroApp` that runs your shared code, and an **errand** is something left for that code to do later.

What every platform's host must do is in core's [app-host.md](https://github.com/ourostack/ouro-ui-core/blob/main/standard/hx/app-host.md). Why Apple's is built the way it is: [the decision](../decisions/2026-12-29-ouro-app.md).

## Start

Link the `OuroApp` product. Then make one host for the whole app and show it:

```swift
import OuroApp
import SwiftUI

@main struct ListApp: App {
    static let host = makeHost()

    var body: some Scene {
        WindowGroup {
            OuroApp(Self.host) { screen in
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

`ListBrain`, `ListRules`, `ListScreen` and `FallbackPage` are yours, and the sections below say what each does. [`Examples/OuroAppExample`](../../Examples/OuroAppExample) has them all: a shopping list that adds, asks before it deletes, saves, and opens again as it was.

`OuroAppHost` also takes `jobs:`, the work your app adds, and `report:`, which gets what went wrong in words for your error reports.

## The shared code

It's one async function that takes an `OuroAppMessage` and gives an `OuroAppReply`. It gets one message at a time, away from the main thread. This one keeps a counter:

```swift
import Foundation
import OuroA2UI
import OuroApp

actor CountBrain {
    private var count: Int64 = 0
    private var saves = 0

    func reply(to message: OuroAppMessage) -> OuroAppReply {
        switch message.content {
        case .start:
            count = 0
            return OuroAppReply(jobs: [OuroAppJob(id: "read", .settingRead(key: "count"))])
        case .answer("read", let answer):
            count = answer.value?.integer ?? 0
            return OuroAppReply(tree: tree)
        case .event(let event) where event.name == "press":
            count += 1
            saves += 1
            return OuroAppReply(tree: tree, jobs: [OuroAppJob(id: "save-\(saves)", .settingWrite(key: "count", .integer(count)))])
        case .errand(let id, _):
            return OuroAppReply(errandsDone: [id])
        default:
            return OuroAppReply()
        }
    }

    private var tree: ComposedNode {
        ComposedNode(id: "count", component: "App.Counter", props: ["words": .string("\(count)")], children: [])
    }
}
```

It leaves out three things yours needs, and the example does them all:

- A press can come before the `read` answer. Keep it until then, or it saves over a count nobody has read.
- When the saved value can't be read, for any reason but `missing`, don't save over it.
- Tell the person when a save fails.

| Message | When it comes |
|---|---|
| `.start` | First, and again whenever what the code knows may be out of date. Forget everything and read what you saved. |
| `.event` | A person did something to a part of the screen. |
| `.answer` | A job ended. |
| `.wake` | The time you asked for in `wakeAt` came. |
| `.errand` | Something was left to do. Name its id in `errandsDone` when it's finished with. |
| `.device` | A link, a push, or a change of network, time zone, language, text size or motion. |
| `.life` | The app came to the front, went to the background, or is closing. |

A reply holds only what changed: a new screen, jobs, a part to focus, words for a screen reader. Three things to know:

- **The screen is blank until the first `tree`.** If reading what you saved can take long, answer `.start` with one that says so.
- **`wakeAt` is the exception to "only what changed".** A reply without it cancels the wake, so give it in every reply until it comes. It comes only while the app runs: for a reminder, schedule a local notification.
- **A job's id is never used twice** before the next `.start`.

Shared code in another language reads `message.json()` and answers with `OuroAppReply(json:)`. Both are core's JSON.

## Jobs

| Job | What it does | It fails with `timed-out` after |
|---|---|---|
| `.request` | Calls a server | 30 seconds |
| `.fileRead`, `.fileWrite`, `.fileDelete` | A file in the store | 10 seconds |
| `.settingRead`, `.settingWrite` | A small value | 5 seconds |
| `.keyRead`, `.keyWrite` | A secret in the Keychain | 5 seconds |
| `.random` | Random bytes, up to 65,536 | 1 second |
| `.action` | Something your app does for people on every platform, by the same name | 30 seconds, or what you say |
| `.app` | A kind of your own, named `App.` and a word, such as a camera | 30 seconds, or what you say |

Every job is answered once, except one that uses an id again. A failed one says why (`OuroAppFailure`).

- **When a file can't be read, don't save over it.** Only `missing` means there is none.
- **A request answers with `status`, `headers` and `body`, whatever the status.** A 500 is `.ok` with `status` 500. `.failed` means there's no whole answer, or the address can't be used.
- **The host sends a request once.** To try again, your shared code asks again with the same `retryableAs:` id, so that the server can drop a repeat.

You add actions and kinds of your own, and give them to the host as `jobs:`. When the time is up the task is cancelled, so work that ignores cancelling runs on.

```swift
var jobs = OuroAppJobs()
jobs.kind("App.Photo", limit: .seconds(60)) { input in try await camera.photo(input) }
```

## The screen

`OuroApp` doesn't draw the parts itself yet. Ouro's own screen parts are [#777](https://github.com/ourostack/ouro-ui-apple/issues/777). Until then you give it a view that draws the tree, and rules that say what the tree may hold:

```swift
struct CountRules: OuroAppScreenRules {
    func problems(in tree: ComposedNode) -> [String] {
        tree.component == "App.Counter" ? [] : ["\(tree.component) isn't a part of this app"]
    }

    func problems(with event: OuroAppEvent, on tree: ComposedNode, drawn: ComposedNode) -> [String] {
        event.id == tree.id && event.name == "press" ? [] : ["\(event.id) can't be pressed"]
    }
}

struct CountScreen: View {
    let screen: OuroAppScreen

    var body: some View {
        Button(screen.tree.props["words"]?.string ?? "") { screen.send(OuroAppEvent(id: screen.tree.id, "press")) }
    }
}
```

A tree with a problem isn't drawn, and the screen before it stays. An event with one never reaches the shared code. `tree` is the screen as it is now and `drawn` is the one the person was looking at, so your rules can compare them: then a "Delete" pressed for one question can't answer the next. `ListRules` in the example does.

`screen.refusals` counts each part's refused events: when a field's number changes, put the person's words back. `screen.focus` is where the shared code wants focus.

A tree's `props` are `A2UIJSON`, from `OuroA2UI`. Everything in a message is `OuroAppValue`, which keeps whole numbers exact.

## When the screen can't show

Your fallback page gets the reason:

| Reason | What to say |
|---|---|
| `.storeInUse` | The app is open somewhere else. When `page.carryOn` is there, offer it: it carries on here instead. The same page shows when the store can't be opened at all, and `report` says why. |
| `.version` | The app needs an update. |
| `.brainStopped` | Something went wrong. Close the app fully and open it again. |
| `.badStarts` | It went wrong twice in a row, soon after starting. Say the same, and how to get help. |

Shared code that hasn't answered in 10 seconds has stopped. A crash in it is a crash of the app. The host notices at the next launch, because it counts each start in the store beforehand.

## Links and pushes

`OuroApp` passes on the links SwiftUI gives it. For a push, call the host from an app delegate, which your `App` names with `@UIApplicationDelegateAdaptor`:

```swift
func application(_ application: UIApplication, didReceiveRemoteNotification info: [AnyHashable: Any],
                 fetchCompletionHandler done: @escaping (UIBackgroundFetchResult) -> Void) {
    if let push = try? OuroAppValue(foundation: info) { ListApp.host.push(push) }
    done(.newData)
}
```

`push` opens the host if no screen has. Call `done` once it returns: by then the host has asked iOS for the time it needs. When a person taps a notification, `userNotificationCenter(_:didReceive:)` can call `push` the same way.

Your shared code can meet the same thing in more than one shape, so send them all to one function:

| | While it runs | When it opened the app | Later |
|---|---|---|---|
| A link | `.device(.link(url))` | `start.link` or `.device(.link(url))` | `.errand`, holding `{"link": url}` |
| A push | `.device(.push(payload))` | `.device(.push(payload))` | `.errand`, holding `{"push": payload}` |

It comes later when the shared code couldn't take it: another copy had the store, or the app closed, was suspended or lost its shared code first. An errand can come twice, with the same id. If the shared code stops twice with the same errand, that errand waits for an update of the app.

**A crash can lose a link or a push** that came while the app ran, if the shared code hadn't answered it. For a push that must arrive, fetch what it was about at `.start`, or leave it as an errand, which is on disk at once:

```swift
try store.leaveErrand(["push": push])
```

That's also what a push extension does. It needs no host, and the app gets the errand at once if it's running, or when it opens. Give both the same folder, in an app group they share (`FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:)`). `leaveErrand` keeps the value as you give it, so wrap it as above if you want one shape. [The example's extension](../../Examples/OuroAppExample/PushExtension/PushExtension.swift) is all the code. The app group is yours to add to both.

For other work iOS wakes the app for, such as a background refresh, call `host.open(inBackground: true)` and then leave an errand. Opening does nothing when the host is open already, and an errand always arrives.

## What's safe

- **A save is whole or it didn't happen,** even when the app is killed in the middle of it.
- **An errand is kept** until the shared code names it in `errandsDone` and the saves running by then have landed.
- **One process at a time has the store.** A second one shows `.storeInUse` and saves nothing.
- **The host lets go of the store before iOS suspends the app,** because iOS ends an app that still holds a lock in an app group.
