# Action reports

Know whether what somebody did worked, and how long they waited for it.

## Overview

Plug in one function where the app starts, then wrap the few actions you want to know about:

```swift
OuroReports.onActionReport { report in counts.add(report) }

Button("Save") {
    Task { try await OuroReports.reportAction("recipe-save") { try await save(recipe) } }
}
```

Each report has web's shape:

```json
{ "action": "recipe-save", "outcome": "worked", "ms": 412 }
```

`outcome` is `worked`, `failed` or `cancelled`. When the app is trying two versions, pass `saw: OuroActionTry(experiment: "save-words", version: "short")`, and the report names both.

**Nothing leaves an app that plugged nothing in.** Ouro UI calls no analytics service. Your function decides where a report goes: a service, your own server or a count on the phone.

**What somebody typed stays out.** An action's name has to be written in your code, so Swift refuses a `String`. A name is lower-case words joined by `-` or `_`, starting with a letter, up to 40 characters, with no three digits together. Anything else is reported as `other`.

### Say it worked only when you know it did

A press or a closed screen isn't enough. `reportAction` says `worked` when your function returns, unless it returns `false`, a `Result` that failed, a web response outside 200 to 299 or an Ouro Action's outcome that says otherwise. If its answer can mean no in another way, say which:

```swift
try await OuroReports.reportAction("recipe-save", worked: { $0.saved }) { try await api.save(recipe) }
```

Something saved on the phone to send later hasn't reached anybody yet. Decide whether your action's name means saved or sent, and report that one.

### When your function returns an Ouro Action's outcome

An `OuroAX.Outcome` says what became of the action, so its `state` decides:

| State | Reported as |
| --- | --- |
| `done` | `worked` |
| `failed`, `refused`, `uncertain` | `failed` |
| `queued`, `planned`, `needsHuman` | Nothing, because there is no result yet |

`failed` means "not known to have worked". Don't use it to decide whether to try again: read the outcome, because an uncertain action may have happened.

To report a queued action, or an uncertain one you can settle, start it in the press and finish it once you know, as below. Your own `worked` still decides when you pass it.

### When the result arrives somewhere else

```swift
let finish = OuroReports.startActionReport("recipe-save")
// later, where the answer arrives
finish(answer.saved ? .worked : .failed)
```

Use this also when your function returns normally although somebody backed out, as the App Store's purchase sheet does: finish with `.cancelled`.

## Topics

- ``OuroReports``
- ``OuroActionReport``
- ``OuroActionTry``
