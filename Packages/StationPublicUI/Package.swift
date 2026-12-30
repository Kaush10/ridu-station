// swift-tools-version: 6.2
import PackageDescription

let core = Target.Dependency.product(name: "StationCore", package: "StationCore")
let design = Target.Dependency.product(name: "StationDesignKit", package: "StationDesignKit")

let package = Package(
    name: "StationPublicUI",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [
        .library(name: "StationPublicUI", targets: ["StationPublicUI"]),
        .library(name: "StationPublicFixtureData", targets: ["StationPublicFixtureData"]),
    ],
    dependencies: [
        .package(path: "../StationCore"),
        .package(path: "../StationDesignKit"),
    ],
    targets: [
        .target(name: "StationPublicUI", dependencies: [core, design],
                exclude: ["Lab/VisorHatch.metal"], resources: [.copy("Bundled")],
                swiftSettings: [.defaultIsolation(MainActor.self)]),
        .target(name: "StationPublicFixtureData", path: "TestSupport/StationPublicFixtureData",
                resources: [.copy("Fixture"), .process("../../Sources/StationPublicUI/Lab/VisorHatch.metal")]),
        .testTarget(name: "StationPublicUITests", dependencies: ["StationPublicUI", "StationPublicFixtureData", core, design],
                    swiftSettings: [.defaultIsolation(MainActor.self)]),
    ]
)
