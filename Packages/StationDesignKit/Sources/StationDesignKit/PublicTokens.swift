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
    /// The display shading's foot in pass yellow, for a deadline that is close.
    static let displayGold = Color(hex: 0xC2A300)

    public static let up = Color(hex: 0x39D353)
    public static let activeGreen = Color(hex: 0x34C759)
    public static let down = Color(hex: 0xFF6B5E)
    public static let amber = Color(hex: 0xFFB400)
    public static let destructive = Color(hex: 0xFF3B2F)
    public static let red = Color(hex: 0xE8322A)
    public static let uidInk = Color(hex: 0xC7C7CC)
    public static let privacyIcon = Color(hex: 0xD8DADF)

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

    public static let gaugeIce = Color(hex: 0x96D3FF)
    public static let gaugeOrange = Color(hex: 0xFF603A)
    public static let bonus = Color(hex: 0xDAFF38)
    public static let aluminum = Color(hex: 0xD2D6DE)
    public static let contact = Color(hex: 0xEFE9DA)
    public static let passYellow = Color(hex: 0xFFE908)
    public static let passStubInk = Color(hex: 0x232327)
    public static let passStubMuted = Color(hex: 0x6A6A70)
    public static let checkInCheckInk = Color(hex: 0x0B2A12)
    public static let onAirPhosphor = Color(hex: 0xEAFFE8)
    public static let onAirGlow = Color(hex: 0x78FF8C, 0.55)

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
    /// The cross cut into the search field's clear button.
    public static let clearGlyph = Color(hex: 0x232528)

    public static let glassTint = black.opacity(0.32)
    public static let glassDetail = Color(rgba: 0xEBEBF59E)
    public static let glassMuted = Color(rgba: 0xEBEBF599)
    public static let glassUID = Color(rgba: 0xEBEBF5CC)
    public static let glassFaint = Color(rgba: 0xEBEBF573)
    public static let glassPillInk = Color(rgba: 0xEBEBF5BF)
    public static let glassHairline = Color(rgba: 0xFFFFFF14)
    public static let glassCellUnlit = Color(rgba: 0xFFFFFF29)

    // Today: A1 flat inks for the deck bay, the tab and the head LCD. Each edge is its ink 70% of the way to white.
    public static let a1Green = Color(hex: 0x96F6A6)
    public static let a1GreenEdge = Color(hex: 0xE0FCE4)
    public static let a1Amber = Color(hex: 0xFFC966)
    public static let a1AmberEdge = Color(hex: 0xFFEFD1)
    public static let a1Cobalt = Color(hex: 0x8AB2FF)
    public static let a1CobaltEdge = Color(hex: 0xDCE8FF)
    public static let a1Crimson = Color(hex: 0xFF8C96)
    public static let a1CrimsonEdge = Color(hex: 0xFFDCE0)

    // Today: lamp-toned drawer slab inks. Cobalt is hand-set for the drawer only.
    public static let drawerGreen = Color(hex: 0x4DC55C)
    public static let drawerGreenTop = Color(hex: 0x6DD776)
    public static let drawerGreenEdge = Color(hex: 0xCAEECE)
    public static let drawerAmber = Color(hex: 0xECAE3A)
    public static let drawerAmberTop = Color(hex: 0xFDC260)
    public static let drawerAmberEdge = Color(hex: 0xF9E7C4)
    public static let drawerCobalt = Color(hex: 0x1C2ED2)
    public static let drawerCobaltTop = Color(hex: 0x396FF0)
    public static let drawerCobaltEdge = Color(hex: 0xBBC0F2)
    public static let drawerCobaltRing = Color(hex: 0x252F72)
    public static let drawerCrimson = Color(hex: 0xE75A66)
    public static let drawerCrimsonTop = Color(hex: 0xF7737B)
    public static let drawerCrimsonEdge = Color(hex: 0xF8CED1)

    // Today: head LCD state 2 dailies.
    public static let headDailyLit = Color(hex: 0xA6FF9E)
    public static let headDailyBloom = Color(rgba: 0xA6FF9E73)
    public static let headDailyUnlit = Color(hex: 0x1E3A22)

    // Today: Engagement bar.
    public static let engageGroundBottom = Color(hex: 0x111215)
    public static let engageChip = Color(hex: 0x212226)
    public static let engageTrack = Color(hex: 0x050607)
    public static let engageMedallion = Color(hex: 0x202125)
    public static let engageMedallionRing = Color(rgba: 0xFFFFFF24)
    public static let engageRim = Color(hex: 0xE4FFE9)

    // Today: the dark battery tab and the Stats / Calendar toggle.
    public static let tabFrameTop = Color(hex: 0x212225)
    public static let tabFrameMid = Color(hex: 0x1E1F22)
    public static let tabFrameBottom = Color(hex: 0x1B1C1F)
    public static let tabFaceTop = Color(hex: 0x1D1E21)
    public static let tabFaceMid = Color(hex: 0x16171A)
    public static let tabGrip = Color(hex: 0x8E9199)
    public static let toggleTrackEdge = Color(hex: 0x232326)

    // Today: pass-mode labels, day states and the ticket stub.
    public static let passLabelBright = Color(hex: 0xD1D1D6)
    public static let passNumeralMissed = Color(hex: 0x636366)
    public static let passNumeralOutside = Color(hex: 0x48484A)
    public static let passTodayLabel = Color(hex: 0xD5DAE3)
    public static let passSum = Color(hex: 0xAEAEB2)
    public static let waitingAmber = Color(hex: 0xFFB21A)
    public static let slotFill = Color(hex: 0x0F0F11)
    public static let slotEdge = Color(hex: 0x3A3A3E)
    public static let ticketStubPaper = Color(hex: 0xDBDAD7)
    /// The daily pass claim: the scrim it dims the app with, the gold flare over the ticket's character, and the
    /// spectrum streak that crosses its label bar with the glare.
    public static let claimScrim = Color(hex: 0x030305)
    public static let claimFlare = Color(hex: 0xFFD36A)
    /// A CRT's electron beam: the blue-white line a tube draws as it powers on or off.
    public static let crtBeam = Color(hex: 0xDDEBFF)
    public static let crtInk = Color(hex: 0x050608)
    public static let crtGlow = Color(hex: 0x141416)
    public static let crtThumb = Color(hex: 0x151517)
    public static let tvBezelTop = Color(hex: 0x1C1D20)
    static let claimSpectrumRose = Color(hex: 0xFF5F7A)
    static let claimSpectrumGold = Color(hex: 0xFFC94A)
    static let claimSpectrumMint = Color(hex: 0x7CF29A)
    static let claimSpectrumSky = Color(hex: 0x52D8FF)
    static let claimSpectrumIris = Color(hex: 0x8B7BFF)
    static let claimSpectrumOrchid = Color(hex: 0xFF6FE0)
    public static let claimSpectrum = [claimSpectrumRose, claimSpectrumGold, claimSpectrumMint, claimSpectrumSky,
                                       claimSpectrumIris, claimSpectrumOrchid]

    // chrome.*: raised chrome, one finish per meaning.
    public static let chromePolishedRim = Color(hex: 0xFFFFFF)
    public static let chromePolishedLit = Color(hex: 0xE6EAF1)
    public static let chromePolishedShade = Color(hex: 0xBEC1D6)
    public static let chromePolishedWall = Color(hex: 0x4B5364)
    public static let chromePolishedInk = Color(hex: 0x1B1E25)
    public static let chromeSatinRim = Color(hex: 0xECEEF2)
    public static let chromeSatinLit = Color(hex: 0xD2D6DE)
    public static let chromeSatinShade = Color(hex: 0xC2C6D4)
    public static let chromeSatinWall = Color(hex: 0x4B5364)
    public static let chromeSatinInk = Color(hex: 0x2A2D35)
    public static let chromeGraphiteRim = Color(hex: 0x5B616E)
    public static let chromeGraphiteLit = Color(hex: 0x2B2D34)
    public static let chromeGraphiteShade = Color(hex: 0x212329)
    public static let chromeGraphiteWall = Color(hex: 0x121316)
    public static let chromeGraphiteInk = Color(hex: 0x8E8E93)
    public static let chromeGlint = Color(hex: 0xCFE2F7)
    public static let chromeKeyline = Color(hex: 0x050507)
}

/// The A1 ink levels, as the alphas Today ships (`#RRGGBB` + this byte).
nonisolated public enum PublicInkLevel {
    public static let drawerDot: Double = 0xD9 / 255
    public static let lit: Double = 0xD1 / 255
    public static let trailing: Double = 0xB8 / 255
    public static let label: Double = 0x8F / 255
    public static let glow: Double = 0x80 / 255
    public static let ring: Double = 0x29 / 255
    public static let rule: Double = 0x1F / 255
    public static let collar: Double = 0x1A / 255
    public static let ghost: Double = 0x12 / 255
    public static let wash: Double = 0x0F / 255
    public static let glassWash: Double = 0x07 / 255
    public static let drawerRing: Double = 0x2E / 255
}

/// One Battery state's Today inks: the A1 flat ink for the deck, tab and head, and the lamp-toned drawer slab.
nonisolated public struct PublicLampTone: Hashable, Sendable {
    /// A1 flat ink: deck bay, tab and head LCD.
    public let ink: Color
    /// The ink 70% of the way to white, for a partial chamber's leading edge.
    public let edge: Color
    /// Drawer slab chamber fill runs top to base.
    public let drawerTop: Color
    public let drawerBase: Color
    public let drawerEdge: Color
    /// Drawer track (7%), collar (10%) and well wash (6%) take this ink. Cobalt uses its top, the rest their base.
    public let drawerAccent: Color
    public let drawerDot: Color
    public let drawerRing: Color
}

nonisolated public extension BatteryChamberReading.State {
    var lampTone: PublicLampTone {
        switch self {
        case .green:
            .lamp(PublicColor.a1Green, PublicColor.a1GreenEdge,
                  top: PublicColor.drawerGreenTop, base: PublicColor.drawerGreen, edge: PublicColor.drawerGreenEdge)
        case .amber:
            .lamp(PublicColor.a1Amber, PublicColor.a1AmberEdge,
                  top: PublicColor.drawerAmberTop, base: PublicColor.drawerAmber, edge: PublicColor.drawerAmberEdge)
        case .cobalt:
            PublicLampTone(ink: PublicColor.a1Cobalt, edge: PublicColor.a1CobaltEdge,
                           drawerTop: PublicColor.drawerCobaltTop, drawerBase: PublicColor.drawerCobalt,
                           drawerEdge: PublicColor.drawerCobaltEdge, drawerAccent: PublicColor.drawerCobaltTop,
                           drawerDot: PublicColor.drawerCobaltTop, drawerRing: PublicColor.drawerCobaltRing)
        case .crimson:
            .lamp(PublicColor.a1Crimson, PublicColor.a1CrimsonEdge,
                  top: PublicColor.drawerCrimsonTop, base: PublicColor.drawerCrimson, edge: PublicColor.drawerCrimsonEdge)
        }
    }
}

nonisolated private extension PublicLampTone {
    static func lamp(_ ink: Color, _ edge: Color, top: Color, base: Color, edge drawerEdge: Color) -> PublicLampTone {
        PublicLampTone(ink: ink, edge: edge, drawerTop: top, drawerBase: base, drawerEdge: drawerEdge, drawerAccent: base,
                       drawerDot: base.opacity(PublicInkLevel.drawerDot), drawerRing: base.opacity(PublicInkLevel.drawerRing))
    }
}

nonisolated enum ShutterColor {
    static let silverRail = [0x9398A1, 0x43464D, 0x1E2026, 0x7C8087]
    static let graphiteRail = [0x666B74, 0x282B30, 0x111216, 0x50545C]
    static let silver = [0xA5A9B1, 0xF2F2F2, 0xBFC2CA, 0xE7E9EE]
    static let graphite = [0x292C31, 0x454850, 0x27292E, 0x383B41]
    static let disabled = [0x303237, 0x26282C]
    static let confirmed = [0x101513, 0x18221B]
    static let receipt = Color(hex: 0xB9F5C6)
    static let silverWall = Color(hex: 0x585D65)
    static let graphiteWall = Color(hex: 0x151619)
}

nonisolated public enum PublicRadius {
    static let shutter: CGFloat = 14
    public static let sidebarRow: CGFloat = 14
    public static let tick: CGFloat = 1
    public static let indicator: CGFloat = 2
    public static let placeholder: CGFloat = 3
    public static let loadingBar: CGFloat = 4
    public static let pip: CGFloat = 1.5
    static let activityCell: CGFloat = 2.5

    public static let slab: CGFloat = 22
    public static let well: CGFloat = 12
    public static let instrument: CGFloat = 14
    public static let lcd: CGFloat = 10
    public static let iconWell: CGFloat = 8
    static let displayStamp: CGFloat = 8
    public static let head: CGFloat = 36
    public static let tile: CGFloat = 18
    public static let banner: CGFloat = 20
    public static let bannerScreen: CGFloat = 14
    public static let drawerGroup: CGFloat = 18
    public static let drawerTile: CGFloat = 16
    public static let heroSlab: CGFloat = 38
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

enum MarkInk {
    static let gold = [Color(hex: 0xF4F22A), Color(hex: 0xF6B819), Color(hex: 0xEA7C12)]
    static let steel = [Color(hex: 0x9DA0A6), Color(hex: 0x84878D), Color(hex: 0x666970)]
    static let channel = PublicColor.sidebarChamber
    static let green = PublicColor.lcdInk
    static let blue = Color(hex: 0xBFCEF6)
    static func font(_ size: CGFloat) -> Font { SystemTypography().font(.text(size, .black, italic: true)) }
}
