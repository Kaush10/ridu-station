import Foundation
import Testing

struct KitPerfGuardTests {
    @Test func insetShadowsAvoidBooleanPathOperations() throws {
        let url = PublicBoundaryTests.packageRoot.appending(path: "Sources/StationDesignKit/PublicDraw.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        #expect(source.split(separator: "\n").filter { $0.contains(".subtracting(") } == [])
    }

    @Test func headKeepsItsWindowsOutOfCustomRasterEffects() throws {
        let url = PublicBoundaryTests.packageRoot.appending(path: "Sources/StationDesignKit/PublicHead.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        let rasterizers = source.split(separator: "\n").filter {
            $0.contains(".colorEffect(") || $0.contains(".layerEffect(") || $0.contains(".drawingGroup(")
        }
        #expect(rasterizers == [])
    }

    @Test func crtGlassUsesZeroLiveBlurPasses() throws {
        let url = PublicBoundaryTests.packageRoot.appending(path: "Sources/StationDesignKit/CRTGlass.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        let matches = source.split(separator: "\n", omittingEmptySubsequences: false)
            .enumerated()
            .filter { $0.element.contains(".blur(") }
            .map { "\($0.offset + 1): \($0.element.trimmingCharacters(in: .whitespaces))" }
        #expect(matches == [])
    }

    @Test func oledChromaUsesZeroLiveColorShadows() throws {
        let url = PublicBoundaryTests.packageRoot.appending(path: "Sources/StationDesignKit/OLEDChroma.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        let matches = source.split(separator: "\n", omittingEmptySubsequences: false)
            .enumerated()
            .filter { $0.element.contains(".shadow(color:") }
            .map { "\($0.offset + 1): \($0.element.trimmingCharacters(in: .whitespaces))" }
        #expect(matches == [])
    }
}
