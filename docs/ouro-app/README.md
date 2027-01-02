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
    static let store = OuroAppStore(folder: .applicationSupportDirectory.appending(path: "List"), keychainService: "com.example.list")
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

It leaves out four things yours needs, and the example does them all:

- A press can come before the `read` answer. After a later `.start` the last screen is still up, and at the first one you may have shown a screen that says it's loading. Keep it until then, or it saves over a count nobody has read.
- When the saved value can't be read, for any reason but `missing`, don't save over it, and tell the person if what they just did isn't saved.
- Tell the person when a save fails. The host doesn't try it again: your code does, with a new job.
- A later `.start` can come before a change is saved. Keep the change, add it to what you read, and save that. Make each item's id from `start.seed.base64EncodedString()` and a count of your own. The seed is new at every `.start`, so no other copy of the app has the same id, and an item that did get saved isn't added twice. One case is left. If the save landed without your hearing, and another copy has deleted the item since, it comes back.

| Message | When it comes |
|---|---|
| `.start` | First, and again when another copy of the app has changed the store. What you read before is out of date: read it again, and keep only what a person did that isn't saved yet. |
| `.event` | A person did something to a part of the screen. |
| `.answer` | A job ended. |
| `.wake` | The time you asked for in `wakeAt` came. |
| `.errand` | Something was left to do. Name its id in `errandsDone` when it's finished with. |
| `.device` | A link, a push, or a change of network, time zone, first day of the week, language, text size or motion, or a foldable that was shut or opened. |
| `.life` | The app came to the front, went to the background, or is closing. |

What they hold:

```swift
switch message.content {
case .start(let start): start.link                      // String?; also start.seed, as Data
case .event(let event): event.value?["text"]?.string    // what the screen sent, by name
case .answer(let id, .ok(let value)): value.bytes       // a file, as Data?
case .answer(let id, .ok(let value)): value["status"]?.integer   // a request's; also value["body"]?.bytes
case .answer(let id, .failed(let why)): why == .missing
case .device(.link(let link)): link                     // String
case .device(.timeZone(let zone)): zone.name            // also its offsets from UTC, and when each one starts
case .device(.firstDayOfWeek(let day)): day == 7        // Sunday; Monday is 1
case .device(.foldedShut(let shut)): shut               // true: only the outer screen shows
case .device(.push(let push)): push["aps"]?["alert"]     // a value inside a value
case .errand(let id, let left): left["link"]?.string
case .life(let life): life == .background               // or .foreground or .closing
default: break
}
```

To find the day a moment falls on, take the offset of the last of `zone.transitions` whose `at` isn't after that moment, or `zone.offsetSeconds` when there is none. That holds from `zone.from` up to, but not including, `zone.until`: at least five years back and one ahead. `start.device` has both the zone and the first day of the week. When either changes, the host says so before it passes on anything else.

`start.device.foldedShut` is true when an iPhone Duo is folded shut, so only its outer screen shows. Half folded is false, and so is a narrow window on an open Duo: it comes from the hinge, not from the size. It's false on a device that doesn't fold, and before iOS 27.1. Shutting or opening it is a `.device(.foldedShut)` and not a new `.start`. Only a view can read the hinge, and it hears it shortly after it appears, so on a Duo the host holds the first `start` until then, for 2 seconds at most. A link or a push that comes meanwhile is on disk at once, and leaving the app ends the wait. Other phones don't wait, and neither does a host opened in the background: its `start` says false, and the change comes once `OuroApp` shows.

An answer is an `OuroAppAnswer`. A setting's holds what you saved, read with the same accessor, such as `value.integer` for an integer. A setting can't hold bytes: save those as a file, unless your app [already keeps them in `UserDefaults`](#an-app-people-already-use). The link in a `start` is yours once you've answered it. Keep it while you read what you saved. In rare cases it comes again as an errand, so opening it twice should do no harm.

A reply holds only what changed: a new screen, jobs, a part to focus, words for a screen reader. Three things to know:

- **The screen is blank until the first `tree`.** If reading what you saved can take long, answer `.start` with one that says so.
- **`wakeAt` is the exception to "only what changed".** A reply without it cancels the wake, so give it in every reply until it comes. It comes only while the app runs: for a reminder, schedule a local notification.
- **A job's id is never used twice** before the next `.start`. After it, no job from before answers, so ids can begin again.

Shared code in another language gets `try message.packed()` and answers with `OuroAppReply(packet)`. Each is an `OuroAppPacket`: core's `json`, and `bytes`, a list of `Data` beside it. A field that holds bytes, such as a file's, has a number in the JSON: the place of its bytes in that list, counted from 0. [Core lists those fields](https://github.com/ourostack/ouro-ui-core/blob/main/standard/hx/app-host.md#which-fields-hold-bytes). No two may name the same place.

`canBack` in a reply is for Android and the web, which have a back outside the app's screen. On Apple it does nothing, so draw a way back on every screen that needs one.

## Jobs

| Job | What it does | It fails with `timed-out` after |
|---|---|---|
| `.request` | Calls a server | 30 seconds |
| `.fileRead(path:)`, `.fileWrite(path:, data)`, `.fileDelete(path:)` | A file in the store, as `Data` | 10 seconds |
| `.fileList(folder:)` | The names of the files in one folder of the store; `""` is the top one | 10 seconds |
| `.settingRead(key:)`, `.settingWrite(key:, value)`, `.settingDelete(key:)` | A small value, as an `OuroAppValue` | 5 seconds |
| `.keyRead(key:)`, `.keyWrite(key:, data)`, `.keyDelete(key:)` | A secret in the Keychain, as `Data` | 5 seconds |
| `.random(count:)` | Random bytes, up to 65,536, as `Data` | 1 second |
| `.action` | Something your app does for people on every platform, by the same name | 30 seconds, or what you say |
| `.app` | A kind of your own, named `App.` and a word, such as a camera | 30 seconds, or what you say |

Every job is answered once, except one that uses an id again, one from before a new `.start`, and one still running when the app has closed. A failed one says why (`OuroAppFailure`).

- **Saves land in the order you ask for them,** and a read sees the saves before it.
- **When a file can't be read, don't save over it.** Only `missing` means there is none.
- **A list holds names alone, in no set order,** and not the folders in that folder or what's in them. A folder that was never there gives an empty list, and one that can't be read fails.
- **After a delete, reading fails with `missing`,** and so does deleting again.
- **A request answers with `status`, `headers` and `body`, whatever the status.** The names in `headers` are lowercase. A 500 is `.ok` with `status` 500. `.failed` means there's no whole answer, or the address can't be used.
- **The host sends a request once.** To try again, your shared code asks again with the same `retryableAs:` id, so that the server can drop a repeat.

You add actions and kinds of your own, and give them to the host as `jobs:`. When the time is up the task is cancelled, so work that ignores cancelling runs on. They take and answer with plain values, never bytes. For something large, such as a photo, save a file under a name nobody has used, in the folder you gave the store as `files:`, and answer with its path there. Your shared code reads it with `.fileRead`. If the folder is one [you protect](#an-app-people-already-use), save the file with `.completeFileProtection`.

```swift
var jobs = OuroAppJobs()
jobs.kind("App.Photo", limit: .seconds(60)) { _ in .string(try await camera.savePhoto(in: files)) }   // "photos/7F3A.jpg"
```

## An app people already use

By default, `OuroAppStore` keeps settings in files of its own, every key as an item on this phone only under one Keychain service, and files that open from the first unlock on. If your app kept things another way before it had shared code, say so, and the shared code reads and writes what is already on the phone:

```swift
static let store = makeStore()

private static func makeStore() -> OuroAppStore {
    var store = OuroAppStore(folder: .applicationSupportDirectory.appending(path: "List/host"), files: .applicationSupportDirectory.appending(path: "List"),
                             keychainService: "com.example.list")
    store.keepSettingsInUserDefaults()
    store.keepKeys(startingWith: "list-key/", inService: "com.example.list.keys", synced: true)
    store.protectFiles(in: "pictures")
    return store
}
```

Say only what your app needs. What you leave out stays as it is by default.

**`keepSettingsInUserDefaults()`** keeps each setting in `UserDefaults.standard` under the name the shared code gives it, or in a suite you name, such as an app group's. The old app's code still reads what the shared code saves.

| In `UserDefaults` | In the shared code |
|---|---|
| Text, a number, yes or no, a list, a dictionary with text keys | The same |
| A `Date`, also inside a list or a dictionary | `{"$date": 1798741871123}`: whole milliseconds since 1970 |
| `Data`, also inside a list or a dictionary | `{"$bytes": "AP8="}`: base64. JSON that was kept as `Data` is the bytes of its text. |

- **Save a date or bytes in the same shape.** A number or text on its own is kept as a number or text, which the old app's code won't read as a date or `Data`.
- **Saving `.null` removes the setting,** and reading it then fails with `missing`, unless your app gave it a default with `register(defaults:)`: then you read that. A `null` inside a list or a dictionary is `refused`, because `UserDefaults` can't hold one.
- **Deleting a setting that has a default, from your app or the system, is `refused`,** and it keeps its value: the default would be read in its place. To go back to the default, save `.null`.
- **To add to a dictionary, save all of it:** read it, change `value.object`, and save `.object(changed)`.
- **A date you don't change stays exact,** even if it was finer than a millisecond, also when you move it to another setting. That holds until the app closes, so read a date again before you save it in a later run. Two dates in the same millisecond count as one.

**`keepKeys(startingWith:inService:)`** sends the keys whose names start that way to another Keychain service. The rest of the name is the item's account: `list-key/sam` above is the account `sam` in `com.example.list.keys`. With `synced: true` they are items iCloud Keychain takes to the person's other devices. It must match how the items are kept now, because a synced item and one that isn't are two different items. Call it once for each service.

**`protectFiles(in:)`** shuts the files in that folder of `files:` whenever the phone is locked. While it's locked, reading or saving one fails with `locked`, so ask again once the app is in front. A file that was there before, or that a job of your own saves there, is shut from the next time the host opens the store. To shut your own job's file at once, write it with `.completeFileProtection`.

The shared code doesn't start while the host can't open its store. iOS should keep the store shut until the first unlock after a restart, so that a setting nobody can read yet isn't taken for `missing`. Nobody has tried that on a real phone yet.

## The screen

`OuroAppParts` draws the tree with Ouro's parts, and `OuroScreenCatalog` is the rules for it. Give the host the catalog and you write no view and no rules:

```swift
static let host = makeHost()

static func makeHost() -> OuroAppHost {
    let brain = ListBrain()
    return OuroAppHost(store: store, rules: OuroScreenCatalog()) { await brain.reply(to: $0) }
}

OuroApp(host) { screen in
    OuroAppParts(screen)
} fallback: { page in
    FallbackPage(page: page)
}
```

Your shared code then sends a tree such as this one. A press comes back as the event `press`, with the button's id:

```swift
ComposedNode(id: "home", component: "Stack", props: [:], children: [
    ComposedNode(id: "left", component: "Text", props: ["text": .string("3 photos")]),
    ComposedNode(id: "delete", component: "Screen.Button", props: ["label": .string("Delete 3 photos"), "tone": .string("destructive"), "exact": .bool(true)]),
])
```

`exact` means a press counts only while the button still says what the person pressed. `Screen.Button` and `Screen.Item`, a row, are the parts of Ouro's a person can press so far. A row's `media` and `actions` name the children that go before and after its words, and the rest go under them.

`Screen.Page` is a whole page and the root of its tree. It brings its own bar, so draw it where no `NavigationStack` is around it. With `refresh`, a person can pull it down, press Command-R or use the action VoiceOver offers, and your code gets one event. The spinner stays until that event is answered and `refreshing` is false.

#### Ask a question

To ask before something happens, put a `Screen.ConfirmDialog` anywhere in the tree. It opens over the window and takes no space where it is:

```swift
ComposedNode(id: "sure", component: "Screen.ConfirmDialog", props: [
    "title": .string("Delete 3 photos?"), "description": .string("This can't be undone."), "confirmLabel": .string("Delete"), "tone": .string("destructive"),
])
```

Yes sends `confirm`. Cancel, Escape and VoiceOver's escape gesture send `close`. It stays until your code sends a tree without it, so leave it out after either one. While the work runs, send it with `busy`: a second yes does nothing, and `close` still comes, so decide whether that stops the work. If the work fails, clear `busy` and say so in `description`, which VoiceOver then reads out.

With two in a tree, the last is on top. If a part of your own has `covers` in its catalog entry, a question before it in the tree waits until that part has gone. `OuroApp` knows this only when its `rules` are an `OuroScreenCatalog` itself, so pass the catalog and not a type around it.

Draw the screen outside any scroll view or `TabView` of your own, and close your own sheets first: a question doesn't cover those yet ([#1089](https://github.com/ourostack/ouro-ui-apple/issues/1089)).

#### Draw a part of your own

For a part of your own, tell the catalog what it holds and sends, and tell `OuroAppParts` how it draws:

```swift
let catalog = try OuroScreenCatalog(parts: .parse("""
    {"App.Rating": {"description": "Stars a person gives.", "namedBy": "label",
      "props": {"label": {"description": "What it rates.", "required": true, "type": {"kind": "string"}}},
      "events": {"rate": {"description": "They chose.", "value": {"stars": {"description": "How many.", "type": "number"}}}}}}
    """))

OuroAppParts(screen, components: ["App.Rating": OuroScreenComponent { part in
    StarRow(name: part.node.props["label"]?.string ?? "") { part.emit("rate", ["stars": .number(Double($0))]) }
}])
```

SwiftUI starts a part of yours afresh when the tree moves it to another parent, so keep what has to outlast that in the tree.

### A view and rules of your own

You can also draw the whole tree yourself, as the example app does, with rules that say what it may hold:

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

A part that's more than a press sends what it holds by name: `OuroAppEvent(id: "new", "add", value: ["text": .string(text)])`. The event's `id` is that of any part in the tree, a child included.

A tree with a problem isn't drawn, and the screen before it stays. An event with one never reaches the shared code. `tree` is the screen as it is now and `drawn` is the one the person was looking at, so your rules can compare them: then a "Delete" pressed for one question can't answer the next. `ListRules` in the example does.

`screen.refusals` counts each part's refused events, as an `Int` by the part's id: when a field's number changes, put the person's words back. It changes after `send` returns. If iOS suspended the app while your shared code was answering, a refused event may have taken effect all the same. `screen.focus` is where the shared code wants focus.

A tree's `props` are `A2UIJSON`, from `OuroA2UI`. Everything in a message is `OuroAppValue`, which keeps whole numbers exact.

## When the screen can't show

Your fallback page gets an `OuroAppFallbackPage`, whose `reason` is one of these:

| Reason | What to say |
|---|---|
| `.storeInUse` | The app is open somewhere else. `page.carryOn` is a `(@MainActor () -> Void)?`. When there is one, offer a button that calls it: the app then carries on here instead. The page stays until a screen is drawn. The same page shows when the store can't be opened at all, and `report` says why. |
| `.version` | The app needs an update. |
| `.brainStopped` | Something went wrong. Close the app fully and open it again. |
| `.badStarts` | It went wrong twice in a row, soon after starting. Say the same, and how to get help. Pressing Stop in Xcode twice within a minute of starting does this too; run the app once more and it opens. |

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

`push` opens the host if no screen has. Call `done` once it returns: by then the host has asked iOS for the time it needs. For a notification a person taps, set the app delegate as `UNUserNotificationCenter.current().delegate` in `application(_:didFinishLaunchingWithOptions:)`. Its `userNotificationCenter(_:didReceive:)` can then call `push` the same way, with `response.notification.request.content.userInfo`. There, add a value of your own to that `userInfo` before you pass it on, such as `info["tapped"] = true`, so your shared code can tell a tap from an arrival. One push can reach it both ways: do what an arrival needs once, and open what the push is about when it's tapped, even if it arrived before. Apple's own setup comes first: [the push capability and registering](https://developer.apple.com/documentation/usernotifications/registering-your-app-with-apns), and [what a push needs to wake an app](https://developer.apple.com/documentation/usernotifications/pushing-background-updates-to-your-app). iOS doesn't wake an app that a person has force-quit.

Your shared code can meet the same thing in more than one shape, so send them all to one function:

| | While it runs | When it opened the app | Later |
|---|---|---|---|
| A link | `.device(.link(url))` | `start.link` or `.device(.link(url))` | `.errand`, holding `{"link": url}` |
| A push | `.device(.push(payload))` | `.device(.push(payload))` | `.errand`, holding `{"push": payload}` |

It comes later when the shared code couldn't take it: another copy had the store, or the app crashed, closed, was suspended or lost its shared code first.

**For a push that must arrive, leave it as an errand.** It stays on disk until your shared code says it's done, through crashes, failed saves and restarts, and it keeps its id each time:

```swift
try ListApp.store.leaveErrand(["push": push])
ListApp.host.open(inBackground: true)
```

`leaveErrand` throws when it can't write, as on a full disk or before the first unlock after a restart. When it throws, give the push to `push` instead. Your shared code gets it if the app lives long enough, so also fetch what matters at `.start`.

**`push` and links are kept only until your shared code answers them** and the saves running at that moment have landed. If the app ends before then, or one of those saves fails, the link or push comes again as an errand, with an id it didn't have the first time. One that isn't on disk yet is lost if the app ends: while the disk refuses the write, and for up to a second when a link opens the app and another copy has the store. So:

- An answer given before you have read your data, or while you fetch, ends the wait too early. What you then hold in memory goes if the app does.
- If handling a push twice would matter, have your server put an id of its own in each push, and save the ids you have handled. Save each id in the same file as what its push held, in one save. Saves land or fail one at a time, so an id kept elsewhere can land without its content, and the push that comes again is then dropped. When what it held goes in several files, leave the push as an errand, as above. Save the other files first. Once they have all landed, save the file with the id, and name the errand in that reply. The errand stays until then, so nothing is lost. The other files can be saved twice, so keep whatever mustn't be done twice in the file with the id. Two pushes with the same words can be two real pushes.

**For other work iOS wakes the app for,** such as a background refresh, call `leaveErrand` with a value your shared code will know, then `host.open(inBackground: true)`.

**Name an errand in the reply that saves what it held:** `OuroAppReply(tree: tree, jobs: [save], errandsDone: [id])`. It stays if that save fails, and then you name it again with the next one. One that needs no save, or repeats something you have, can be named at once. You aren't given it twice before the next `.start`, but you can be after it, with the same id. If the shared code stops twice with the same errand, that errand waits for an update of the app. For one that came as a link or a push first, that time counts too.

A push extension calls only `leaveErrand`. It has no host, and the app gets the errand at once if it's running, or when it opens. Give both the same folder, in an app group they share (`FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:)`). `leaveErrand` keeps the value as you give it, so wrap it as above if you want one shape. [The example's extension](../../Examples/OuroAppExample/PushExtension/PushExtension.swift) is all the code. The app group is yours to add to both.

## What's safe

- **A save is whole or it didn't happen,** even when the app is killed in the middle of it.
- **An errand is kept** until the shared code names it in `errandsDone` and the saves running by then have landed.
- **One process at a time has the store.** A second one shows `.storeInUse` and saves nothing.
- **The host lets go of the store before iOS suspends the app,** because iOS ends an app that still holds a lock in an app group.
