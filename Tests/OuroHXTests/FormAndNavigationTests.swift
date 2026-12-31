@testable import OuroHX
import SwiftUI
import Testing

private let styles: [(String, OuroHXStyle)] = OuroThemeName.allCases.flatMap { name in
    [ColorScheme.light, .dark].flatMap { scheme in
        [ColorSchemeContrast.standard, .increased].map { contrast in
            ("\(name.rawValue) \(scheme == .dark ? "dark" : "light")\(contrast == .increased ? " increased" : "")",
             OuroHXStyle(theme: OuroTokens.theme(name), scheme: scheme, contrast: contrast))
        }
    }
}

private func ratio(_ a: Color.Resolved, _ b: Color.Resolved) -> Double { OuroColor.contrastRatio(a, b) }
private func text(_ style: OuroHXStyle) -> Double { style.contrast == .increased ? 7 : 5 }

// MARK: OuroField

@Suite struct OuroFieldTests {
    @Test func aControlIsNamedByItsLabelWithRequired() {
        #expect(OuroFieldMetrics.name("Servings", required: false) == "Servings")
        #expect(OuroFieldMetrics.name("Servings", required: true) == "Servings, required")
    }

    /// The error is heard before the description, and each is a sentence.
    @Test func theHintReadsTheErrorThenTheDescription() {
        #expect(OuroFieldMetrics.hint(description: "How many it feeds", error: "Enter a number") == "Error: Enter a number. How many it feeds.")
        #expect(OuroFieldMetrics.hint(description: "One a week.", error: nil) == "One a week.")
        #expect(OuroFieldMetrics.hint(description: " ", error: "") == nil)
    }

    @Test func anEmptyErrorMeansValid() {
        #expect(!OuroFieldMetrics.isInvalid(nil))
        #expect(!OuroFieldMetrics.isInvalid(""))
        #expect(OuroFieldMetrics.isInvalid("Required"))
    }
}

// MARK: OuroSwitch

@Suite struct OuroSwitchTests {
    @Test func theTrackIsAppleSizedToTouchAndNeverBelowATargetRow() {
        #expect(OuroSwitchMetrics.trackSize(.touch) == CGSize(width: 52, height: 32))
        #expect(OuroSwitchMetrics.trackSize(.pointer) == CGSize(width: 40, height: 24))
        #expect(OuroSwitchMetrics.rowMinHeight(.touch) == 44)
        #expect(OuroSwitchMetrics.rowMinHeight(.touch) >= OuroSwitchMetrics.trackSize(.touch).height)
    }

    @Test func theThumbSlidesToTheEndAndStretchesWhenPressedExceptUnderReduceMotion() {
        for input in [OuroInput.touch, .pointer] {
            let off = OuroSwitchMetrics.thumbOffset(isOn: false, input: input, pressed: false, reduceMotion: false)
            let on = OuroSwitchMetrics.thumbOffset(isOn: true, input: input, pressed: false, reduceMotion: false)
            #expect(off < 0 && on > 0 && off == -on)
            let side = OuroSwitchMetrics.thumbSide(input)
            #expect(OuroSwitchMetrics.thumbWidth(input: input, pressed: false, reduceMotion: false) == side)
            #expect(OuroSwitchMetrics.thumbWidth(input: input, pressed: true, reduceMotion: false) == side + OuroSwitchMetrics.pressStretch)
            #expect(OuroSwitchMetrics.thumbWidth(input: input, pressed: true, reduceMotion: true) == side)
            // Stretched, the thumb stays inside the track.
            let stretched = OuroSwitchMetrics.thumbOffset(isOn: true, input: input, pressed: true, reduceMotion: false)
            #expect(stretched + OuroSwitchMetrics.thumbWidth(input: input, pressed: true, reduceMotion: false) / 2 <= OuroSwitchMetrics.trackSize(input).width / 2 - OuroSwitchMetrics.thumbInset + 0.0001)
        }
    }

    @Test func voiceOverHearsOnOrOff() {
        #expect(OuroSwitchMetrics.value(isOn: true) == "On")
        #expect(OuroSwitchMetrics.value(isOn: false) == "Off")
    }

    @Test func aTurnIsALightTap() {
        #expect(OuroHapticMoment.turned.feedback == .impact(weight: .light, intensity: 1))
    }

    @Test func everyThemeAndModeReadsAtContrast() {
        for (name, style) in styles {
            let p = OuroSwitchPalette(style: style)
            #expect(ratio(p.label, p.surface) >= text(style), "\(name) label")
            #expect(ratio(p.description, p.surface) >= text(style), "\(name) description")
            #expect(ratio(p.error, p.surface) >= text(style), "\(name) error")
            #expect(ratio(p.onTrack, p.surface) >= 2.99, "\(name) on track")
            #expect(ratio(p.onThumb, p.onTrack) >= 2.99, "\(name) thumb on the on track")
            #expect(ratio(p.offEdge, p.surface) >= 2.99, "\(name) off track")
            #expect(ratio(p.offThumb, p.surface) >= 2.99, "\(name) off thumb")
            #expect(ratio(p.invalidEdge, p.surface) >= 2.99, "\(name) invalid edge")
            #expect(ratio(p.ring, p.surface) >= 2.99, "\(name) focus ring")
        }
    }
}

// MARK: OuroSelect

@Suite struct OuroSelectTests {
    private let options = [
        OuroSelectOption("Starter", value: 1),
        OuroSelectOption("Main", value: 2),
        OuroSelectOption("Dessert", value: 3, disabled: true),
    ]

    @Test func theBoxShowsTheChoiceOrThePlaceholder() {
        #expect(OuroSelectMetrics.shown(2, options: options, placeholder: "Choose") == "Main")
        #expect(OuroSelectMetrics.shown(nil, options: options, placeholder: "Choose") == "Choose")
        #expect(OuroSelectMetrics.shown(nil, options: options, placeholder: nil) == OuroSelectMetrics.defaultPlaceholder)
        #expect(OuroSelectMetrics.shown(9, options: options, placeholder: nil) == OuroSelectMetrics.defaultPlaceholder)
    }

    @Test func voiceOverHearsTheChoiceOrNoSelection() {
        #expect(OuroSelectMetrics.value(1, options: options) == "Starter")
        #expect(OuroSelectMetrics.value(nil, options: options) == "No selection")
    }

    @Test func aKeyOpensItsMenuOnTheChoiceCountingOnlyWhatCanBeChosen() {
        let options = [OuroSelectOption("Starter", value: 1, disabled: true), OuroSelectOption("Main", value: 2), OuroSelectOption("Dessert", value: 3)]
        #expect(OuroSelectMetrics.highlighted(3, options: options) == 1)
        #expect(OuroSelectMetrics.highlighted(nil, options: options) == 0)
        #expect(OuroSelectMetrics.highlighted(1, options: options) == 0)
        #expect(OuroSelectMetrics.highlighted(1, options: [options[0]]) == nil)
    }

    @Test func itsBoxIsATextFieldsAtTheTouchTarget() {
        #expect(OuroSelectMetrics.minimumHeight == OuroTextFieldMetrics.minimumHeight(.md))
        #expect(OuroSelectMetrics.minimumHeight >= 44)
        #expect(options[2].disabled && !options[0].disabled)
        #expect(options.map(\.id) == [1, 2, 3])
    }

    @Test func everyThemeAndModeUsesATextFieldsReadableChrome() {
        for (name, style) in styles {
            let p = OuroTextFieldPalette(style: style)
            #expect(ratio(p.text, p.surface) >= text(style), "\(name) chosen text")
            #expect(ratio(p.placeholder, p.surface) >= text(style), "\(name) placeholder")
            #expect(ratio(p.edge, p.surface) >= 2.99, "\(name) edge")
        }
    }
}

// MARK: OuroTabs

@Suite struct OuroTabsTests {
    @Test func aTabIs44PointsToTouch() {
        #expect(OuroTabsMetrics.tabHeight(.touch) == 44)
        #expect(OuroTabsMetrics.tabHeight(.pointer) == 36)
    }

    @Test func voiceOverHearsWhereATabStands() {
        #expect(OuroTabsMetrics.position(index: 1, count: 3) == "Tab 2 of 3")
    }

    @Test func arrowsSkipDisabledTabsAndWrap() {
        let disabled: Set<Int> = [1]
        let skip: (Int) -> Bool = { disabled.contains($0) }
        #expect(OuroTabsMetrics.neighbor(of: 0, count: 4, forward: true, isDisabled: skip) == 2)
        #expect(OuroTabsMetrics.neighbor(of: 2, count: 4, forward: false, isDisabled: skip) == 0)
        #expect(OuroTabsMetrics.neighbor(of: 3, count: 4, forward: true, isDisabled: skip) == 0)
        #expect(OuroTabsMetrics.neighbor(of: 0, count: 4, forward: false, isDisabled: skip) == 3)
        #expect(OuroTabsMetrics.neighbor(of: 0, count: 1, forward: true, isDisabled: skip) == nil)
        #expect(OuroTabsMetrics.neighbor(of: 0, count: 2, forward: true, isDisabled: { _ in true }) == nil)
        #expect(OuroTabsMetrics.neighbor(of: 7, count: 2, forward: true, isDisabled: { _ in false }) == nil)
    }

    @Test func homeAndEndGoToTheFirstAndLastEnabledTab() {
        let disabled: Set<Int> = [0, 3]
        #expect(OuroTabsMetrics.edge(count: 4, last: false) { disabled.contains($0) } == 1)
        #expect(OuroTabsMetrics.edge(count: 4, last: true) { disabled.contains($0) } == 2)
        #expect(OuroTabsMetrics.edge(count: 0, last: false) { _ in false } == nil)
    }

    @Test func everyThemeAndModeReadsAtContrast() {
        for (name, style) in styles {
            let p = OuroTabsPalette(style: style)
            #expect(ratio(p.selected, p.surface) >= text(style), "\(name) selected tab")
            #expect(ratio(p.unselected, p.surface) >= text(style), "\(name) unselected tab")
            #expect(ratio(p.line, p.surface) >= 2.99, "\(name) selected line")
            #expect(ratio(p.ring, p.surface) >= 2.99, "\(name) focus ring")
            #expect(ratio(p.rule, p.surface) > 1, "\(name) rule")
        }
    }
}

// MARK: OuroDialog

@Suite struct OuroDialogTests {
    @Test func actionsStackOnAPhoneAndAtLargeText() {
        #expect(OuroDialogMetrics.stacksActions(compactWidth: true, typeSize: .large))
        #expect(OuroDialogMetrics.stacksActions(compactWidth: false, typeSize: .accessibility1))
        #expect(!OuroDialogMetrics.stacksActions(compactWidth: false, typeSize: .large))
    }

    /// Core's tokens: a dialog moves over `slow`; under Reduce Motion it only fades, over the shorter `base`.
    @Test func aDialogMovesOverSlowAndOnlyFadesUnderReduceMotion() {
        #expect(OuroDialogMetrics.motion(reduceMotion: false) == .curve(OuroMotion.cssEase, duration: OuroTokens.Duration.slow))
        #expect(OuroDialogMetrics.motion(reduceMotion: true) == .curve(OuroMotion.cssEase, duration: OuroTokens.Duration.base))
        #expect(OuroDialogMetrics.arrivalScale < 1)
    }

    @Test func theCloseButtonIsATouchTargetAndNamed() {
        #expect(OuroDialogMetrics.closeTarget >= 44)
        #expect(OuroDialogMetrics.closeLabel == "Close")
        #expect(OuroDialogMetrics.maxWidth == 448)
    }

    /// Core's `Dialog` content slot: "it scrolls when taller than the screen".
    @Test func aDialogScrollsOnlyWhenItIsTallerThanItsRoom() {
        func scrolling(_ content: CGFloat, actions: CGFloat = 44, room: CGFloat?, large: Bool = false) -> OuroDialogMetrics.Scrolling {
            OuroDialogMetrics.scrolling(header: 50, content: content, actions: actions, room: room, accessibilitySize: large)
        }
        let height = OuroDialogMetrics.height(header: 50, content: 300, actions: 44)
        #expect(height == 474)
        #expect(scrolling(300, room: height) == .nothing)
        #expect(scrolling(300, room: nil, large: true) == .nothing)
        #expect(scrolling(300, room: height - 1) == .content)
        #expect(scrolling(300, room: height - 1, large: true) == .everything)
        // No content to scroll, or no room left for it: the question and the buttons scroll together.
        #expect(scrolling(0, actions: 400, room: 300) == .everything)
        #expect(scrolling(300, room: 200) == .everything)
        #expect(OuroDialogMetrics.height(header: 50, content: 0, actions: 44) == 158)
    }

    @Test func aDialogIsCentredUnlessAToastWouldCoverIt() {
        let alone = OuroDialogMetrics.placement(height: 300, area: 800, toasts: nil)
        #expect(alone.top == 250 && alone.room == 768)
        #expect(OuroDialogMetrics.placement(height: 300, area: 800, toasts: 90).top == 250)
        let under = OuroDialogMetrics.placement(height: 700, area: 800, toasts: 90)
        #expect(under.top == 90 && under.room == 694)
        // Cut to that room it stays there, rather than moving back up under the toast.
        #expect(OuroDialogMetrics.placement(height: 694, area: 800, toasts: 90).top == 90)
    }

    @Test func toastsMoveUpOnlyWhereADialogHasNoRoomBelowThem() {
        #expect(OuroDialogMetrics.toastLift(toasts: 90, area: 800, accessibilitySize: true) == 0)
        #expect(OuroDialogMetrics.toastLift(toasts: nil, area: 200, accessibilitySize: false) == 0)
        let lift = OuroDialogMetrics.toastLift(toasts: 90, area: 200, accessibilitySize: false)
        #expect(200 - OuroDialogMetrics.margin - (90 - lift) == OuroDialogMetrics.leastRoom(accessibilitySize: false))
        #expect(OuroDialogMetrics.toastLift(toasts: 90, area: 60, accessibilitySize: false) == 90)
    }

    @Test @MainActor func aDialogHearsOnlyOfTheToastsDrawnOverIt() {
        let model = OuroToastModel(), sheet = UUID(), first = UUID(), second = UUID()
        model.setReach(120, of: nil)
        #expect(model.reach(of: nil) == 120 && model.reach(of: sheet) == nil)
        model.enter(sheet)
        #expect(model.reach(of: nil) == nil)
        model.setReach(nil, of: nil)
        model.setReach(200, of: sheet)
        #expect(model.reach(of: sheet) == 200)
        model.setLift(30, for: sheet, by: first)
        model.setLift(50, for: sheet, by: second)
        #expect(model.lift(of: sheet) == 50 && model.lift(of: nil) == 0)
        model.setLift(0, for: sheet, by: second)
        #expect(model.lift(of: sheet) == 30)
    }

    @Test func aToastStillInSightKeepsCountingDown() {
        #expect(!OuroToastMetrics.isOutOfSight(lift: 0, room: 80))
        #expect(!OuroToastMetrics.isOutOfSight(lift: OuroToastMetrics.gap, room: 80), "its words are still whole")
        #expect(OuroToastMetrics.isOutOfSight(lift: OuroToastMetrics.gap + OuroToastMetrics.inset + 1, room: 80), "its first line goes under the clock")
        #expect(!OuroToastMetrics.isOutOfSight(lift: 60, below: 70, room: 80), "over a sheet's header, still on the sheet")
        #expect(!OuroToastMetrics.isOutOfSight(lift: 0, below: -40, room: 80), "scrolled off a sheet by hand, with no dialog open")
        #expect(OuroToastMetrics.isOutOfSight(lift: 60, below: -20, room: 200), "scrolled up a little, then moved away by a dialog")
        #expect(!OuroToastMetrics.isOutOfSight(lift: 60, below: -80, room: 80), "wholly scrolled off before the dialog opened")
    }

    @Test func aDialogKeepsToAShortSheetButNotToARow() {
        #expect(OuroDialogMetrics.limits(scrim: 800, whole: nil))
        #expect(OuroDialogMetrics.limits(scrim: 280, whole: 280), "all of a short sheet")
        #expect(!OuroDialogMetrics.limits(scrim: 280, whole: 800), "a card on a screen")
        #if os(macOS)
        #expect(OuroDialogMetrics.limits(scrim: 100, whole: 100), "a small window")
        #else
        #expect(!OuroDialogMetrics.limits(scrim: 44, whole: 44), "a row that is a view of its own")
        #endif
        #expect(!OuroDialogMetrics.limits(scrim: 280, whole: nil))
    }

    @Test func theScrimIsDarkerInDark() {
        #expect(OuroDialogMetrics.scrimOpacity(scheme: .dark) > OuroDialogMetrics.scrimOpacity(scheme: .light))
    }

    /// The dialog's words sit on the sheet's surface, so the sheet's palette is its contrast.
    @Test func everyThemeAndModeReadsAtContrast() {
        for (name, style) in styles {
            let p = OuroSheetPalette(style: style)
            #expect(ratio(p.title, p.surface) >= text(style), "\(name) title")
            #expect(ratio(p.description, p.surface) >= text(style), "\(name) description")
        }
    }

    @Test func aDestructiveConfirmationWarnsWithAHaptic() {
        #expect(OuroHapticMoment.warned.feedback == .warning)
    }
}

// MARK: Rendering

@Suite @MainActor struct OuroFormAndNavigationRenderTests {
    private func renders(_ view: some View, scheme: ColorScheme, typeSize: DynamicTypeSize = .large) -> Bool {
        let framed = view
            .padding(16)
            .frame(width: 390)
            .background(Color(OuroInk.r(OuroHXStyle(theme: OuroTokens.pearl, scheme: scheme, contrast: .standard).colors.background)))
            .environment(\.colorScheme, scheme)
            .environment(\.dynamicTypeSize, typeSize)
            .ouroTheme(.pearl)
        let renderer = ImageRenderer(content: framed)
        return renderer.cgImage != nil
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func everyComponentDrawsInEachScheme(scheme: ColorScheme) {
        for typeSize in [DynamicTypeSize.large, .accessibility5] {
            #expect(renders(OuroSwitch("Nightly backups", isOn: .constant(true), description: "At 2 a.m.", error: "Turn it on.", required: true), scheme: scheme, typeSize: typeSize))
            #expect(renders(OuroSwitch("Wi-Fi", isOn: .constant(false), hideLabel: true), scheme: scheme, typeSize: typeSize))
            #expect(renders(OuroField("Servings", description: "How many.", error: "Enter a number.", required: true) { Text("4") }, scheme: scheme, typeSize: typeSize))
            #expect(renders(OuroSelect("Course", selection: .constant(Optional<Int>.none), placeholder: "Choose", description: "Menu", error: "Pick one", required: true, options: [OuroSelectOption("Main", value: 1)]), scheme: scheme, typeSize: typeSize))
            #expect(renders(OuroSelect("Course", selection: .constant(1), options: [OuroSelectOption("Main", value: 1)]), scheme: scheme, typeSize: typeSize))
            #expect(renders(OuroTabs("Recipe", selection: .constant(1), tabs: [OuroTab("A", value: 1), OuroTab("B", value: 2, disabled: true)]) { Text("Panel \($0)") }, scheme: scheme, typeSize: typeSize))
            #expect(renders(OuroDialog("Rename", description: "Pick a name.", onClose: {}) { Text("Body") } actions: { OuroButton("Done") {} }, scheme: scheme, typeSize: typeSize))
            #expect(renders(OuroConfirmDialog("Delete recipe?", description: "This can't be undone.", confirmLabel: "Delete", tone: .destructive, loading: true, onCancel: {}, onConfirm: {}), scheme: scheme, typeSize: typeSize))
        }
    }
}
