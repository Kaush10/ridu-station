import StationCore
import StationDesignKit
import SwiftUI

enum AgentsStyle {
    static let wellLabel = PublicTextStyle(13, .medium, color: PublicColor.muted, maxScale: 1.3)
    static let wellFigure = PublicTextStyle(24, .bold, expanded: true, tabular: true, maxScale: 1.2)
    static let readinessTitle = PublicTextStyle(15, .semibold, maxScale: 1.3)
    static let wellDash = PublicTextStyle(24, .bold, color: Color(rgba: 0x4A4D52FF), maxScale: 1.2)
    static let readinessFigure = PublicTextStyle(15, .bold, tabular: true, maxScale: 1.3)
    static let readinessUnit = PublicTextStyle(15, color: PublicColor.muted, maxScale: 1.3)
    static let rowTitle = PublicTextStyle(16, .semibold)
    static let rowDetail = PublicTextStyle(13, color: PublicColor.detail)

    static func monogram(_ size: CGFloat) -> PublicTextStyle {
        PublicTextStyle(size, .black, expanded: true, italic: true, color: PublicColor.white, maxScale: 1)
    }
    static let selectKey = PublicTextStyle(15, .semibold, maxScale: 1.3)
    static let trayNames = PublicTextStyle(15, .semibold, maxScale: 1.2)
    static let trayCount = PublicTextStyle(12, color: PublicColor.detail, maxScale: 1.2)
    static let compareKey = PublicTextStyle(17, .semibold, maxScale: 1.2)

    static let selectRowTop: CGFloat = 6
    static let summaryFilters = PublicTextStyle(13, .semibold, color: PublicColor.muted, maxScale: 1.3)
    static let summaryCount = PublicTextStyle(13, tabular: true, color: PublicColor.faint, maxScale: 1.3)
    static let codexNoteTitle = PublicTextStyle(15, .semibold, maxScale: 1.3)
    static let codexNote = PublicTextStyle(13, color: PublicColor.detail, maxScale: 1.3)
    static let trayHeight: CGFloat = 56
    static let trayAvatar: CGFloat = 28
    static let trayOverlap: CGFloat = 10
    static let trayRing: CGFloat = 2

    static let emptyTitle = PublicTextStyle(19, .bold)
    static let emptyDetail = PublicTextStyle(15, color: PublicColor.detail)
    static let cardTitle = PublicTextStyle(20, .bold, tracking: -0.01)
    static let cardDetail = PublicTextStyle(15, color: PublicColor.detail)
    static let key = PublicTextStyle(16, .bold)

    static let buildWellTop = Color(hex: 0x34363B)
    static let buildWellBottom = Color(hex: 0x232528)
    static let gradeStrong = Color(hex: 0xC2C4C9)
    static let gradeWeak = Color(hex: 0x8E9197)
    static let historyArrow = Color(hex: 0x5A5E65)
    static let drawerAvatarRing = Color(hex: 0x25272B)
    static let lcdCellOff = Color(hex: 0x171B18)
    static let lcdCountOff = Color(hex: 0x3A3F3B)

    static func discTint(_ hue: Double) -> Color {
        Color(hue: hue, saturation: 0.45, brightness: 0.85)
    }

    /// Core stats and the ZERO grade.
    static let gold = PublicColor.sidebarAmber

    static func tierInk(_ tier: BuildGrade.Tier) -> Color { tier == .zero ? gold : PublicColor.text }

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
