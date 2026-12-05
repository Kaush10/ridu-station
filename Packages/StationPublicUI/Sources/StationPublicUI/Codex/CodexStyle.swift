import StationCore
import StationDesignKit
import SwiftUI

enum CodexStyle {
    static let wordmark = PublicTextStyle(26, .black, expanded: true, tracking: 0.04, italic: true, color: PublicColor.white, maxScale: 1.1)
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

    static let searchWell = PublicSurface.well(radius: PublicRadius.instrument)
    static let badgeWell = PublicSurface.well(radius: PublicRadius.lcd)
    static let lcdWell = PublicSurface.instrumentWell(radius: PublicRadius.lcd)
    static let cardSlab = PublicSurface.slab(shape: .continuous(PublicRadius.slab))

    static let filterAttributes: [Attribute] = [.physical, .fire, .ice, .electric, .ether, .wind]
    static let filterSpecialties: [Specialty] = [.attack, .stun, .anomaly, .support, .defense, .rupture, .armorer]
}

enum CodexFormat {
    static let locale = Locale(identifier: "en_US")

    static func savedTime(_ date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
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
