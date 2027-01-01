# ``OuroIdeas``

"Got an idea?", for any app: somebody writes an idea, gets an answer in the app, and finds it there later with their own words under it.

## Overview

You put in three things, and the library does the rest:

- ``IdeasRow`` goes where the app keeps its help or settings. It says when there's news.
- ``IdeasBoard`` is the page the row opens.
- ``IdeasSpot`` goes around a finished thing. When the person who asked for it is taken there, it colours the thing in from its drawing and hangs their words under it until they leave.

Make one ``Ideas`` for the whole app, and call ``Ideas/refresh()`` when the app opens and when it comes back, or the row never has news:

```swift
import OuroIdeas
import OuroIdeasService

@MainActor @Observable final class AppModel {
    var showsIdeas = false
    var place: String?
    private(set) var ideas: Ideas!

    init() {
        ideas = Ideas(
            words: IdeasWords(
                app: "Weeknights",
                questions: ["what do you keep having to look up?"],
                readBy: ["Cloudflare"]
            ),
            store: .service(board: "weeknights")
        ) { [weak self] spot in
            // Take them to the finished thing, by the name you gave its IdeasSpot.
            self?.showsIdeas = false
            self?.place = spot
        }
    }
}
```

Then the refresh, on the app's first view:

```swift
@Environment(\.scenePhase) private var phase

ContentView()
    // Runs when the app opens, and again each time it comes back.
    .task(id: phase) { if phase == .active { await model.ideas.refresh() } }
```

The board, on the first page of the stack the row is in, so it can open from anywhere:

```swift
NavigationStack {
    HomePage()
        .navigationDestination(isPresented: $model.showsIdeas) { IdeasBoard(model.ideas) }
}
```

And the row, and the finished thing:

```swift
IdeasRow(model.ideas) { model.showsIdeas = true }

IdeasSpot("recipe.timer", model.ideas) { StepTimer() }
```

## Say who reads it

Under the paper is one line about who sees an idea and whose AI reads it. Name each outside company whose AI reads it in ``IdeasWords/readBy``. The service can also say it for itself in ``IdeasPage/readBy``, which wins. A company that only stores the words belongs in your app's privacy page, not here.

## Where ideas are kept

This library keeps nothing and sends nothing. ``IdeasStore`` is a set of functions over a service. `OuroIdeasService` has them written for Ouro's own service, where each app's board has to be added before the app can use it. An app that must keep its ideas elsewhere leaves that library out and writes its own ``IdeasStore``.

## Rules it keeps

- Nothing opens or moves by itself. Loading changes what the row says, the "New: the timer" line under the newest finished thing, and what's on a board that's already open.
- A press on the row goes to the news: a question waiting for the person opens on its own page (one they've already read, only when nothing else is new), and a finished idea opens where it is in the app. For any other news the board starts where that idea is on screen. With no news it starts at the top.
- The row says there's news until the person has had each answer on screen.
- A question is read on its own page, once its drawing is there or the words that stand in for it are.
- Nobody is told who sent an idea, and how many others want one shows only after you've wanted it too.
- With Reduce Motion on, a sent paper goes straight up and a finished thing is there in full at once.

## Leave parts out

``IdeasParts`` names the parts to keep: other people's ideas, the drawings and the frame. An app keeps all three unless it says otherwise. To leave out other people's ideas, pass `[.drawings, .frame]` as `parts` when you make ``Ideas``. The paper and the answers always work.

## Topics

### Put it in an app

- ``Ideas``
- ``IdeasWords``
- ``IdeasParts``

### Tell people on their phones

- <doc:Notifications>
- ``IdeasPhone``

### Views

- ``IdeasRow``
- ``IdeasBoard``
- ``IdeasSpot``
- ``IdeasSpotCaption``

### Your own service

- ``IdeasStore``
- ``IdeasPage``
- ``IdeasMine``
- ``IdeasOther``
- ``IdeasDraft``
- ``IdeasDrawing``
- ``IdeasNew``
- ``IdeasSeen``
- ``IdeasRefusal``
