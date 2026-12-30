import Testing
@testable import OuroFeelCore

@Suite struct FeelUnaskedTests {
    @Test func aQuietLaunchPasses() {
        let result = FeelUnasked.check([.init(t: 0), .init(t: 3), .init(t: 6)])
        #expect(result.passed, "\(result.text)")
    }

    @Test func eachThingThatOpensIsNamedOnce() {
        let result = FeelUnasked.check([.init(t: 0), .init(t: 1.5, popups: ["What's new"]), .init(t: 3, popups: ["What's new", "Allow notifications?"])])
        #expect(result.detections.map(\.what) == [
            "\"What's new\" opened over the screen with nothing tapped, seen 1.500 s into the watch",
            "\"Allow notifications?\" opened over the screen with nothing tapped, seen 3 s into the watch",
        ], "\(result.text)")
    }

    /// A pop-up that closes itself still opened.
    @Test func aPopupThatGoesByItselfFails() {
        #expect(!FeelUnasked.check([.init(t: 0), .init(t: 1, popups: ["Updated"]), .init(t: 2)]).passed)
    }

    @Test func aCardThatStaysFailsAndAToastThatGoesPasses() {
        #expect(!FeelUnasked.check([.init(t: 0), .init(t: 1, cards: ["Not now"]), .init(t: 6, cards: ["Not now"])]).passed)
        #expect(FeelUnasked.check([.init(t: 0), .init(t: 1, cards: ["Dismiss"]), .init(t: 6)]).passed)
    }

    @Test func whatThePersonAskedForIsLeftOut() {
        #expect(FeelUnasked.check([.init(t: 0, popups: ["Moby-Dick"]), .init(t: 1)], ignoring: ["Moby-Dick"]).passed)
    }

    @Test func anAppThatWasNeverReadIsNotAPass() {
        #expect(!FeelUnasked.check([]).passed)
        #expect(FeelUnasked.check([.init(t: 0)]).detections.isEmpty)
    }

    /// While a screen is looked at: what is open already is the screen itself, and a sheet can change its first words.
    @Test func onlyWhatIsNewOverALookedAtScreenFails() {
        #expect(FeelUnasked.check(before: ["Loading"], now: ["Moby-Dick"], seconds: 4).passed)
        #expect(FeelUnasked.check(before: ["Moby-Dick"], now: [], seconds: 4).passed)
        // The test's own sheet was still loading at the first look.
        #expect(FeelUnasked.check(before: [nil], now: ["Moby-Dick"], seconds: 4).passed)
        #expect(FeelUnasked.check(before: [nil], now: ["Moby-Dick", "What's new"], seconds: 4).detections.count == 1)
        let result = FeelUnasked.check(before: ["Moby-Dick"], now: ["Moby-Dick", "What's new"], seconds: 4)
        #expect(result.detections.map(\.what) == ["\"What's new\" opened over the screen while it was looked at, with nothing tapped"], "\(result.text)")
        #expect(FeelUnasked.check(before: ["Saved"], now: ["Saved", "Saved"], seconds: 4).detections.count == 1)
    }

    /// iOS empties a sheet's layer once another covers it, and puts an empty layer under an alert (#869).
    @Test func aSheetOverASheetFailsWhateverItSays() {
        #expect(FeelUnasked.check(before: ["News"], now: [nil, "News"], seconds: 4).detections.count == 1)
        #expect(FeelUnasked.check(before: ["Moby-Dick"], now: [nil, "News"], seconds: 4).detections.map(\.what)
            == ["\"News\" opened over the screen while it was looked at, with nothing tapped"])
        #expect(FeelUnasked.check(before: [], now: [nil, "News"], seconds: 4).detections.count == 1)
        #expect(FeelUnasked.check(before: ["Moby-Dick"], now: ["Moby-Dick", nil, "News"], seconds: 4).detections.count == 1)
        // The one on top closed, and the sheet under it has its words back.
        #expect(FeelUnasked.check(before: [nil, "News"], now: ["Moby-Dick"], seconds: 4).passed)
        // A question that was up already isn't the new one.
        let result = FeelUnasked.check(before: ["Allow?"], now: ["News", "Allow?"], seconds: 4)
        #expect(result.detections.map(\.what) == ["\"News\" opened over the screen while it was looked at, with nothing tapped"], "\(result.text)")
    }

    @Test func aPutAwayButtonIsKnownByItsWholeName() {
        #expect(["Not now", "Got it!", "Close", "No thanks"].allSatisfy(FeelUnasked.putsAway))
        #expect(["Close account", "Skip to step 2", "Later today", "Open"].allSatisfy { !FeelUnasked.putsAway($0) })
    }
}
