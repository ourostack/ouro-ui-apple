# 2026-12-28: "Got an idea?", an idea board any app can put in

Status: accepted. Issue: [#660](https://github.com/ourostack/ouro-ui-apple/issues/660).

## Context

Our apps took ideas through an email link at the bottom of Settings. Ari approved a board in every app on 27 December 2026: "good! do another pass to make sure there's nothing pointless or confusing and then ship :)". Somebody writes an idea in the app, gets an answer in minutes, and later finds it built with their own words under it.

## Decision

1. **A library of its own, `OuroIdeas`.** An app that doesn't want a board doesn't link it. `IdeasRow` goes where the app keeps its help, `IdeasBoard` is the page behind it, and `IdeasSpot` goes around the finished thing.
2. **`OuroIdeas` keeps nothing and sends nothing.** `IdeasStore` is a set of functions the app writes over its own service. There is no web address, no networking and no saved file in that library, so an app that must keep its ideas inside a company can. An app whose board is on our own service links a second library, `OuroIdeasService`, and gets that store already written with `IdeasStore.service(board:)`. It's separate so the first promise stays true for everyone else.
3. **Nothing opens by itself.** Loading changes what the row says, the "New: the timer" line under the newest finished thing, and what's on a board that's already open. A test loads one with a question and a finished idea waiting and fails if the screen moves. A press on the row goes to the news: to the question's own page, to a finished idea where it is in the app, or to the board, which starts where that idea is on screen and scrolls no further than it takes to show it. An answer counts as read once its words have been on screen for half a second, so a second one further down, or one that arrives while the board is open, keeps the row lit until the person gets to it. A question is read on its own page, once its drawing is there or the words that stand in for it are, so its row on the board leaves it unread and the next press of the row opens it. One they've read waits behind anything new. Once the person has moved the page, by any means, nothing moves it for them.
4. **The types can't hold what must not show.** No type has a field for who sent an idea. `IdeasOther.count` is nil until the person wants the idea, whatever the service sent, and nil when nobody else does.
5. **The paper looks the same in every theme.** It's a thing somebody wrote on, like a photo, so it keeps its colour in dark mode. The words on it stay above 5:1, and 7:1 with Increase Contrast. Everything around it takes the theme's colours.
6. **A crowded board shows twelve in a section,** and what somebody is writing finds the rest. A short board never changes under somebody writing. When the page says the service has more than it sent, a pause in the writing searches the whole board through the app's `find`.
7. **No popups, for deleting everything too.** "Take back my ideas" asks once more where it is.
8. **An agent can send, want, report, answer, change and take back,** through Ouro Reins, and be shown a finished idea. Adding a picture and the iPhone's notification question stay with the person. What it sends leaves the person's half-written one alone. Siri comes later, as Ari asked.
9. **With our service, the phone makes its random id the first time there's something to remember,** such as an idea sent or wanted. Opening the board makes none. The id is a small file with the app's own data: it moves to a new phone with the backup, and an iPhone or iPad deletes it with the app. "Take back my ideas" deletes the ideas and keeps the id. An app with accounts can keep the id with the account instead.
10. **Only our service can say no.** A hotel's sign-in page or a server that's down isn't an answer, so the person is told to check their connection and their words stay on the paper.
11. **What's under a finished thing stays until somebody has read it and left.** "Your idea" and "New: …" count as read after half a second in view, and go a second after the last copy has left the window. Scrolling past one isn't leaving. SwiftUI's `onAppear` and `onDisappear` can't say this: a tab that isn't in front runs both at once before anybody is there, and folding runs the old layout's `onDisappear` while the new one is up (#954). A long idea is cut to a few lines, and where the page is too short for the frame it becomes two lines, because all of it is on the board.
12. **The app's own server sends the notifications, and the library says where.** The design: "If you already get the app's notifications, you get one for an answer and one when it's in, only ever about something you asked for, and you can turn those off by themselves." The app gives `IdeasPhone` an `address`: a random one its server made for this copy, nil when the person doesn't get these, or an error when it can't find out, which changes nothing. The library passes it on because it needs the phone's id.
    - **Who:** only somebody with something on the board, or who gave an address before. "Nowhere" is sent only by a copy that gave one, so a phone that never turned these on can't turn off another's. What this phone gave is remembered in a file that stays out of the backup and is tied to its disk, so a phone set up from another's backup counts as one that never did.
    - **Accounts:** the service has one address for an id. When that's an account's, the address is the account's too, and nil means none of its phones gets these.
    - **A call with no answer** may have arrived, so the next choice is always sent, even one that goes back to what was heard before.
    - **When:** each time the app opens, and when the answer changes. One that doesn't arrive is tried again by itself.
    - **What's on screen comes first.** The phone never buzzes about what the person is looking at. A "seen" that keeps getting lost is waited for three times, and then their other news matters more.
    - **"Take back my ideas":** an address on its way arrives before everything is deleted, and none goes after it until they send or want something again. Nothing can be sent while it's going through, or it would be deleted too.
    - **"Tell me on my phone"** isn't offered when the service needs an address and the app gives none.
12. **Words stay on the paper until the person can see them on the board, or takes them off.** The rules are core's, in its `standard/hx/ideas.md`, and core's `ideas.cases.json` runs here (`IdeasCasesTests`). A send with no answer is let go once its original ID appears on the page, so the next words don't replace it (`IdeasKeptPaperTests.thePaperLetsGoOfWhatThePageShowsArrived`). New words the service refused stay with the reason and send as a new idea, and what was being written before waits behind them. A shut board keeps a paper with something on it. `IdeasKeptPaperTests` holds a test for each. Recovery after a split is not covered: the page omits the original-send identity, tracked in [ourostack/ouro-ui-core#486](https://github.com/ourostack/ouro-ui-core/issues/486) and [ourostack/ouro-work-substrate#1244](https://github.com/ourostack/ouro-work-substrate/issues/1244).

## Prior art

| Find | Mark | Why |
| --- | --- | --- |
| [WishKit](https://www.wishkit.io) and [YouAsked](https://youasked.dev), boards for iPhone apps | borrow | No account, a random id for each phone, your own idea shown while it's being read. |
| [Fider](https://docs.fider.io), Featurebase and UserJot | borrow | Matching ideas appear while you type |
| Trello's public votes ([what went wrong](https://giffconstable.com/2020/11/public-versus-private-roadmaps-lessons-from-trello/)) | ignore | "Our mistake was that we let people vote." So there's no ranking, and no number until you've asked too |
| [Rejections with a reason](https://web.archive.org/web/20221130081317/https://journals.aom.org/doi/10.5465/amj.2016.0703), a study of 70,159 organisations | adopt | A no with its reason brings people back, so a no is shown as only that |
| Apple's [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) 1.2 and 5.1.2(i) | adopt | Report on every idea a stranger wrote, and a line before Send that names the company whose AI reads it |
| Our web prototype of the board | borrow | Its order, words and paper |

Nothing we found takes the person to the finished thing or shows them their own words there.
