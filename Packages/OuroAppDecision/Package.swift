// swift-tools-version: 6.1

import PackageDescription

let package = Package(
    name: "OuroAppDecision",
    products: [
        .library(name: "OuroAppDecision", targets: ["OuroAppDecision"]),
    ],
    targets: [
        .target(name: "OuroAppDecision"),
        .testTarget(
            name: "OuroAppDecisionTests",
            dependencies: ["OuroAppDecision"],
            resources: [
                .copy("Resources/app-host.cases.json"),
                .copy("Resources/ouro-app-host.mts"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
