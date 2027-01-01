@testable import OuroHX
import Foundation
import SwiftUI
import Testing

/// Core's component specs (`standard/hx/components/*.spec.json`, vendored in `Specs/` and pinned by hash in
/// `core-provenance.json`) against what this package draws: every number in a spec's `metrics` is either the same
/// number here or excused below with the reason, so a spec that changes in core fails here until Apple keeps pace.
@Suite struct ComponentSpecTests {
    static let root = Bundle.module.url(forResource: "Specs", withExtension: nil)!

    struct Spec: Decodable {
        struct Platform: Decodable { let type: String }
        let name: String
        let metrics: [String: Double]?
        let platforms: [String: Platform]
    }

    static func load(_ name: String) throws -> Spec {
        try JSONDecoder().decode(Spec.self, from: Data(contentsOf: root.appending(path: "\(name).spec.json")))
    }

    static var vendored: [String] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return files.filter { $0.hasSuffix(".spec.json") }.map { String($0.dropLast(".spec.json".count)) }.sorted()
    }

    /// Each spec's metrics as this package has them.
    static let apple: [String: [String: Double]] = [
        "avatar": [
            "xs": OuroAvatarMetrics.side(.xs), "sm": OuroAvatarMetrics.side(.sm), "md": OuroAvatarMetrics.side(.md),
            "lg": OuroAvatarMetrics.side(.lg), "xl": OuroAvatarMetrics.side(.xl), "xxl": OuroAvatarMetrics.side(.xxl),
            "xxxl": OuroAvatarMetrics.side(.xxxl), "fill": OuroAvatarMetrics.fill, "inkMix": OuroAvatarMetrics.inkMix,
        ],
        "badge": ["minHeight": OuroBadgeMetrics.minimumHeight, "paddingX": OuroBadgeMetrics.horizontalPadding],
        "button": ["minTarget": OuroButtonSize.minimumTarget(on: .touch), "pressScale": OuroTokens.Press.scale],
        "card": [
            "paddingMd": OuroCardMetrics.padding(size: .md, variant: .outline),
            "paddingSm": OuroCardMetrics.padding(size: .sm, variant: .outline),
            "gapMd": OuroCardMetrics.spacing(size: .md), "gapSm": OuroCardMetrics.spacing(size: .sm),
        ],
        "checkbox": [
            "boxTouch": OuroChoiceMetrics.boxSide(.touch), "boxPointer": OuroChoiceMetrics.boxSide(.pointer),
            "rowMinHeightTouch": OuroChoiceMetrics.rowMinHeight(.touch), "gap": OuroChoiceMetrics.boxGap,
            "graphicContrast": OuroColor.increasedLineContrast,
        ],
        "item": [
            "pressableMinHeight": OuroItemMetrics.pressableMinimumHeight,
            "paddingMd": OuroItemMetrics.verticalPadding(.md), "paddingSm": OuroItemMetrics.verticalPadding(.sm),
            "gap": OuroItemMetrics.spacing, "iconTile": OuroItemMetrics.mediaSide(.icon),
            "mediaSm": OuroItemMetrics.mediaSide(.sm), "mediaMd": OuroItemMetrics.mediaSide(.md),
            "mediaLg": OuroItemMetrics.mediaSide(.lg), "outlineInset": OuroItemMetrics.outlineInset,
        ],
        "dialog": ["closeTarget": OuroDialogMetrics.closeTarget],
        "description-list": [
            "stackWidthSm": OuroDisplayMetrics.stackWidth(.sm), "stackWidthMd": OuroDisplayMetrics.stackWidth(.md),
            "termColumnMax": OuroDisplayMetrics.termColumnMaxWidth, "termColumnFraction": OuroDisplayMetrics.termColumnFraction,
            "pairPadding": OuroDisplayMetrics.pairPadding,
        ],
        "page-header": ["gap": OuroPageHeaderMetrics.spacing, "blockGap": OuroPageHeaderMetrics.blockSpacing],
        "progress": ["barHeight": OuroLoadingMetrics.barHeight, "fillContrast": OuroColor.increasedLineContrast],
        "segmented-control": [
            "heightTouch": OuroChoiceMetrics.segmentHeight(.touch), "heightPointer": OuroChoiceMetrics.segmentHeight(.pointer),
            "trackInset": OuroChoiceMetrics.trackInset, "segmentPadding": OuroChoiceMetrics.segmentPadding,
        ],
        "select": [
            "minHeight": OuroSelectMetrics.minimumHeight, "paddingX": OuroTextFieldMetrics.horizontalPadding,
            "edgeContrast": OuroColor.increasedLineContrast,
        ],
        "separator": ["lineWidth": OuroDisplayMetrics.lineWidth(contrast: .standard), "labelGap": OuroDisplayMetrics.labelGap],
        "skeleton": [
            "breatheDelaySeconds": OuroLoadingMetrics.breatheDelay, "lastLineFraction": OuroLoadingMetrics.lastLineFraction,
            "placeholderContrast": OuroLoadingMetrics.placeholderContrast,
        ],
        "spinner": [
            "sm": OuroLoadingMetrics.spinnerSide(.sm), "md": OuroLoadingMetrics.spinnerSide(.md),
            "lg": OuroLoadingMetrics.spinnerSide(.lg),
        ],
        "switch": [
            "rowMinHeightTouch": OuroSwitchMetrics.rowMinHeight(.touch), "gap": OuroSwitchMetrics.gap,
            "graphicContrast": OuroColor.increasedLineContrast,
        ],
        "text-field": [
            "minHeightMd": OuroTextFieldMetrics.minimumHeight(.md), "minHeightLg": OuroTextFieldMetrics.minimumHeight(.lg),
            "paddingX": OuroTextFieldMetrics.horizontalPadding, "edgeContrast": OuroColor.increasedLineContrast,
        ],
        "sync-status": ["speakDelayMs": OuroSyncStatusMetrics.speakDelay / .milliseconds(1)],
        "update-surface": [
            "gap": OuroUpdateSurfaceMetrics.gap, "bannerPaddingX": OuroUpdateSurfaceMetrics.noticePaddingX,
            "bannerPaddingY": OuroUpdateSurfaceMetrics.noticePaddingY, "bannerRowGap": OuroUpdateSurfaceMetrics.noticeRowGap,
            "bannerTonePercent": OuroUpdateSurfaceMetrics.noticeTone * 100, "washPercent": OuroUpdateSurfaceMetrics.wash * 100,
            "target": OuroButtonSize.minimumTarget(on: .touch),
        ],
    ]

    /// Metrics Apple draws differently on purpose, or proves elsewhere, and why.
    static let excused: [String: [String: String]] = [
        "button": ["paddingX": "A capsule needs room for its ends to round: 14, 20 and 24 points by size (OuroButtonSize.horizontalPadding), wider than web's px-4."],
        "dialog": [
            "cornerRadius": "The theme's xl step, 25.2 points in Pearl and 8.4 in Cookbook, so the panel's corner follows the theme.",
            "maxWidthPoints": "448 points (OuroDialogMetrics.maxWidth), web's max-w-md, narrower than core's 512.",
        ],
        "item": ["fillInset": "This row doesn't take a colour of the app's own yet, so it has no such inset. #913 asks for one: compare this then, and delete this line."],
        "select": ["optionMinHeightTouch": "The options are the system's own menu, which sets their height."],
        "switch": [
            "trackWidthTouch": "52 points to touch, near Apple's own switch, 51 wide (OuroSwitchMetrics.trackSize).",
            "trackHeightTouch": "32 points to touch, near Apple's own switch, 31 tall (OuroSwitchMetrics.trackSize).",
        ],
        "sync-status": ["retryTarget": "Retry's frame is 44 points in OuroSyncStatus's body; the gallery's testEveryControlIs44Points measures it."],
        "update-surface": [
            "windowGap": "Apple has no update window: a Mac app's About window holds the inline surface.",
            "windowPadding": "Apple has no update window.",
            "windowMaxWidth": "Apple has no update window.",
        ],
    ]

    /// Specs vendored for components this package doesn't ship yet; each leaves this list in the pull request that
    /// adds the component and its row in `apple`.
    static let notYetBuilt: Set<String> = []

    @Test func everyVendoredSpecIsComparedOrNotYetBuilt() {
        #expect(Set(Self.vendored) == Set(Self.apple.keys).union(Self.notYetBuilt))
        #expect(Set(Self.apple.keys).isDisjoint(with: Self.notYetBuilt))
    }

    @Test(arguments: ComponentSpecTests.apple.keys.sorted()) func appleDrawsTheSpecsNumbers(_ name: String) throws {
        let spec = try Self.load(name)
        #expect(spec.name == name)
        #expect(spec.platforms["apple"] != nil, "\(name): the spec has no apple platform")
        let ours = Self.apple[name] ?? [:]
        let excused = Self.excused[name] ?? [:]
        for (key, value) in spec.metrics ?? [:] {
            if excused[key] != nil { continue }
            guard let mine = ours[key] else {
                Issue.record("\(name).\(key) = \(value) in core's spec: compare it in `apple` or excuse it with a reason")
                continue
            }
            #expect(abs(mine - value) < 1e-9, "\(name).\(key): core says \(value), Apple draws \(mine)")
        }
        for key in Set(ours.keys).union(excused.keys) where spec.metrics?[key] == nil {
            Issue.record("\(name).\(key) is compared here but core's spec has no such metric")
        }
    }
}
