import StationCore
import SwiftUI

/// OLED black, anodized charcoal wells and one phosphor accent, with amber and red reserved for warnings.
nonisolated enum WatchColor {
    static let ground = Color.black
    static let lime = Color(rgb: 0xDAFF38)
    static let steel = Color(rgb: 0xD2D6DE)
    static let ice = Color(rgb: 0x96D3FF)
    static let orange = Color(rgb: 0xFF603A)
    static let well = Color(rgb: 0x16171A)
    static let wellRim = Color(rgb: 0xFFFFFF, 0.08)
    static let wellLip = Color(rgb: 0xFFFFFF, 0.05)
    /// See-through, so a tinted watch face keeps the empty part of a gauge dim instead of painting it solid.
    static let track = Color(rgb: 0xFFFFFF, 0.18)
    static let text = Color(rgb: 0xF5F5F5)
    static let detail = Color(rgb: 0xA1A1A1)
    static let muted = Color(rgb: 0x8A8A8A)
    static let phosphor = Color(rgb: 0x8DFF9E)
    static let amber = Color(rgb: 0xFFB400)
    static let red = Color(rgb: 0xFF5466)
    static let onPhosphor = Color(rgb: 0x0B2A12)
}

/// SF text styles, so every size follows the wearer's Dynamic Type setting.
nonisolated enum WatchType {
    static let hero = Font.system(.title, weight: .semibold).monospacedDigit()
    static let heroUnit = Font.system(.headline, weight: .semibold).monospacedDigit()
    static let kicker = Font.system(.caption2, weight: .bold)
    static let row = Font.system(.footnote, weight: .medium)
    static let value = Font.system(.footnote, weight: .semibold).monospacedDigit()
    static let caption = Font.system(.caption2, weight: .medium).monospacedDigit()
    static let action = Font.system(.headline, weight: .semibold)
    static let faceFigure = Font.system(.title3, weight: .semibold).monospacedDigit()
    static let faceLine = Font.system(.headline, weight: .semibold).monospacedDigit()
}

nonisolated enum WatchRadius {
    static let well: CGFloat = 16
    static let bay: CGFloat = 2
}

nonisolated enum WatchMotion {
    static let settle = Animation.snappy(duration: 0.25)
}

/// The one color a reading wears.
nonisolated enum WatchTone: Hashable {
    case accent, amber, full

    init(_ level: WatchStationSnapshot.Battery.Level) {
        self = switch level {
        case .charging: .accent
        case .nearCap: .amber
        case .full, .overflow: .full
        }
    }

    var color: Color {
        switch self {
        case .accent: WatchColor.phosphor
        case .amber: WatchColor.amber
        case .full: WatchColor.ice
        }
    }
}

private extension Color {
    nonisolated init(rgb: UInt32, _ opacity: Double = 1) {
        self.init(.sRGB, red: Double(rgb >> 16 & 0xFF) / 255, green: Double(rgb >> 8 & 0xFF) / 255,
                  blue: Double(rgb & 0xFF) / 255, opacity: opacity)
    }
}
enum MarkInk {
    static let gold = [Color(rgb: 0xF4F22A), Color(rgb: 0xF6B819), Color(rgb: 0xEA7C12)]
    static let steel = [Color(rgb: 0x9DA0A6), Color(rgb: 0x84878D), Color(rgb: 0x666970)]
    static let channel = Color(rgb: 0x0E0F12)
    static let green = WatchColor.phosphor
    static let blue = Color(rgb: 0xBFCEF6)
    static func font(_ size: CGFloat) -> Font { Font.system(size: size, weight: .black).italic() }
}
