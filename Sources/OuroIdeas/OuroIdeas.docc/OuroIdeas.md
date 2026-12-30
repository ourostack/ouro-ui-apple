# ``OuroIdeas``

"Got an idea?", for any app: somebody writes an idea, gets an answer in the app, and finds it there later with their own words under it.

## Overview

You put in three things, and the library does the rest:

- ``IdeasRow`` goes where the app keeps its help or settings. It says when there's news.
- ``IdeasBoard`` is the page the row opens.
- ``IdeasSpot`` goes around a finished thing. It colours the thing in from its drawing and hangs the person's words under it, once.

Make one ``Ideas`` for the whole app, and call ``Ideas/refresh()`` when the app opens and when it comes back:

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

Then the row, and the finished thing:

```swift
IdeasRow(model.ideas) { model.showsIdeas = true }
    .navigationDestination(isPresented: $model.showsIdeas) { IdeasBoard(model.ideas) }

IdeasSpot("recipe.timer", model.ideas) { StepTimer() }
```

## Say who reads it

Under the paper is one line about who sees an idea and whose AI reads it. Name every outside company in ``IdeasWords/readBy``. The service can also say it for itself in ``IdeasPage/readBy``, which wins.

## Where ideas are kept

This library keeps nothing and sends nothing. ``IdeasStore`` is a set of functions over a service. `OuroIdeasService` has them written for Ouro's own service, where each app's board has to be added before the app can use it. An app that must keep its ideas elsewhere leaves that library out and writes its own ``IdeasStore``.

## Rules it keeps

- Nothing opens by itself. Loading the page changes only what the row says, and the page moves only when somebody presses something.
- When there's news, the board starts where that idea is on screen. With no news it starts at the top.
- Nobody is told who sent an idea, and how many others want one shows only after you've wanted it too.
- With Reduce Motion on, a sent paper goes straight up and a finished thing is there in full at once.

## Leave parts out

Pass ``IdeasParts`` for an app that shouldn't show other people's ideas, drawings or the frame. The paper and the answers always work.

## Topics

### Put it in an app

- ``Ideas``
- ``IdeasWords``
- ``IdeasParts``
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
