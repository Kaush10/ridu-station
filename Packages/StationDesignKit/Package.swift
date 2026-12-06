// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "StationDesignKit",
    platforms: [.iOS("27.0"), .macOS("26.0")],
    products: [.library(name: "StationDesignKit", targets: ["StationDesignKit"])],
    targets: [
        .target(name: "StationDesignKit",
                resources: [.process("PublicHeadFrost.metal"), .copy("Tektur")],
                swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(name: "StationDesignKitTests", dependencies: ["StationDesignKit"],
                    swiftSettings: [.defaultIsolation(MainActor.self)]),
    ]
)
