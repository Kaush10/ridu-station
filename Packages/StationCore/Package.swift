// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "StationCore",
    platforms: [.iOS("27.0"), .macOS("15.0"), .watchOS("11.0")],
    products: [.library(name: "StationCore", targets: ["StationCore"])],
    targets: [
        .target(name: "StationCore", resources: [.copy("Bundled")]),
        .executableTarget(name: "StationCoreBench", dependencies: ["StationCore"], path: "Benchmarks/StationCoreBench"),
        .testTarget(name: "StationCoreTests", dependencies: ["StationCore"], resources: [.copy("Fixtures")]),
    ]
)
