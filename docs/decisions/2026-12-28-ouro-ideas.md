# 2026-12-28: "Got an idea?", an idea board any app can put in

Status: accepted. Issue: [#660](https://github.com/ourostack/ouro-ui-apple/issues/660).

## Context

Our apps took ideas through an email link at the bottom of Settings. Ari approved a board in every app on 27 December 2026: "good! do another pass to make sure there's nothing pointless or confusing and then ship :)". Somebody writes an idea in the app, gets an answer in minutes, and later finds it built with their own words under it.

## Decision

1. **A library of its own, `OuroIdeas`.** An app that doesn't want a board doesn't link it. `IdeasRow` goes where the app keeps its help, `IdeasBoard` is the page behind it, and `IdeasSpot` goes around the finished thing.
2. **`OuroIdeas` keeps nothing and sends nothing.** `IdeasStore` is a set of functions the app writes over its own service. There is no web address, no networking and no saved file in that library, so an app that must keep its ideas inside a company can. An app whose board is on our own service links a second library, `OuroIdeasService`, and gets that store already written with `IdeasStore.service(board:)`. It's separate so the first promise stays true for everyone else.
3. **Nothing opens by itself.** Loading the page changes only what the row says. A test loads one with a question and a finished idea waiting and fails if the screen moves.
4. **The types can't hold what must not show.** No type has a field for who sent an idea. `IdeasOther.count` is nil until the person wants the idea, whatever the service sent, and nil when nobody else does.
5. **The paper looks the same in every theme.** It's a thing somebody wrote on, like a photo, so it keeps its colour in dark mode. The words on it stay above 5:1, and 7:1 with Increase Contrast. Everything around it takes the theme's colours.
6. **A crowded board shows twelve in a section,** and what somebody is writing finds the rest. A short board never changes under somebody writing. When the page says the service has more than it sent, a pause in the writing searches the whole board through the app's `find`.
7. **No popups, for deleting everything too.** "Take back my ideas" asks once more where it is.
8. **An agent can send, want, report, answer, change and take back,** through Ouro Reins, and be shown a finished idea. Adding a picture and the iPhone's notification question stay with the person. What it sends leaves the person's half-written one alone. Siri comes later, as Ari asked.
9. **With our service, the phone makes its random id the first time there's something to remember,** such as an idea sent or wanted. Opening the board makes none. The id is a small file with the app's own data: it moves to a new phone with the backup, and an iPhone or iPad deletes it with the app. "Take back my ideas" deletes the ideas and keeps the id. An app with accounts can keep the id with the account instead.
10. **Only our service can say no.** A hotel's sign-in page or a server that's down isn't an answer, so the person is told to check their connection and their words stay on the paper.
11. **A new app of ours starts with it** (31 December 2026, [#661](https://github.com/ourostack/ouro-ui-apple/issues/661)). `scripts/new-app.sh` makes an app from `Templates/App` with the row in Settings, and opens the pull request that gives it a board of its own. A debug build uses the board for made-up ideas. The script is for our own apps, because the boards are on our service.
12. **Ouro Feel says when an app has no way to send an idea, or keeps it more than a press away,** and never fails a build for it (`feel.hasAWayToSendAnIdea`).

## Prior art

| Find | Mark | Why |
| --- | --- | --- |
| [WishKit](https://www.wishkit.io) and [YouAsked](https://youasked.dev), boards for iPhone apps | borrow | No account, a random id for each phone, your own idea shown while it's being read. |
| [Fider](https://docs.fider.io), Featurebase and UserJot | borrow | Matching ideas appear while you type |
| Trello's public votes ([what went wrong](https://giffconstable.com/2020/11/public-versus-private-roadmaps-lessons-from-trello/)) | ignore | "Our mistake was that we let people vote." So there's no ranking, and no number until you've asked too |
| [Rejections with a reason](https://web.archive.org/web/20221130081317/https://journals.aom.org/doi/10.5465/amj.2016.0703), a study of 70,159 organisations | adopt | A no with its reason brings people back, so a no is shown as only that |
| Apple's [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) 1.2 and 5.1.2(i) | adopt | Report on every idea a stranger wrote, and a line before Send that names the company whose AI reads it |
| [Swift Package Manager's `swift package init`](https://docs.swift.org/swiftpm/documentation/packagemanagerdocs/creatingswiftpackage/) and GitHub's [template repositories](https://docs.github.com/en/repositories/creating-and-managing-repositories/creating-a-repository-from-a-template) | borrow | One command makes a working app. The template stays in this repository, so CI builds it with the change that would break it |
| Our web prototype of the board | borrow | Its order, words and paper |

Nothing we found takes the person to the finished thing or shows them their own words there.
