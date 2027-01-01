# Tell people on their phones

Your own server sends a notification when somebody's idea has an answer, and when it's in the app.

## Overview

Ouro's idea service knows when there's news, and your server is the only one that may notify your app. So your server makes an address for each copy of the app, the board passes it on, and the service tells your server when there's something for it.

Only somebody who sent an idea or wanted one is told anything, and only about that. News they've already seen in the app sends nothing.

The calls and replies are in [the service's guide](https://github.com/ourostack/ouro-work-substrate/blob/main/docs/idea-board.md), under "Telling people on their phones".

### On your server

1. **Make the address.** Give each copy of the app a random one of 32 to 200 letters, digits, `-` or `_`, kept with that phone's push token. Anybody who has it can make the phone buzz, so keep it out of logs.
2. **Take the news.** The service sends `POST` to one web address of yours, with `{"to": "<the address>", "kind": "answer", "update": false}`:
   - `kind` is `answer`, or `in` when the idea is in the app.
   - `update` is true when they need your app's new version to see it.
3. **Write the words.** An `answer` can go to somebody who only wanted the idea, so don't say "your idea". For example: "There's an answer to an idea you're following."
4. **Reply.** A 2xx says you've taken it. A 410 says the address is no good any more, and the service forgets it. After anything else, or ten seconds, it tries again, so the same news can come twice. Send each `kind` with a collapse id of its own, and the second replaces the first.

Then register that web address for your board on the service. Do it before a version of your app that gives an `address` goes out. Until you do, the service takes no addresses, but "Tell me on my phone" would still show and use up the iPhone's one question.

### In your app

Give the board an ``IdeasPhone`` with an `address`:

```swift
Ideas(
    words: words,
    store: .service(board: "weeknights"),
    phone: IdeasPhone(
        // True when their notifications are off and the iPhone would still show its question.
        canAsk: { await notifications.canAsk() },
        ask: { await notifications.ask() },
        // Nil when they're off, or when this person turned the ideas ones off.
        address: { try await notifications.ideasAddress() }
    )
)
```

- **Wait for the phone's token.** `address` is called straight after `ask`, so return only once your server has the token. Throw when you can't find out, and nothing changes until you can. Throw after half a minute without a token too, because a later choice isn't heard until `address` ends.
- **Call ``Ideas/refresh()`` when the app opens and when it comes back.** That's when the board looks at `address` again. Call it when somebody turns the ideas ones on or off in your settings too.
- **Offer a way to turn them off by themselves,** where your app keeps its other notification choices.

The board does the rest. It gives the address after the first idea they send or want, marks what's on screen as seen first, and tries again when there's no signal.

### When your app has accounts

If the board's id is the account's, the service has one address for the account, whichever of its phones gave it. Then nil from one phone would stop them on all of them. So make one address for the account, have your server send to each of its phones, and have `address` ask your server:

| On this phone | What your app does | What `address` returns |
| --- | --- | --- |
| They get these | Gives your server its token | The account's address |
| The app's notifications are off, or were never allowed | Tells your server to skip this phone | The account's address if another of its phones gets these, or nil |
| They turned the ideas ones off for the account | Tells your server | Nil |
| They're signing out | Tells your server to forget this phone's token, before the account is gone from the phone | Isn't asked |

### When somebody taps one

Call ``Ideas/openFromNotification()``, whether the app was closed or open. It looks for what's new, and goes where a press on ``IdeasRow`` goes. When it returns true, show your ``IdeasBoard``:

```swift
if await model.ideas.openFromNotification() { model.showsIdeas = true }
```

The app may be on any page then, or only just opening. So put what opens the board on a view that's always there, as in <doc:OuroIdeas>. On the settings page, it would open nothing until they went there.

### With a service of your own

Set ``IdeasStore/news`` and ``IdeasStore/gaveAddress`` to get the same. If your service already knows the phone, leave them out, and use the ``IdeasPhone`` without an address.
