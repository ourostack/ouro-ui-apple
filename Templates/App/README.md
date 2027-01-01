# Starter App

An iPhone and iPad app on [Ouro UI for Apple](https://github.com/ourostack/ouro-ui-apple).

It needs Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen). `xcodegen generate` makes `StarterApp.xcodeproj`. CI runs Ouro Feel on six iPhones.

"Got an idea?" is in Settings. The App Store and TestFlight builds use this app's own board, `starter-app`. A build you run from Xcode uses `rehearsal`, for made-up ideas.

Still to add, once it has screens worth checking: Ouro Feel on an iPad, upright and on its side, and a tour on an iPhone Duo, by calling [`duo-tour.yml`](https://github.com/ourostack/ouro-ui-apple/blob/main/.github/workflows/duo-tour.yml).
