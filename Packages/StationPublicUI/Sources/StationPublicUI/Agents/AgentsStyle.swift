import StationCore
import StationDesignKit
import SwiftUI

extension BuildGrade.Tier {
    var gradeColors: [Color] {
        switch self {
        case .b: [Color(hex: 0xBFC4CB), Color(hex: 0x9399A2)]
        case .a: [PublicColor.white, Color(hex: 0xE0E4EC)]
        case .s: [Color(hex: 0xF0BC94), Color(hex: 0xC78357)]
        case .ss: [Color(hex: 0xE8F1FF), Color(hex: 0xAFBFD7)]
        case .sss: [Color(hex: 0xFFE27C), Color(hex: 0xFFBE07), Color(hex: 0xFFAB00)]
        case .god: [Color(hex: 0x87D6FF), Color(hex: 0xD2F6FF), PublicColor.white, Color(hex: 0x8CD7FF), Color(hex: 0xC5EFFF)]
        case .zero: [0x9AF7FF, 0x99B6FF, 0xD5A2FF, 0xFFBCD9, 0xFFF0BE, 0x8CF4E2, 0xAEBAFF].map { Color(hex: $0) }
        }
    }

    static let ice = [0x61BCFF, 0xA2F1FF, 0xFFFFFF, 0x65C5FF, 0xBEEDFF, 0xF4FDFF].map { Color(hex: $0) }
    static let spectrum = [0x92EFFF, 0x8297FF, 0xCF8DFF, 0xFF97CB, 0xFFE198, 0x63F6DF, 0x8AB8FF, 0xD4AEFF].map { Color(hex: $0) }

    var lightColor: Color { self == .zero ? Self.spectrum[2] : Self.ice[0] }
    var foilColors: [Color] { self == .zero ? Self.spectrum : Self.ice }

    var metal: PublicChromeTones {
        let colors: (rim: Color, lit: Color, shade: Color, wall: Color) = switch self {
        case .b: (PublicColor.chromeSatinRim, Color(hex: 0xA9AEB6), Color(hex: 0x898F9B), Color(hex: 0x494F5A))
        case .a: (PublicColor.white, PublicColor.white, PublicColor.chromeSatinLit, PublicColor.chromeSatinWall)
        case .s: (Color(hex: 0xFFE2BF), Color(hex: 0xE9AA78), Color(hex: 0xC07B50), Color(hex: 0x743F2C))
        case .ss: (PublicColor.chromePolishedRim, PublicColor.chromePolishedLit,
                   PublicColor.chromePolishedShade, PublicColor.chromePolishedWall)
        case .sss: (Color(hex: 0xFFF2AD), Color(hex: 0xFFCB36), PublicColor.amber, Color(hex: 0xA55B00))
        case .god: (PublicColor.white, Color(hex: 0xDDF7FF), Color(hex: 0x84C9FF), Color(hex: 0x376A97))
        case .zero: (PublicColor.white, Color(hex: 0xFBF5FF), Color(hex: 0xC0ACED), Color(hex: 0x645092))
        }
        return PublicChromeTones(rim: colors.rim, lit: colors.lit, shade: colors.shade, wall: colors.wall, step: 0.60)
    }

    var meterFill: AnyShapeStyle {
        switch self {
        case .b: AnyShapeStyle(Color(hex: 0xA9AEB6))
        case .a: AnyShapeStyle(PublicColor.white)
        case .s: AnyShapeStyle(Color(hex: 0xD99766))
        case .ss: AnyShapeStyle(Color(hex: 0xC9D6EB))
        case .sss: AnyShapeStyle(PublicColor.amber)
        case .god, .zero: AnyShapeStyle(ink)
        }
    }

    var ink: LinearGradient {
        LinearGradient(colors: gradeColors, startPoint: self >= .god ? .topLeading : .top,
                              endPoint: self >= .god ? .bottomTrailing : .bottom)
    }
}

enum AgentsStyle {
    static let wellLabel = PublicTextStyle(13, .medium, color: PublicColor.muted, maxScale: 1.3)
    static let wellFigure = PublicTextStyle(24, .bold, expanded: true, tabular: true, maxScale: 1.2)
    static let readinessTitle = PublicTextStyle(15, .semibold, maxScale: 1.3)
    static let readinessFigure = PublicTextStyle(15, .bold, expanded: true, tabular: true, maxScale: 1.3)
    static let readinessUnit = PublicTextStyle(15, color: PublicColor.detail, maxScale: 1.3)
    static let rowTitle = PublicTextStyle(16, .semibold)
    static let rowDetail = PublicTextStyle(13, color: PublicColor.detail)

    static func monogram(_ size: CGFloat) -> PublicTextStyle {
        PublicTextStyle(size, .black, expanded: true, italic: true, color: PublicColor.white, maxScale: 1)
    }

    static let summaryFilters = PublicTextStyle(13, .semibold, color: PublicColor.muted, maxScale: 1.3)
    static let summaryCount = PublicTextStyle(13, tabular: true, color: PublicColor.faint, maxScale: 1.3)
    static let codexNoteTitle = PublicTextStyle(15, .semibold, maxScale: 1.3)
    static let codexNote = PublicTextStyle(13, color: PublicColor.detail, maxScale: 1.3)

    static let emptyTitle = PublicTextStyle(19, .bold)
    static let emptyDetail = PublicTextStyle(15, color: PublicColor.detail)
    static let cardTitle = PublicTextStyle(20, .bold, tracking: -0.01)
    static let cardDetail = PublicTextStyle(15, color: PublicColor.detail)
    static let key = PublicTextStyle(16, .bold)

    static let buildWellTop = Color(hex: 0x34363B)
    static let buildWellBottom = Color(hex: 0x232528)
    static let drawerAvatarRing = Color(hex: 0x25272B)
    static let lcdCellOff = Color(hex: 0x171B18)
    static let lcdCountOff = Color(hex: 0x3A3F3B)

    static func discTint(_ hue: Double) -> Color {
        Color(hue: hue, saturation: 0.45, brightness: 0.85)
    }

    /// Core stats.
    static let gold = PublicColor.sidebarAmber

    static func rarity(_ rarity: Rarity?) -> PublicRarity? {
        switch rarity {
        case .s: .s
        case .a: .a
        case .b, .unknown, nil: nil
        }
    }

    /// Sampled from each official attribute icon, keyed by attribute or sub-attribute name.
    static func sampledTint(_ name: String) -> Color? {
        switch name {
        case "Physical": Color(hex: 0xF5B800)
        case "Fire": Color(hex: 0xF7490E)
        case "Ice": Color(hex: 0x44E4E6)
        case "Electric": Color(hex: 0x13ACFF)
        case "Ether": Color(hex: 0x9C50BF)
        case "Wind": Color(hex: 0x8AA7FF)
        case "Lumiflux": Color(hex: 0xF0A8D8)
        case "Frost": Color(hex: 0x35C8E9)
        case "Auric Ink": Color(hex: 0xE9B359)
        case "Honed Edge": Color(hex: 0x889EFF)
        case "Genesis Flare": Color(hex: 0x66B7FB)
        default: nil
        }
    }

    /// Specialty glyphs carry no colour, so their W-Engine corner takes a neutral edge.
    static let specialtyEdge = Color(hex: 0x8A8A8A)

    static let attributes: [Attribute] = [.physical, .fire, .ice, .electric, .ether, .wind]
    static let specialties: [Specialty] = [.attack, .stun, .anomaly, .support, .defense, .rupture]

    static let card = PublicSurface.slab(shape: .continuous(PublicRadius.slab))
}

struct AgentsAttributeMark: View {
    let attribute: Attribute?
    var sub: CatalogAgent.SubAttribute?
    var size: CGFloat = 13

    var body: some View {
        OfficialIcon(attribute, sub: sub, size: size)
            .publicGlow(.black.opacity(0.6), radius: 1.5, y: 0.5)
            .accessibilityElement()
            .accessibilityLabel(sub?.rawValue ?? attribute?.rawValue ?? "")
    }
}
