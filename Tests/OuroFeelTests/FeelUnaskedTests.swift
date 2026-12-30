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
        // One of two sheets closed, and the one it had covered has its words back.
        #expect(FeelUnasked.check(before: [nil, "Moby-Dick"], now: ["Saved"], seconds: 4).passed)
    }

    /// iOS leaves out what a covered sheet holds, so the second sheet has the only words, here the same ones (iOS 26.5).
    @Test func aSheetOverASheetIsNew() {
        let page = """
         →Application, 0x105e2f960, pid: 6373, label: 'Feel Fixture'
            Window (Main), 0x105e2f270, {{0.0, 0.0}, {402.0, 874.0}}
              Other, 0x105e30010, {{0.0, 0.0}, {402.0, 874.0}}
                StaticText, 0x105e24b80, {{155.3, 62.0}, {91.7, 33.7}}, identifier: 'unasked.title', label: 'Kitchen'

        """
        let layer = """
              Other, 0x105e322b0, {{0.0, 0.0}, {402.0, 874.0}}
                Other, 0x105e32970, {{-402.0, -874.0}, {1206.0, 2622.0}}, identifier: 'PopoverDismissRegion', label: 'dismiss popup'

        """
        let words = """
                StaticText, 0x105e33720, {{105.0, 595.1}, {192.0, 19.5}}, identifier: 'unasked.news', label: 'You might meet a pal's pal'

        """
        guard let before = FeelLayers.overPage(page + layer + words), let now = FeelLayers.overPage(page + layer + layer + words) else {
            Issue.record("a tree could not be read")
            return
        }
        #expect(now == [covered, FeelOpen(.sheet, "You might meet a pal's pal")])
        #expect(FeelUnasked.check(before: before, now: now, seconds: 4).detections.count == 1)
    }

    private func named(_ result: FeelResult) -> [String] {
        result.detections.map { $0.what.replacingOccurrences(of: " opened over the screen while it was looked at, with nothing tapped", with: "") }
    }

    private func opened(_ before: [FeelOpen], _ now: [FeelOpen]) -> [String] {
        named(FeelUnasked.check(before: before, now: now, seconds: 4))
    }

    /// One that something covers, emptied by iOS (#869).
    private let covered = FeelOpen(nil, nil)

    @Test func whatOpensOverASheetIsNamedAndTheSheetIsNot() {
        #expect(opened([.init(.sheet, "News")], [covered, .init(.sheet, "News")]) == ["\"News\""])
        #expect(opened([.init(.sheet, "Moby-Dick")], [covered, .init(.sheet, "News")]) == ["\"News\""])
        #expect(opened([.init(.sheet, "Loading")], [.init(.sheet, "Moby-Dick"), .init(.alert, "News")]) == ["\"News\""])
        #expect(opened([.init(.sheet, "News"), .init(.question, "Allow?")],
                       [covered, .init(.sheet, "News"), .init(.question, "Allow?")]) == ["\"News\""])
        #expect(opened([.init(.sheet, "News")], [covered, .init(.sheet, "News"), .init(.question, "Allow?")]) == ["\"News\"", "\"Allow?\""])
        #expect(opened([.init(.question, "Allow?")], [.init(.question, "Track?"), .init(.question, "Allow?")]) == ["\"Track?\""])
    }

    @Test func aCoverIsTheSameOneCoveredAndUncovered() {
        #expect(opened([covered, .init(.sheet, "Edit")], [.init(.cover, "Reader")]).isEmpty)
        #expect(opened([.init(.cover, "Reader")], [covered, .init(.sheet, "News")]) == ["\"News\""])
        #expect(opened([.init(.cover, "Reader")], [covered, .init(.cover, "News")]) == ["\"News\""])
    }

    @Test func whatOpensWithNoWordsYetIsStillReported() {
        #expect(opened([], [.init(.sheet, nil)]) == ["something with no words yet"])
        #expect(opened([.init(.sheet, "Moby-Dick")], [covered, .init(.sheet, nil)]) == ["something with no words yet"])
        #expect(opened([.init(.sheet, "Loading")], [.init(.sheet, "Moby-Dick"), .init(.sheet, nil)]) == ["something with no words yet"])
        #expect(opened([.init(.sheet, nil)], [.init(.sheet, nil)]).isEmpty)
    }

    @Test func whatOpensAsSomethingElseClosesIsReported() {
        #expect(opened([covered, .init(.sheet, "Edit")], [.init(.sheet, "Moby-Dick"), .init(.question, "Allow?")]) == ["\"Allow?\""])
        #expect(opened([.init(.sheet, "Moby-Dick")], [.init(.cover, "Moby-Dick")]) == ["\"Moby-Dick\""])
        // The one on top closed, and the sheet under it has its words back.
        #expect(opened([covered, .init(.sheet, "Edit")], [.init(.sheet, "Moby-Dick")]).isEmpty)
    }

    /// Which one is new isn't always in the words, and a wrong name sends a person to the wrong screen.
    @Test func wordsAloneNameOnlyWhatIsCertain() {
        func opened(_ before: [String?], _ now: [String?]) -> [String] { named(FeelUnasked.check(before: before, now: now, seconds: 4)) }
        #expect(opened(["Allow?"], ["News", "Allow?"]) == ["\"News\""])
        #expect(opened(["Saved"], ["Saved", "Saved"]) == ["\"Saved\""])
        #expect(opened([], ["News", "Allow?"]) == ["\"News\"", "\"Allow?\""])
        #expect(opened(["News"], [nil, "News"]) == ["something"])
        #expect(opened(["Loading"], ["Moby-Dick", "News"]) == ["something"])
        #expect(opened(["Loading"], ["Moby-Dick", nil]) == ["something"])
        #expect(opened(["Loading", "Saved"], ["Moby-Dick", "Saved", "Saved"]) == ["something"])
        #expect(opened(["News", "Allow?"], [nil, "News", "Allow?"]) == ["something"])
        #expect(opened(["Moby-Dick"], [nil, nil, "News"]) == ["something", "something"])
        #expect(opened(["Loading"], ["Moby-Dick"]).isEmpty)
        #expect(opened([nil], ["Moby-Dick"]).isEmpty)
    }

    @Test func aPutAwayButtonIsKnownByItsWholeName() {
        #expect(["Not now", "Got it!", "Close", "No thanks"].allSatisfy(FeelUnasked.putsAway))
        #expect(["Close account", "Skip to step 2", "Later today", "Open"].allSatisfy { !FeelUnasked.putsAway($0) })
    }
}
