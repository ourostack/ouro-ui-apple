import Foundation
import OuroHXTesting
import Testing

/// Every claim in core's vendored component claim set (`OuroHXClaims.components`) has a named Swift test here, and
/// every named test exists. A claim added to core fails this until a test proves it.
@Suite struct ClaimCoverageTests {
    /// Claim id to the tests that prove it: `File.swift: name`, paths from the repository root.
    static let proofs: [String: [String]] = [
        "target.touch": [
            "Tests/OuroHXTests/ComponentTests.swift: TouchTargetTests",
            "Tests/OuroHXTests/ComponentTests.swift: TextFieldMetricsTests",
            "Tests/OuroHXTests/ComponentTests.swift: ChoiceMetricsTests",
            "Examples/OuroHXGallery/UITests/ComponentClaimTests.swift: testEveryControlIs44Points",
            "Examples/OuroHXGallery/UITests/ComponentClaimTests.swift: testEveryComponentPagePassesTheAccessibilityAudit",
        ],
        "motion.reduced": ["Tests/OuroHXTests/ComponentTests.swift: ComponentMotionTests", "Tests/OuroHXTests/ComponentTests.swift: ChoiceMetricsTests", "Tests/OuroHXTests/ComponentTests.swift: LoadingMetricsTests", "Tests/OuroHXTests/ComponentTests.swift: SyncStatusTests"],
        "name.spoken": [
            "Tests/OuroHXTests/ComponentTests.swift: AvatarMetricsTests",
            "Tests/OuroHXTests/ComponentTests.swift: LoadingMetricsTests",
            "Tests/OuroHXTests/ComponentTests.swift: PageHeaderMetricsTests",
            "Examples/OuroHXGallery/UITests/ComponentClaimTests.swift: testVoiceOverLabels",
            "Examples/OuroHXGallery/UITests/ComponentClaimTests.swift: testEveryComponentPagePassesTheAccessibilityAudit",
        ],
        "text.reflows": [
            "Examples/OuroHXGallery/UITests/ComponentClaimTests.swift: testEveryComponentPagePassesTheAccessibilityAudit",
            "Examples/OuroHXGallery/UITests/ComponentClaimTests.swift: testAnEmptyStatesActionSpansTheWidthAtAccessibilitySizes",
            "Tests/OuroHXTests/ComponentTests.swift: BadgeMetricsTests",
            "Tests/OuroHXTests/ComponentTests.swift: CardMetricsTests",
            "Tests/OuroHXTests/ComponentTests.swift: ItemMetricsTests",
            "Tests/OuroHXTests/ComponentTests.swift: AvatarMetricsTests",
            "Tests/OuroHXTests/ComponentTests.swift: DisplayMetricsTests",
            "Tests/OuroHXTests/ComponentTests.swift: TextFieldMetricsTests",
            "Tests/OuroHXTests/ComponentTests.swift: ChoiceMetricsTests",
            "Tests/OuroHXTests/ComponentTests.swift: PageHeaderMetricsTests",
        ],
        "contrast.text": [
            "Tests/OuroHXTests/ComponentTests.swift: ContrastTests",
            "Tests/OuroHXTests/ComponentSnapshotTests.swift: ComponentSnapshotTests",
        ],
        "announce.urgency": ["Tests/OuroHXTests/ComponentTests.swift: AnnouncementTests", "Tests/OuroHXTests/ComponentTests.swift: SyncStatusTests"],
        "toast.action-stays": [
            "Tests/OuroHXTests/ComponentTests.swift: ToastTests",
            "Examples/OuroHXGallery/UITests/ComponentClaimTests.swift: testAToastWithAnActionWaits",
        ],
        "content.holds-still": [
            "Tests/OuroHXTests/ImmersiveControlsTests.swift: contentHoldsStill",
        ],
        "dismiss.reachable": [
            "Examples/OuroHXGallery/UITests/ComponentClaimTests.swift: testCloseControlsClose",
            "Examples/OuroHXGallery/UITests/ComponentClaimTests.swift: testAToastShowsAboveASheet",
        ],
        "name.well-formed": [
            "Tests/OuroHXTests/AccessibleNameTests.swift: AccessibleNameTests",
            "Tests/OuroHXTests/ComponentNameTests.swift: ComponentNameTests",
            "Tests/OuroA2UITests/ComposedNameTests.swift: ComposedNameTests",
            "Tests/OuroA2UITests/ConformanceTests.swift: ConformanceTests",
        ],
        "theme.same-tree": [
            "Tests/OuroHXTests/SameTreeTests.swift: SameTreeTests",
            "Examples/OuroHXGallery/UITests/SameTreeTests.swift: testEveryPageReadsTheSameTreeInEveryTheme",
        ],
        "keyboard.operable": [
            "Tests/OuroHXTests/FormAndNavigationTests.swift: arrowsSkipDisabledTabsAndWrap",
            "Tests/OuroHXTests/ChatSurfaceTests.swift: arrowsStopAtTheEndsAndHomeAndEndJump",
            "Tests/OuroHXTests/ChatSurfaceTests.swift: returnSendsAndShiftReturnStartsALine",
            "Examples/OuroHXGallery/UITests/KeyboardAndFocusTests.swift: testEscapeClosesTheSheetTheDialogsAndTheSelect",
            "Tests/OuroHXTests/ReplayKitTests.swift: doesWhatTheSpecSays",
            "Examples/OuroHXGallery/UITests/JumpFocusTests.swift: testSpaceOnJumpToLatestMovesTheFocusToTheEndOfTheConversation",
            "Tests/OuroHXTests/ReplayKeyboardTests.swift: keysPressTheFocusedControl",
        ],
        "focus.order": [
            "Tests/OuroHXTests/ReplayKeyboardTests.swift: tabReachesEveryControlInOrderAndBack",
            "Examples/OuroHXGallery/UITests/TabWalkTests.swift: testTabWalksAPagesControlsInOrderAndBack",
            "Tests/OuroHXTests/ReplayKitTests.swift: doesWhatTheSpecSays",
            "Examples/OuroHXGallery/UITests/KeyboardAndFocusTests.swift: testTheSheetAndTheDialogsReadTheirSpecsFocusOrder",
            "Examples/OuroHXGallery/UITests/KeyboardAndFocusTests.swift: testTabAndShiftTabWalkTheFieldsInReadingOrder",
        ],
        "focus.returns": [
            "Examples/OuroHXGallery/UITests/KeyboardAndFocusTests.swift: testFocusReturnsToWhatOpenedIt",
            "Tests/OuroHXTests/ReplayKitTests.swift: doesWhatTheSpecSays",
        ],
    ]

    /// Claims core has merged but the vendored claim set doesn't hold yet, to the tests that already prove them. They
    /// count once it does: Ouro Current updates it by itself and can't move them into `proofs`.
    static let ahead: [String: [String]] = [:]

    static var root: URL { URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() }

    @Test func everyClaimHasAProofAndNoProofNamesAMissingClaim() throws {
        let ids = try OuroHXClaims.components().claims.map(\.id)
        #expect(!ids.isEmpty)
        for id in ids {
            #expect(!(Self.proofs[id] ?? Self.ahead[id] ?? []).isEmpty, "claim \(id) has no Swift test. Fix: write one and list it in ClaimCoverageTests.proofs.")
        }
        for id in Self.proofs.keys { #expect(ids.contains(id), "\(id) is not in the vendored claim set") }
    }

    @Test func everyNamedProofExists() throws {
        for (id, proofs) in Self.proofs.merging(Self.ahead, uniquingKeysWith: +) {
            for proof in proofs {
                let parts = proof.components(separatedBy: ": ")
                let source = try String(contentsOf: Self.root.appending(path: parts[0]), encoding: .utf8)
                #expect(source.contains("func \(parts[1])") || source.contains("struct \(parts[1])") || source.contains("class \(parts[1])"), "\(id): \(proof) does not exist")
            }
        }
    }
}
