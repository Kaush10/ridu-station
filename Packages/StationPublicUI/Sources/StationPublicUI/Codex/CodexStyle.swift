import StationCore
import StationDesignKit
import SwiftUI

enum CodexStyle {
    static let cardTitle = PublicTextStyle(16, .semibold)
    static let body = PublicTextStyle(13.5, color: PublicColor.detail)
    static let bodyStrong = PublicTextStyle(13.5, .semibold, color: PublicColor.text)
    static let detail = PublicTextStyle(13, color: PublicColor.detail)
    static let muted = PublicTextStyle(12, tabular: true, color: PublicColor.muted)
    static let kicker = PublicTextStyle(10.5, .bold, tracking: 0.12, color: PublicColor.muted, maxScale: 1.2)
    static let chip = PublicTextStyle(11.5, .semibold, color: PublicColor.figureDim, maxScale: 1.25)
    static let chipMuted = PublicTextStyle(11.5, .medium, color: PublicColor.detail, maxScale: 1.25)
    static let adversity = PublicTextStyle(10.5, .bold, tracking: 0.08, color: PublicColor.amber, maxScale: 1.2)
    static let windPill = PublicTextStyle(11.5, .bold, color: Attribute.wind.tint, maxScale: 1.25)

    static let searchWell = PublicSurface.well(radius: PublicRadius.instrument)
    static let lcdWell = PublicSurface.instrumentWell(radius: PublicRadius.lcd)

    static let filterSpecialties: [Specialty] = [.attack, .stun, .anomaly, .support, .defense, .rupture, .armorer]
}

enum CodexFormat {
    static let locale = Locale(identifier: "en_US")

    static func resistance(_ value: Double) -> String {
        String(percent(value).dropLast())
    }

    static func attributeShortName(_ attribute: Attribute) -> String {
        switch attribute {
        case .physical: "PHYS"
        case .electric: "ELEC"
        default: attribute.rawValue.uppercased()
        }
    }

    static func percent(_ value: Double) -> String {
        let rounded = Int(value.rounded())
        if rounded > 0 { return "+\(rounded)%" }
        if rounded < 0 { return "\u{2212}\(-rounded)%" }
        return "0%"
    }

    static func stunDuration(_ seconds: TimeInterval) -> String {
        let formatted = seconds.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
        return "\(formatted)s"
    }

    static func stunMultiplier(_ value: Double) -> String {
        let formatted = value.formatted(.number.precision(.fractionLength(0...0)).locale(locale))
        return "\(formatted)%"
    }
}
