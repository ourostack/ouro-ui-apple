import Testing
@testable import OuroFeelCore

/// Trees as XCTest printed them on an iOS 26.5 simulator, with the layers inside them left out.
@Suite struct FeelLayersTests {
    private let page = """
     →Application, 0x105001, pid: 7624, label: 'Feel Fixture'
        Window (Main), 0x108834640, {{0.0, 0.0}, {402.0, 874.0}}
          Other, 0x108001, {{0.0, 0.0}, {402.0, 874.0}}
            Other, 0x108002, {{-402.0, -874.0}, {1206.0, 2622.0}}, identifier: 'PopoverDismissRegion', label: 'dismiss popup'
            StaticText, 0x108003, {{155.2, 414.0}, {91.7, 33.7}}, identifier: 'unasked.title', label: 'Kitchen'
            Button, 0x108004, {{156.3, 467.7}, {89.3, 20.3}}, identifier: 'unasked.ask', label: 'What's new'

    """
    private let end = """
        Window, 0x109001, {{0.0, 0.0}, {402.0, 874.0}}
          Other, 0x109002, {{0.0, 0.0}, {402.0, 874.0}}
            Button, 0x109003, {{0.0, 0.0}, {40.0, 20.0}}, label: 'Another window'
    Path to element:
     →Application, 0x105001, pid: 7624, label: 'Feel Fixture'
    """

    @Test func aPageAloneIsOneLayer() {
        #expect(FeelLayers.titles(page + end) == ["Kitchen"])
    }

    @Test func aSheetIsASecondLayerByItsFirstWords() {
        let sheet = """
              Other, 0x108005, {{0.0, 0.0}, {402.0, 874.0}}
                Button, 0x108006, {{164.5, 410.2}, {73.0, 24.0}}, label: 'Sheet Grabber', value: Half screen
                StaticText, 0x108007, {{105.0, 595.1}, {192.0, 19.5}}, identifier: 'unasked.news', label: 'You might meet a pal's pal'
                Button, 0x108008, {{181.2, 634.0}, {40.0, 19.5}}, label: 'Got it'

        """
        #expect(FeelLayers.titles(page + sheet + end) == ["Kitchen", "You might meet a pal's pal"])
    }

    @Test func anEmptyLayerIsNotCountedAndAnAlertIsNamedByItsTitle() {
        let alert = """
              Other, 0x108009, {{0.0, 0.0}, {402.0, 874.0}}
              Other, 0x10800a, {{0.0, 0.0}, {402.0, 874.0}}
                Alert, 0x10800b, {{41.0, 388.0}, {320.0, 126.0}}, label: 'What's new'

        """
        #expect(FeelLayers.titles(page + alert + end) == ["Kitchen", "What's new"])
    }

    @Test func aLabelStopsAtItsValueAndCanRunOverLines() {
        let sheet = """
              Other, 0x10800c, {{0.0, 0.0}, {402.0, 874.0}}
                Button, 0x10800d, {{0.0, 0.0}, {98.0, 54.0}}, label: 'Drop', Selected
                StaticText, 0x10800e, {{0.0, 0.0}, {98.0, 54.0}}, label: 'One
        two'

        """
        #expect(FeelLayers.titles(page + sheet + end) == ["Kitchen", "Drop"])
    }

    @Test func whatIsStillLoadingIsOpenAndThePageIsTheFirstLayer() {
        let loading = """
              Other, 0x10800f, {{0.0, 0.0}, {402.0, 874.0}}
                ActivityIndicator, 0x108010, {{191.0, 600.0}, {20.0, 20.0}}, label: 'In progress'

        """
        #expect(FeelLayers.overPage(page + end) == [])
        #expect(FeelLayers.overPage(page + loading + end) == [FeelOpen(.sheet, nil)])
        let wordless = """
             →Application, 0x105001, pid: 7624, label: 'Feel Fixture'
                Window (Main), 0x108834640, {{0.0, 0.0}, {402.0, 874.0}}
                  Other, 0x108011, {{0.0, 0.0}, {402.0, 874.0}}
                  Other, 0x108012, {{0.0, 0.0}, {402.0, 874.0}}
                    Alert, 0x108013, {{41.0, 388.0}, {320.0, 126.0}}, label: 'What's new'

        """
        #expect(FeelLayers.overPage(wordless + end) == [FeelOpen(.alert, "What's new")])
        #expect(FeelLayers.overPage("") == nil)
    }

    /// Run 52780371244: a UIKit sheet that opened over a sheet with the same words.
    @Test func aCoveredSheetIsStillOpenWithoutItsWords() {
        let stacked = """
              Other, 0x10a039400, {{0.0, 0.0}, {402.0, 874.0}}
                Other, 0x10a039540, {{-402.0, -874.0}, {1206.0, 2622.0}}, identifier: 'PopoverDismissRegion', label: 'dismiss popup'
              Other, 0x10a039680, {{0.0, 0.0}, {402.0, 874.0}}
                Other, 0x10a0397c0, {{-402.0, -874.0}, {1206.0, 2622.0}}, identifier: 'PopoverDismissRegion', label: 'dismiss popup'
                Other, 0x10a039900, {{8.0, 545.3}, {386.0, 320.7}}
                  StaticText, 0x10a039f40, {{105.0, 660.2}, {192.0, 19.5}}, identifier: 'unasked.news', label: 'You might meet a pal's pal'

        """
        #expect(FeelLayers.overPage(page + stacked + end) == [FeelOpen(.sheet, nil), FeelOpen(.sheet, "You might meet a pal's pal")])
    }

    /// The same run: a full-screen cover that took the place of the sheet the person had open.
    @Test func aCoverIsNotTheSheetItReplaced() {
        let sheet = """
              Other, 0x10a1eaa80, {{0.0, 0.0}, {402.0, 874.0}}
                Other, 0x10a1eabc0, {{-402.0, -874.0}, {1206.0, 2622.0}}, identifier: 'PopoverDismissRegion', label: 'dismiss popup'
                Other, 0x10a1ead00, {{8.0, 415.0}, {386.0, 451.0}}
                  StaticText, 0x10a1eb340, {{105.0, 595.1}, {192.0, 19.5}}, identifier: 'unasked.news', label: 'You might meet a pal's pal'

        """
        let cover = """
              Other, 0x10a141680, {{0.0, 0.0}, {402.0, 874.0}}
                Other, 0x10a141180, {{0.0, 0.0}, {402.0, 874.0}}
                  Other, 0x10a141400, {{0.0, 0.0}, {402.0, 874.0}}
                    StaticText, 0x10a1412c0, {{101.0, 420.7}, {200.0, 20.3}}, identifier: 'unasked.news', label: 'You might meet a pal's pal'

        """
        let before = FeelLayers.overPage(page + sheet + end) ?? [], now = FeelLayers.overPage(page + cover + end) ?? []
        #expect(before.map(\.kind) == [.sheet] && now.map(\.kind) == [.cover])
        #expect(FeelUnasked.check(before: before, now: now, seconds: 4).detections.count == 1)
    }

    @Test func anythingElseIsNotAReading() {
        #expect(FeelLayers.titles("") == nil)
        #expect(FeelLayers.titles("Application 'x' is not running") == nil)
    }
}
