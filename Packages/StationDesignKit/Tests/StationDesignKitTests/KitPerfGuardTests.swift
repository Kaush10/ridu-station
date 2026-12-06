import Foundation
import Testing

struct KitPerfGuardTests {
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
