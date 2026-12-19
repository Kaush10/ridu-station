import CoreText
import SwiftUI

/// One line of card text, in card points. Cards are printed artwork, so their type never follows Dynamic Type.
nonisolated struct ShareCardTextStyle: Hashable, Sendable {
    var size: CGFloat
    var lineHeight: CGFloat
    /// The system font's weight axis, 1...1000. Cards sit between the named weights.
    var weight: CGFloat
    /// Letter spacing in em.
    var tracking: CGFloat
    var isItalic: Bool

    init(_ size: CGFloat, _ lineHeight: CGFloat, weight: CGFloat, tracking: CGFloat = 0, isItalic: Bool = false) {
        self.size = size
        self.lineHeight = lineHeight
        self.weight = weight
        self.tracking = tracking
        self.isItalic = isItalic
    }

    func scaled(_ factor: CGFloat) -> ShareCardTextStyle {
        ShareCardTextStyle(size * factor, lineHeight, weight: weight, tracking: tracking, isItalic: isItalic)
    }

    /// How far below the line box's top the baseline sits.
    var baseline: CGFloat { Self.baseline(size: size, lineHeight: lineHeight, ascent: 0.966796875, descent: 0.2109375) }

    /// The cards were laid out in a browser at 2x, which rounds a font's ascent, descent and leading to whole device
    /// pixels. `ascent` and `descent` are the browser's for that font, per point of size: iOS reports others.
    static func baseline(size: CGFloat, lineHeight: CGFloat, ascent: CGFloat, descent: CGFloat) -> CGFloat {
        let above = (2 * size * ascent).rounded(), below = (2 * size * descent).rounded()
        return (above + ((2 * lineHeight - above - below) / 2).rounded(.down)) / 2
    }

    /// The system font at exactly this weight, with tabular figures.
    var font: CTFont {
        let base = CTFontCreateUIFontForLanguage(.system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let features = [[kCTFontFeatureTypeIdentifierKey: kNumberSpacingType,
                         kCTFontFeatureSelectorIdentifierKey: kMonospacedNumbersSelector]]
        let attributes: [CFString: Any] = [
            kCTFontVariationAttribute: [Self.weightAxis: weight],
            kCTFontFeatureSettingsAttribute: features,
        ]
        let descriptor = CTFontDescriptorCreateWithAttributes(attributes as CFDictionary)
        let font = CTFontCreateCopyWithAttributes(base, size, nil, descriptor)
        guard isItalic else { return font }
        return CTFontCreateCopyWithSymbolicTraits(font, size, nil, .traitItalic, .traitItalic) ?? font
    }

    func text(_ string: String) -> Text {
        Text(verbatim: string).font(Font(font)).tracking(size * tracking)
    }

    /// How far the line runs. SwiftUI's own measurement rounds up to a whole pixel, which would pull centred and
    /// right-aligned text to the left.
    func width(of string: String) -> CGFloat {
        let attributes: [NSAttributedString.Key: Any] = [.init(kCTFontAttributeName as String): font,
                                                         .init(kCTKernAttributeName as String): size * tracking]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
        return CTLineGetTypographicBounds(line, nil, nil, nil)
    }

    private static let weightAxis = 0x7767_6874
}
