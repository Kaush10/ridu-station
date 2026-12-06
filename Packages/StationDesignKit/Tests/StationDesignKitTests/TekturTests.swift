import CoreText
import Foundation
import SwiftUI
import Testing
@testable import StationDesignKit

struct TekturTests {
    @Test(arguments: zip([10, 15, 20, 30], [100.0, 87.5, 75, 75]))
    func bundledFaceResolvesWithDisplayWeightAndTightensLongNames(count: Int, width: Double) throws {
        let bundled = try #require(Tektur.font(size: 40, characterCount: count))
        let font = Font(bundled).resolve(in: EnvironmentValues().fontResolutionContext).ctFont
        #expect(CTFontCopyFamilyName(font) as String == "Tektur")
        #expect(CTFontCopyPostScriptName(CTFontCreateWithName("Tektur-Regular" as CFString, 40, nil)) as String == "Tektur-Regular")
        let axes = try #require(CTFontCopyVariation(font) as? [Int: Double])
        let definitions = try #require(CTFontCopyVariationAxes(font) as? [[String: Any]])
        let widthAxis = try #require(definitions.first {
            $0[kCTFontVariationAxisIdentifierKey as String] as? Int == 0x7764_7468
        })
        let defaultWidth = try #require(widthAxis[kCTFontVariationAxisDefaultValueKey as String] as? Double)
        #expect((axes[0x7764_7468] ?? defaultWidth) == width)
        #expect(axes[0x7767_6874] == 800)
    }
}
