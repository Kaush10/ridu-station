import StationCore
import StationDesignKit
import SwiftUI

enum CodexStyle {
    static let sectionTitle = PublicTextStyle(19, .bold, tracking: -0.01)
    static let cardTitle = PublicTextStyle(16, .semibold)
    static let body = PublicTextStyle(13.5, color: PublicColor.detail)
    static let bodyStrong = PublicTextStyle(13.5, .semibold, color: PublicColor.text)
    static let detail = PublicTextStyle(13, color: PublicColor.detail)
    static let muted = PublicTextStyle(12, tabular: true, color: PublicColor.muted)
    static let kicker = PublicTextStyle(10.5, .bold, tracking: 0.12, color: PublicColor.muted, maxScale: 1.2)
    static let chip = PublicTextStyle(11.5, .semibold, color: PublicColor.figureDim, maxScale: 1.25)
    static let chipMuted = PublicTextStyle(11.5, .medium, color: PublicColor.detail, maxScale: 1.25)
    static let statFigure = PublicTextStyle(20, .bold, expanded: true, tabular: true, maxScale: 1.2)
    static let statSmall = PublicTextStyle(14, .bold, expanded: true, tabular: true, maxScale: 1.2)
    static let offlineWindow = PublicTextStyle(11, .semibold, tabular: true, color: PublicColor.amber, maxScale: 1.1)
    static let heroTitle = PublicTextStyle(24, .bold, tracking: -0.01, color: PublicColor.white, maxScale: 1.15)
    static let adversity = PublicTextStyle(10.5, .bold, tracking: 0.08, color: PublicColor.amber, maxScale: 1.2)
    static let windPill = PublicTextStyle(11.5, .bold, color: Attribute.wind.tint, maxScale: 1.25)
    static let resistanceValue = PublicTextStyle(13, .bold, tabular: true, maxScale: 1.2)
    static let unlitScore = PublicTextStyle(22, .bold, expanded: true, tabular: true, color: PublicColor.faint, maxScale: 1.15)
    static let refinementKey = PublicTextStyle(13, .bold, expanded: true, maxScale: 1.15)

    static let segmentInk = Color(rgba: 0xC9CBD0FF)
    static let segment = PublicTextStyle(13, .medium, color: segmentInk, maxScale: 1.2)
    static let segmentOn = PublicTextStyle(13, .semibold, color: PublicColor.text, maxScale: 1.2)
    static let filterKey = PublicTextStyle(14, .semibold, color: PublicColor.figureDim, maxScale: 1.2)
    static let filterMenu = PublicTextStyle(14, .medium, color: PublicColor.figureDim, maxScale: 1.2)
    static let filterChevron = PublicTextStyle(10, .semibold, color: PublicColor.detail, maxScale: 1.2)
    static let gridName = PublicTextStyle(14, .semibold, color: PublicColor.white, maxScale: 1.2)
    static let gridTag = PublicTextStyle(9.5, .bold, tracking: 0.08, color: PublicColor.amber, maxScale: 1.1)
    static let resChip = PublicTextStyle(11, .semibold, tabular: true, color: PublicColor.detail, maxScale: 1.2)
    static let search = PublicTextStyle(17, color: PublicColor.text, maxScale: 1.2)
    static let searchGlyph = PublicTextStyle(16, .medium, color: PublicColor.muted, maxScale: 1.2)

    static let weakInk = Color(rgba: 0x8DFF9EFF)
    static let weakGround = Color(rgba: 0x8DFF9E1A)
    static let weakEdge = Color(rgba: 0x8DFF9E1F)
    static let resistInk = Color(rgba: 0xFF9AA2FF)
    static let resistGround = Color(rgba: 0xFF54661A)
    static let resistEdge = Color(rgba: 0xFF546624)
    static let neutralGround = Color(rgba: 0xFFFFFF0F)
    static let divider = Color(rgba: 0xFFFFFF1F)
    static let nameShade = Color(rgba: 0x000000CC)
    static let scrim = Color(rgba: 0x0A0A0EE6)
    static let artFloor = Color(rgba: 0x08090CFF)

    static let chipRadius: CGFloat = 7
    static let tabHeight: CGFloat = 36
    static let filterHeight: CGFloat = 34
    static let artHeight: CGFloat = 132
    static let gridSpacing: CGFloat = 8
    static let searchHeight: CGFloat = 48

    static let searchWell = PublicSurface.well(radius: PublicRadius.instrument)
    static let lcdWell = PublicSurface.instrumentWell(radius: PublicRadius.lcd)
    static let gridCard = PublicSurface.slab(shape: .continuous(PublicRadius.tile))
    static let tabTrack = PublicSurface(shape: .capsule, paints: [.solid(Color(rgba: 0x7676803D))])
    static let tabThumb = PublicSurface(shape: .capsule, paints: [.vertical([(0x6A6D73FF, 0), (0x55585EFF, 1)])],
                                        shadows: [.inset(0, 1, 0, 0, 0xFFFFFF26), .outer(0, 2, 6, 0, 0x00000066)])
    /// The CRT sheen over boss art: a 160° catch light, 1-in-3 px scanlines, and an inset vignette.
    static let artSheen = PublicSurface(
        shape: .rounded(0),
        paints: [.linear(angle: 160, stops: [.init(color: Color(rgba: 0xFFFFFF24), location: 0),
                                             .init(color: Color(rgba: 0xFFFFFF00), location: 0.32)]),
                 .stripes(angle: 180, color: Color(rgba: 0x0000002E), from: 0, to: 1, period: 3)],
        shadows: [.inset(0, 0, 24, 0, 0x000000A6), .inset(0, 1, 0, 0, 0xFFFFFF1F)])

    static func elementKey(lit attribute: Attribute?) -> PublicSurface {
        guard let attribute else { return .metalKey() }
        return PublicSurface.metalKey()
            .painted(.solid(attribute.tint.opacity(0.22)))
            .glowing(attribute.tint.opacity(0.55))
    }

    static let filterElements: [Attribute] = [.physical, .fire, .ice, .electric, .ether]
    static let filterSpecialties: [Specialty] = [.attack, .stun, .anomaly, .support, .defense, .rupture, .armorer]
    static let tabs: [CodexCategory] = [.bosses, .wEngines, .driveDiscs, .bangboos]
}

private extension PublicSurface {
    func glowing(_ color: Color) -> PublicSurface {
        PublicSurface(shape: shape, paints: paints, shadows: shadows + [.outer(0, 0, 10, 0, color)], glassRole: glassRole)
    }
}

enum CodexFormat {
    static let locale = Locale(identifier: "en_US")

    static func savedTime(_ date: Date, timeZone: TimeZone = .current) -> String {
        CachedFormatters.shared.date(date, format: "HH:mm", locale: Locale(identifier: "en_US_POSIX"),
                                     timeZone: timeZone)
    }

    static func percent(_ value: Double) -> String {
        let rounded = Int(value.rounded())
        if rounded > 0 { return "+\(rounded)%" }
        if rounded < 0 { return "\u{2212}\(-rounded)%" }
        return "0%"
    }

    static func stunDuration(_ seconds: TimeInterval) -> String {
        let formatted = seconds.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
        return "\(formatted)s"
    }

    static func stunMultiplier(_ value: Double) -> String {
        let formatted = value.formatted(.number.precision(.fractionLength(0...0)).locale(locale))
        return "\(formatted)%"
    }

    static func statRange(_ range: ClosedRange<Double>, isPercent: Bool) -> String {
        let unit = isPercent ? "%" : ""
        let lower = range.lowerBound.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
        let upper = range.upperBound.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
        if range.lowerBound == range.upperBound { return "\(upper)\(unit)" }
        return "\(lower)\(unit) → \(upper)\(unit)"
    }

    static func baseATKRange(_ range: ClosedRange<Int>) -> String {
        if range.lowerBound == range.upperBound { return EndgameFormat.number(range.upperBound) }
        return "\(EndgameFormat.number(range.lowerBound)) → \(EndgameFormat.number(range.upperBound))"
    }
}
