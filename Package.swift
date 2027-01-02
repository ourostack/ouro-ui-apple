// swift-tools-version: 6.1
// Ouro HX and Ouro AX for Apple platforms. See README.md, AGENTS.md and docs/decisions/.

import PackageDescription

// The floor is what the code needs for most of its API: Observation-era SwiftUI (`@Entry`, `sensoryFeedback`,
// `Color.resolve(in:)`). Newer APIs (the iOS 27.1 hinge, AppIntentsTesting, the Siri AI preview) sit behind
// `#available` and SDK checks (`canImport(_, _version:)`), so the floor never rises for one feature.
let platforms: [SupportedPlatform] = [.iOS(.v18), .macOS(.v15)]

// Swift 6 language mode gives complete strict concurrency checking; ExistentialAny on top.
let strict: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
]

let package = Package(
    name: "OuroUIApple",
    platforms: platforms,
    products: [
        .library(name: "OuroHX", targets: ["OuroHX"]),
        .library(name: "OuroHXTesting", targets: ["OuroHXTesting"]),
        .library(name: "OuroAX", targets: ["OuroAX"]),
        .library(name: "OuroAXTesting", targets: ["OuroAXTesting"]),
        .library(name: "OuroAXTestingProbe", targets: ["OuroAXTestingProbe"]),
        .executable(name: "ouro-ax-xray", targets: ["ouro-ax-xray"]),
        .executable(name: "ouro-ax-skills", targets: ["ouro-ax-skills"]),
        .executable(name: "ouro-devicehub", targets: ["ouro-devicehub"]),
        .plugin(name: "OuroAXSkillsLintPlugin", targets: ["OuroAXSkillsLintPlugin"]),
        // Ouro Feel: deterministic checks of how an app feels, for UI tests. See docs/ouro-feel/README.md.
        .library(name: "OuroFeel", targets: ["OuroFeel"]),
        .library(name: "OuroFeelCore", targets: ["OuroFeelCore"]),
        .library(name: "OuroFeelRecorder", targets: ["OuroFeelRecorder"]),
        // The same recorder as a library a UI test loads into the app (simulator only), so the app never links it.
        .library(name: "OuroFeelRecorderInjectable", type: .dynamic, targets: ["OuroFeelRecorderLoader"]),
        // Ouro Reins: an app's screens as state plus actions, driven headless with `ls` and `do`. See docs/ouro-reins/README.md.
        .library(name: "OuroReins", targets: ["OuroReins"]),
        // Ouro HX for agent-composed UI: renders Ouro HX's A2UI catalog with the action model's consent.
        .library(name: "OuroA2UI", targets: ["OuroA2UI"]),
        // The host for an app whose behaviour is shared code. A preview: docs/ouro-app/README.md.
        .library(name: "OuroApp", targets: ["OuroApp"]),
        // "Got an idea?": the idea board any app can put in, over the app's own store.
        .library(name: "OuroIdeas", targets: ["OuroIdeas"]),
        // The store that connects the board to Ouro's own idea service, for an app that keeps its board there.
        .library(name: "OuroIdeasService", targets: ["OuroIdeasService"]),
    ],
    targets: [
        // Ouro HX for Apple: tokens (vendored from ouro-ui-core), theme, colour, motion, haptics, fold posture.
        .target(name: "OuroHX", dependencies: ["OuroActionEnding"], swiftSettings: strict),
        // How an OuroAX outcome tells OuroHX's reports what became of an action, without either linking the other.
        .target(name: "OuroActionEnding", swiftSettings: strict),
        // Test helpers for apps that use OuroHX: snapshots, accessibility audits, the iPhone Duo hinge.
        .target(
            name: "OuroHXTesting",
            dependencies: ["OuroHX", "OuroDeviceHub"],
            // Ouro HX's component claims and same-screen journeys, vendored from ouro-ui-core and pinned in
            // core-provenance.json.
            resources: [.copy("Resources/components.claims.json"), .copy("Resources/Journeys")],
            swiftSettings: strict
        ),
        // Drives Xcode's Device Hub through accessibility (macOS only). Shared by OuroHXTesting and ouro-devicehub.
        .target(name: "OuroDeviceHub", swiftSettings: strict),
        .executableTarget(name: "ouro-devicehub", dependencies: ["OuroDeviceHub"], swiftSettings: strict),

        // Ouro AX for Apple: outcomes, problems, exit codes, entity helpers, the App Intents package hook.
        .target(name: "OuroAX", dependencies: ["OuroActionEnding"], swiftSettings: strict),
        // Siri evaluation helpers and the App Intents X-ray: claims (vendored from ouro-ui-core), the metadata reader,
        // checks, reports and Siri scenario sets. It never links AppIntentsTesting, so a host command can use it.
        .target(
            name: "OuroAXTesting",
            dependencies: ["OuroAX", "OuroAXSkillsLint"],
            resources: [.copy("Resources/apple.claims.json")],
            swiftSettings: strict
        ),
        // The X-ray's behaviour stage: runs a probe plan with AppIntentsTesting. It links into a test bundle (see
        // Templates/XrayProbe), because AppIntentsTesting runs only there.
        .target(name: "OuroAXTestingProbe", dependencies: ["OuroAXTesting"], swiftSettings: strict),
        .executableTarget(name: "ouro-ax-xray", dependencies: ["OuroAXTesting"], swiftSettings: strict),
        // The app-skills bundle linter. It runs on the host (the build-tool plugin runs it at build time), so it reads
        // files with Foundation only and reports with OuroAX.Problem.
        .target(name: "OuroAXSkillsLint", dependencies: ["OuroAX"], swiftSettings: strict),
        .executableTarget(name: "ouro-ax-skills", dependencies: ["OuroAXSkillsLint"], swiftSettings: strict),
        .plugin(
            name: "OuroAXSkillsLintPlugin",
            capability: .buildTool(),
            dependencies: ["ouro-ax-skills"]
        ),

        // Ouro Feel. The core is pure analysis (no XCTest), so `swift test` proves every rule on a Mac; `OuroFeel` drives
        // XCUITest and links into an app's UI test bundle.
        .target(name: "OuroFeelCore", swiftSettings: strict),
        .target(name: "OuroFeel", dependencies: ["OuroFeelCore", "OuroFeelLaunch"], swiftSettings: strict),
        // Runs when the UI test bundle loads: every launch leaves out Xcode's copy of the app's log (#559).
        .target(name: "OuroFeelLaunch"),
        .target(name: "OuroFeelRecorder", dependencies: ["OuroFeelCore"], swiftSettings: strict),
        .target(name: "OuroFeelRecorderLoader", dependencies: ["OuroFeelRecorder"]),
        // Linked into each test target that opens windows, so nothing AppKit does ends a Mac test run early (#865).
        .target(name: "OuroTestLoop", path: "Tests/OuroTestLoop"),
        // For a test that reads a Mac window as VoiceOver does: one count of readers for every test in the process (#1064).
        .target(name: "OuroTestReading", path: "Tests/OuroTestReading", swiftSettings: strict),
        // For a test that watches or blocks what the process asks the web for: one at a time, in every test target (#1073).
        .target(name: "OuroTestWeb", path: "Tests/OuroTestWeb", swiftSettings: strict),
        .testTarget(name: "OuroFeelTests", dependencies: ["OuroFeelCore"], exclude: ["Spec"], swiftSettings: strict),

        // Ouro Reins. No SwiftUI and no XCTest, so an app's UI-free core links it, and so does a headless
        // command line. The debug socket compiles out of release builds.
        .target(name: "OuroReins", dependencies: ["OuroAX"], swiftSettings: strict),
        // A tiny app core driven through Reins: what `ls` and `do` look like, and CI's command-line check.
        .executableTarget(name: "ouro-reins-sample", dependencies: ["OuroReins"], swiftSettings: strict),
        .testTarget(name: "OuroReinsTests", dependencies: ["OuroReins", "OuroTestWeb"], resources: [.copy("Conformance")], swiftSettings: strict),

        // Ouro HX's A2UI catalog in SwiftUI, ported from core's ouro-a2ui.mts and proved against core's conformance
        // cases (vendored in Tests/OuroA2UITests/Conformance, pinned in core-provenance.json). Ouro Fluid runs core's own
        // engine, the plain script Resources/ouro-fluid.js, in JavaScriptCore (its cases are in Tests/OuroA2UITests/Fluid).
        .target(name: "OuroA2UI", dependencies: ["OuroHX"], resources: [.copy("Resources/ouro-fluid.js")], swiftSettings: strict),
        .testTarget(name: "OuroA2UITests", dependencies: ["OuroA2UI", "OuroHX", "OuroHXTesting", "OuroTestLoop", "OuroTestReading"], resources: [.copy("Conformance"), .copy("Fluid"), .copy("Screen")], swiftSettings: strict),

        // The host for an app's shared code: what core's app-host.md says a host does, checked against core's own cases.
        .target(name: "OuroApp", dependencies: ["OuroA2UI", "OuroHX"], swiftSettings: strict),
        .testTarget(name: "OuroAppTests", dependencies: ["OuroApp", "OuroA2UI", "OuroTestLoop"], resources: [.copy("Resources/app-host.cases.json")], swiftSettings: strict),

        // The idea board's screens and model. It keeps nothing and sends nothing: an IdeasStore is the app's functions.
        .target(name: "OuroIdeas", dependencies: ["OuroHX", "OuroReins"], swiftSettings: strict),
        .testTarget(name: "OuroIdeasTests", dependencies: ["OuroIdeas", "OuroHX", "OuroReins"], resources: [.copy("Resources/ideas.cases.json")], swiftSettings: strict),
        // Ouro's own idea service as an IdeasStore: the one place with a web address, so an app that keeps its ideas elsewhere never links it.
        .target(name: "OuroIdeasService", dependencies: ["OuroIdeas"], swiftSettings: strict),
        .testTarget(name: "OuroIdeasServiceTests", dependencies: ["OuroIdeasService", "OuroIdeas"], swiftSettings: strict),

        // `__Snapshots__/macOS-<major>` holds the component snapshot references, one folder per host macOS major.
        .testTarget(name: "OuroHXTests", dependencies: ["OuroHX", "OuroHXTesting", "OuroTestLoop", "OuroTestReading", "OuroTestWeb", "OuroA2UI", "OuroAX"], exclude: ["__Snapshots__"], resources: [.copy("Specs")], swiftSettings: strict),
        .testTarget(name: "OuroAXTests", dependencies: ["OuroAX", "OuroAXTesting"], swiftSettings: strict),
        .testTarget(
            name: "OuroAXTestingTests",
            dependencies: ["OuroAXTesting"],
            resources: [.copy("Fixtures")],
            swiftSettings: strict
        ),
        .testTarget(
            name: "OuroAXSkillsLintTests",
            dependencies: ["OuroAXSkillsLint"],
            resources: [.copy("Fixtures")],
            swiftSettings: strict
        ),
    ],
    swiftLanguageModes: [.v6]
)
