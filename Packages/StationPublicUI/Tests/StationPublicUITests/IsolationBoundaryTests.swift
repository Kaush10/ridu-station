import Foundation
@testable import StationPublicUI
import Testing

struct IsolationBoundaryTests {
    static let packageRoot = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    static let wordmarks = BrushWordmark.Name.allCases.map(\.rawValue)
    static let cues = StationSound.allCases.map { "StationPublicUI/Bundled/Sounds/\($0.rawValue).wav" }
    static let boundary = PublicBoundary(
        allowedImports: ["StationCore", "StationDesignKit", "SwiftUI", "UIKit", "Foundation", "Observation", "CoreGraphics",
                         "CoreImage", "Synchronization", "WebKit", "UniformTypeIdentifiers", "UserNotifications", "ActivityKit",
                         "WatchConnectivity", "CoreHaptics", "CoreMotion", "Speech", "AVFAudio", "AVFoundation", "StoreKit",
                         "_PhotosUI_SwiftUI", "ImageIO", "WidgetKit",
                         // The Visor Hatch renders on its own Metal layer, off the SwiftUI frame loop, and blurs itself
                         // with Metal Performance Shaders for the focus pull.
                         "Metal", "MetalKit", "MetalPerformanceShaders", "QuartzCore",
                         // Share cards set type at weights between SwiftUI's named ones.
                         "CoreText"],
        allowedMedia: Set(cues + ["StationPublicUI/Bundled/Welcome/FirstSignal.mp4",
                                  "StationPublicUI/Bundled/Welcome/Glass.png", "StationPublicUI/Bundled/Welcome/Poster.jpg"]
            + wordmarks.map { "StationPublicUI/Bundled/Wordmarks/\($0).png" }))
    static let repository = packageRoot.deletingLastPathComponent().deletingLastPathComponent()
    static let widgetsPackage = repository.appending(path: "Packages/StationPublicWidgets")
    static let widgetsBoundary = PublicBoundary(allowedImports: [
        "StationCore", "StationDesignKit", "StationPublicUI", "SwiftUI", "WidgetKit", "ActivityKit", "AppIntents", "Foundation",
    ])
    static let extensionFolder = repository.appending(path: "Extensions/RiduStationWidgets")
    static let extensionBoundary = PublicBoundary(allowedImports: ["StationPublicWidgets", "SwiftUI", "WidgetKit", "AppIntents"])

    @Test func uiImportsAreItsOwn() {
        let source = "import SwiftUI\nimport UIKit\n@preconcurrency import \u{5a}ZZKit\nimport \u{4b}aushAPI\n#if canImport(UIKit)\n#endif"

        #expect(Self.boundary.violations(in: source, file: "Probe.swift") == [
            "Probe.swift:3 imports \u{5a}ZZKit", "Probe.swift:3 mentions \u{5a}ZZKit",
            "Probe.swift:4 imports \u{4b}aushAPI", "Probe.swift:4 mentions \u{4b}aushAPI",
        ])
    }

    @Test func uiSourcesStayInsideThePublicBoundary() throws {
        let violations = try Self.boundary.sourceViolations(packageRoot: Self.packageRoot)
        #expect(violations.isEmpty, "\(violations.joined(separator: "\n"))")
    }

    @Test func widgetSourcesStayInsideThePublicBoundary() throws {
        let violations = try Self.widgetsBoundary.sourceViolations(packageRoot: Self.widgetsPackage)
        #expect(violations.isEmpty, "\(violations.joined(separator: "\n"))")
        #expect(Self.widgetsBoundary.violations(in: "import UIKit\nimport \u{5a}ZZKit", file: "Probe.swift") == [
            "Probe.swift:1 imports UIKit", "Probe.swift:2 imports \u{5a}ZZKit", "Probe.swift:2 mentions \u{5a}ZZKit",
        ])
    }

    @Test func theWidgetExtensionStaysInsideThePublicBoundary() throws {
        let violations = try Self.extensionBoundary.violations(under: Self.extensionFolder)
        #expect(violations.isEmpty, "\(violations.joined(separator: "\n"))")
        #expect(try Self.extensionBoundary.fontFiles(packageRoot: Self.extensionFolder) == [])
        #expect(try Self.extensionBoundary.unlistedMedia(packageRoot: Self.extensionFolder) == [])
        #expect(try PublicBoundary(allowedImports: ["SwiftUI", "WidgetKit"]).violations(under: Self.extensionFolder) == [
            "Sources/RiduStationWidgetsBundle.swift:1 imports AppIntents",
            "Sources/RiduStationWidgetsBundle.swift:2 imports StationPublicWidgets",
        ])
        #expect(Self.extensionBoundary.violations(in: "import WidgetKit\n@testable import StationPublicUI\nimport \u{4b}aushKit",
                                                  file: "Probe.swift") == [
            "Probe.swift:2 imports StationPublicUI", "Probe.swift:3 imports \u{4b}aushKit", "Probe.swift:3 mentions \u{4b}aushKit",
        ])
    }

    @Test func uiPackageHoldsNoFontFile() throws {
        #expect(try Self.boundary.fontFiles(packageRoot: Self.packageRoot) == [])
    }

    @Test func uiSourcesBundleExactlyTheWordmarksSoundCuesAndWelcome() throws {
        #expect(try Self.boundary.unlistedMedia(packageRoot: Self.packageRoot) == [])
        let film = "StationPublicUI/Bundled/Welcome/FirstSignal.mp4"
        let media = try PublicBoundary(allowedImports: []).unlistedMedia(packageRoot: Self.packageRoot)
        #if os(iOS)
        #expect(media.contains(film) == (FirstSignalAssets.movie != nil))
        #endif
        #expect(media.filter { $0 != film }.sorted() == [
            "StationPublicUI/Bundled/Sounds/latch.wav", "StationPublicUI/Bundled/Sounds/pass.wav",
            "StationPublicUI/Bundled/Sounds/receipt.wav", "StationPublicUI/Bundled/Sounds/resolve.wav",
            "StationPublicUI/Bundled/Sounds/softError.wav",
            "StationPublicUI/Bundled/Welcome/Glass.png", "StationPublicUI/Bundled/Welcome/Poster.jpg",
            "StationPublicUI/Bundled/Wordmarks/agents.png", "StationPublicUI/Bundled/Wordmarks/codex.png",
            "StationPublicUI/Bundled/Wordmarks/endgame.png",
            "StationPublicUI/Bundled/Wordmarks/events.png", "StationPublicUI/Bundled/Wordmarks/pulls.png",
            "StationPublicUI/Bundled/Wordmarks/riduStation.png", "StationPublicUI/Bundled/Wordmarks/today.png",
        ])
    }

    @Test func manifestDependsOnTheTwoReusablePackages() throws {
        let manifest = try String(contentsOf: Self.packageRoot.appending(path: "Package.swift"), encoding: .utf8)
        let dependencies = manifest.components(separatedBy: ".package(").dropFirst()
            .map { String($0.prefix { $0 != ")" }) }
        #expect(dependencies == [#"path: "../StationCore""#, #"path: "../StationDesignKit""#])
        #expect(Self.boundary.violations(in: manifest, file: "Package.swift") == [
            "Package.swift:2 imports PackageDescription",
        ])
    }
}
