// swift-tools-version: 6.2
import PackageDescription

let core = Target.Dependency.product(name: "StationCore", package: "StationCore")
let design = Target.Dependency.product(name: "StationDesignKit", package: "StationDesignKit")
let ui = Target.Dependency.product(name: "StationPublicUI", package: "StationPublicUI")

let package = Package(
    name: "StationPublicWidgets",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "StationPublicWidgets", targets: ["StationPublicWidgets"])],
    dependencies: [
        .package(path: "../StationCore"),
        .package(path: "../StationDesignKit"),
        .package(path: "../StationPublicUI"),
    ],
    targets: [
        .target(name: "StationPublicWidgets", dependencies: [core, design, ui],
                swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(name: "StationPublicWidgetsTests", dependencies: [
            "StationPublicWidgets", core, design, ui,
            .product(name: "StationPublicFixtureData", package: "StationPublicUI"),
        ],
                    swiftSettings: [.defaultIsolation(MainActor.self)]),
    ]
)
