import SwiftUI

public extension Color {
    nonisolated init(hex: UInt32, _ opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
                  blue: Double(hex & 255) / 255, opacity: opacity)
    }

    nonisolated init(rgba: UInt32) {
        self.init(hex: rgba >> 8, Double(rgba & 255) / 255)
    }
}

nonisolated public enum PublicColor {
    public static let black = Color.black
    public static let actionGreen = Color.green
    public static let recess = Color(hex: 0x17181B)
    public static let bezel = Color(hex: 0x26282C)
    public static let inactiveMetal = Color(hex: 0x4A4D53)
    public static let dimMetal = Color(hex: 0x5A5E64)
    public static let heroShadow = Color(hex: 0x0B0905)
    public static let verifyDetail = Color(hex: 0xA8ABB0)
    public static let verifyCode = Color(hex: 0x5E6166)
    static let keyBezel = Color(hex: 0x5A5D63)
    public static let liveGreen = Color(hex: 0x5CF27A)

    public static let ground = Color(hex: 0x0B0C0E)
    public static let text = Color(hex: 0xF5F5F5)
    public static let detail = Color(hex: 0xA1A1A1)
    public static let muted = Color(hex: 0x8A8A8A)
    public static let faint = Color(hex: 0x6B6E73)
    public static let sidebarGround = Color(hex: 0x141518)
    public static let sidebarSelection = Color(hex: 0xFFFFFF, 0.07)
    public static let sidebarChamber = Color(hex: 0x0E0F12)
    public static let sidebarGreen = Color(hex: 0x8DFF9E)
    public static let sidebarAmber = Color(hex: 0xFFD27A)
    public static let sidebarCobalt = Color(hex: 0x9DB8FF)
    public static let sidebarCrimson = Color(hex: 0xFF9AA2)
    public static let sidebarGreenTrack = [Color(hex: 0x26A641), Color(hex: 0x5CF27A)]
    public static let sidebarAmberTrack = [Color(hex: 0xD98300), Color(hex: 0xFFC24A)]
    public static let sidebarCobaltTrack = [Color(hex: 0x2A45D6), Color(hex: 0x5B82FF)]
    public static let sidebarCrimsonTrack = [Color(hex: 0xC21A2E), Color(hex: 0xFF5466)]
    public static let figureDim = Color(hex: 0xD0D2D6)
    public static let onLit = Color(hex: 0x0B0B0B)
    public static let white = Color(hex: 0xFFFFFF)
    static let displaySteel = Color(hex: 0xA9AFBA)

    public static let up = Color(hex: 0x39D353)
    public static let down = Color(hex: 0xFF6B5E)
    public static let amber = Color(hex: 0xFFB400)
    public static let destructive = Color(hex: 0xFF3B2F)
    public static let red = Color(hex: 0xE8322A)

    public static let lampGreen = Color(hex: 0x1FDC4A)
    public static let lampGreenDim = Color(hex: 0x12A338)
    public static let lampOff = Color(hex: 0x262A30)
    public static let unlit = Color(hex: 0x2A2C30)

    public static let rankS = Color(hex: 0xFFB400)
    public static let rankA = Color(hex: 0xC86BFF)

    public static let lcdGlass = Color(hex: 0x0A0C0A)
    public static let lcdInk = Color(hex: 0x8DFF9E)
    public static let lcdGlow = Color(hex: 0x50FF78, 0.5)
    public static let lcdAmberInk = Color(hex: 0xFFC24D)
    public static let lcdAmberGlow = Color(hex: 0xFFB400, 0.5)

    public static let spillAmber = Color(hex: 0xFFB400)
    public static let spillGreen = Color(hex: 0x39D353)
    public static let spillCobalt = Color(hex: 0x5B82FF)
    public static let spillCrimson = Color(hex: 0xFF5466)

    static let batteryGreenTrack = Color(hex: 0x17211A)
    static let batteryAmberTrack = Color(hex: 0x231B0D)
    static let batteryCobaltTrack = Color(hex: 0x121830)
    static let batteryCrimsonTrack = Color(hex: 0x26110F)
    static let batteryGreenEdge = Color(hex: 0xE4FFE9)
    static let batteryAmberEdge = Color(hex: 0xFFF3D6)
    static let batteryCobaltEdge = Color(hex: 0xDCE7FF)
    static let batteryCrimsonEdge = Color(hex: 0xFFD9DD)

    public static let passPurple = Color(hex: 0x6A56E0)
    public static let passHalo = Color(hex: 0x856EEE)
    public static let passYellow = Color(hex: 0xFFE908)
    public static let passStubPaper = Color(hex: 0xEEE9FF)
    public static let passStubInk = Color(hex: 0x232327)
    public static let passStubMuted = Color(hex: 0x6A6A70)
    public static let passShadowTint = Color(hex: 0x0B0A1C)
    public static let passAmber = Color(hex: 0xFFC24A)
    public static let checkInCheckInk = Color(hex: 0x0B2A12)
    public static let checkInDayMuted = Color(hex: 0x6E6E73)
    public static let checkInRankAccent = Color(hex: 0x4DA3FF)
    public static let onAirPhosphor = Color(hex: 0xEAFFE8)
    public static let onAirGlow = Color(hex: 0x78FF8C, 0.55)
    public static let titleGlitchMagenta = Color(hex: 0xFF3C8C, 0.6)
    public static let titleGlitchCyan = Color(hex: 0x3CC8FF, 0.5)

    static let chromaRim: [Gradient.Stop] = [
        .init(color: Color(rgba: 0x3BE7FFFF), location: 0),
        .init(color: Color(rgba: 0x1B2350FF), location: 0.125),
        .init(color: Color(rgba: 0x5B4BFFFF), location: 0.25),
        .init(color: Color(rgba: 0xFF3FCFFF), location: 0.494),
        .init(color: Color(rgba: 0x3A1636FF), location: 0.611),
        .init(color: Color(rgba: 0xFFC867FF), location: 0.728),
        .init(color: Color(rgba: 0x3BE7FFFF), location: 1),
    ]
    static let chromaBand: [Gradient.Stop] = [
        .init(color: Color(rgba: 0x3BE7FF00), location: -0.13),
        .init(color: Color(rgba: 0x3BE7FF47), location: -0.08),
        .init(color: Color(rgba: 0x5B4BFF8C), location: -0.045),
        .init(color: Color(rgba: 0xFF3FCFA6), location: -0.015),
        .init(color: Color(rgba: 0xFFFFFFBF), location: 0),
        .init(color: Color(rgba: 0xFFC867A6), location: 0.015),
        .init(color: Color(rgba: 0xFFC86700), location: 0.13),
    ]
    static let chromaVeil = Color(hex: 0x0D0E14, 0.62)
    static let chromaSealedInk = Color(hex: 0xF4F6FF, 0.58)
    static let chromaVioletGlow = Color(rgba: 0x5B4BFF4D)
    static let chromaMagentaGlow = Color(rgba: 0xFF3FCF1A)
    static let chromaSilver = [Color(hex: 0xFFFFFF), Color(hex: 0xE9ECF4), Color(hex: 0xAEB4C6)]

    public static let machined = Color(hex: 0x3A3D42)
    public static let slabTop = Color(hex: 0x2C2E32)
    public static let artGround = Color(hex: 0x121315)
    public static let goldScreen = Color(hex: 0x5A4210)
    public static let hairline = Color.white.opacity(0.06)

    public static let glassDetail = Color(rgba: 0xEBEBF59E)
    public static let glassMuted = Color(rgba: 0xEBEBF599)
    public static let glassFaint = Color(rgba: 0xEBEBF573)
    public static let glassPillInk = Color(rgba: 0xEBEBF5BF)
    public static let glassHairline = Color(rgba: 0xFFFFFF14)
    public static let glassCellUnlit = Color(rgba: 0xFFFFFF29)
    public static let heroActionDivider = Color(rgba: 0xFFFFFF2E)
}

nonisolated public enum PublicRadius {
    public static let sidebarRow: CGFloat = 14
    public static let tick: CGFloat = 1
    public static let indicator: CGFloat = 2
    static let activityCell: CGFloat = 2.5

    public static let slab: CGFloat = 22
    public static let well: CGFloat = 12
    public static let instrument: CGFloat = 14
    public static let lcd: CGFloat = 10
    static let displayStamp: CGFloat = 8
    public static let head: CGFloat = 36
    public static let tile: CGFloat = 18
    public static let banner: CGFloat = 20
    public static let bannerScreen: CGFloat = 14
    public static let drawerGroup: CGFloat = 18
    public static let drawerTile: CGFloat = 16
    public static let heroSlab: CGFloat = 38
    public static let heroArt: CGFloat = 26
}

nonisolated public enum PublicMetric {
    public static let gutter: CGFloat = 16
    public static let slabPadding: CGFloat = 16
    public static let tap: CGFloat = 44
    public static let key: CGFloat = 44
    public static let keyCompact: CGFloat = 32
    public static let lcdHeight: CGFloat = 30
    public static let rarityLine: CGFloat = 3
    public static let sectionGap: CGFloat = 14
}
