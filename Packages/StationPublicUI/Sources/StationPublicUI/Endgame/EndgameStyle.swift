import StationCore
import StationDesignKit
import SwiftUI

enum EndgameStyle {
    static let sectionTitle = PublicTextStyle(21, .bold, tracking: -0.01)
    static let sectionMeta = PublicTextStyle(13, tabular: true, color: PublicColor.detail)
    static let rowTitle = PublicTextStyle(16, .semibold)
    static let detail = PublicTextStyle(13, color: PublicColor.detail)
    static let detailFigure = PublicTextStyle(13, .semibold, tabular: true)
    static let muted = PublicTextStyle(12, tabular: true, color: PublicColor.muted)
    static let caption = PublicTextStyle(11, tabular: true, color: PublicColor.muted)
    static let kicker = PublicTextStyle(10.5, .bold, tracking: 0.12, color: PublicColor.detail, maxScale: 1.3)

    static let figure = PublicTextStyle(26, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.3)
    static let assaultCycleFigure = PublicTextStyle(40, .semibold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.2)
    static let bossFigure = PublicTextStyle(28, .semibold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.25)
    static let bossStageTitle = PublicTextStyle(20, .bold, tracking: -0.01, color: PublicColor.white, maxScale: 1.2)
    static let sideFigure = PublicTextStyle(17, .bold, expanded: true, tabular: true, maxScale: 1.3)
    static let heroFigure = PublicTextStyle(34, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.2)
    static let countdownFigure = PublicTextStyle(17, .bold, expanded: true, tabular: true, maxScale: 1.3)
    static let unit = PublicTextStyle(13, color: PublicColor.muted)
    static let delta = PublicTextStyle(15, .bold, tabular: true)
    static let smallDelta = PublicTextStyle(12, .bold, tabular: true)
    static let stat = PublicTextStyle(15, .bold, tabular: true)
    static let starsToGo = PublicTextStyle(15, .semibold)
    static let bossRemaining = PublicTextStyle(12, .semibold, color: PublicColor.amber)
    static let stageChip = PublicTextStyle(11, .semibold, color: stageChipInk, maxScale: 1.25)
    static let sealedTag = PublicTextStyle(12, .semibold, color: PublicColor.amber, maxScale: 1.2)
    static let newBestBadge = PublicTextStyle(10, .heavy, tracking: 0.14, color: PublicColor.white, maxScale: 1.1)

    static let ceremonyHeaderTitle = PublicTextStyle(17, .semibold, color: PublicColor.text, maxScale: 1.2)
    static let ceremonyHeaderSub = PublicTextStyle(12, color: PublicColor.muted, maxScale: 1.2)
    static let ceremonyBossSub = PublicTextStyle(15, .semibold, color: stageTintInk, maxScale: 1.2)
    static let ceremonyBestTitle = PublicTextStyle(40, .black, color: PublicColor.white, maxScale: 1.15)
    static let ceremonyThirdStarTitle = PublicTextStyle(30, .bold, tracking: -0.01, color: PublicColor.white, maxScale: 1.15)
    static let ceremonyScoreHero = PublicTextStyle(64, .semibold, expanded: true, tracking: -0.03, tabular: true, color: PublicColor.white, maxScale: 1.1)
    static let ceremonyScoreDelta = PublicTextStyle(20, .bold, tabular: true, color: PublicColor.up, maxScale: 1.15)
    static let ceremonyScoreSub = PublicTextStyle(14, tabular: true, color: PublicColor.detail, maxScale: 1.2)
    static let ceremonyRailLabel = PublicTextStyle(13, .semibold, tabular: true, color: PublicColor.figureDim, maxScale: 1.2)
    static let ceremonyNextKicker = PublicTextStyle(12, .semibold, tracking: 0.02, color: PublicColor.muted, maxScale: 1.2)
    static let ceremonyNextTitle = PublicTextStyle(15, .semibold, color: PublicColor.text, maxScale: 1.2)
    static let ceremonyCycleScore = PublicTextStyle(48, .semibold, expanded: true, tracking: -0.03, tabular: true, color: PublicColor.text, maxScale: 1.1)
    static let ceremonyCompletion = PublicTextStyle(28, .black, tabular: true, color: PublicColor.white, maxScale: 1.1)
    static let ceremonyTrophyMark = PublicTextStyle(15, .black, tabular: true, color: PublicColor.white, maxScale: 1.1)
    static let ceremonyCycleDelta = PublicTextStyle(17, .bold, tabular: true, color: PublicColor.up, maxScale: 1.15)
    static let ceremonyTriptychScore = PublicTextStyle(17, .semibold, expanded: true, tabular: true, color: PublicColor.white, maxScale: 1.1)
    static let ceremonyShelfTileMark = PublicTextStyle(15, .black, italic: true, color: PublicColor.figureDim, maxScale: 1.1)
    static let ceremonyShelfTileScore = PublicTextStyle(13, .semibold, tabular: true, color: PublicColor.figureDim, maxScale: 1.1)
    static let ceremonyShelfTileDate = PublicTextStyle(10, color: PublicColor.muted, maxScale: 1.1)
    static let ceremonyButton = PublicTextStyle(16, .bold, maxScale: 1.15)

    static let trophyKicker = PublicTextStyle(9, .heavy, tracking: 0.16, color: trophyKickerInk, maxScale: 1)
    static let trophyDate = PublicTextStyle(9, .medium, tracking: 0.08, color: trophyDateInk, maxScale: 1)
    static let trophyScore = PublicTextStyle(30, .semibold, expanded: true, tracking: -0.02, tabular: true, color: PublicColor.white, maxScale: 1)
    static let trophyDeltaSub = PublicTextStyle(11, tabular: true, color: trophySubInk, maxScale: 1)
    static let trophyPillScore = PublicTextStyle(11, .semibold, tabular: true, color: PublicColor.text, maxScale: 1)
    static let trophyFooterLead = PublicTextStyle(10, .bold, tracking: 0.12, color: trophyFooterInk, maxScale: 1)
    static let trophyFooterTrail = PublicTextStyle(9, .medium, tracking: 0.1, color: trophyFooterMuted, maxScale: 1)
    static let trophyCalloutSub = PublicTextStyle(9, .heavy, tracking: 0.16, color: PublicColor.white, maxScale: 1)
    static let trophyCalloutFigure = PublicTextStyle(22, .black, tabular: true, color: PublicColor.white, maxScale: 1)
    static let trophyResult = PublicTextStyle(58, .black, tabular: true, color: PublicColor.white, maxScale: 1)
    static let trophySheetTitle = PublicTextStyle(15, .semibold, color: PublicColor.white, maxScale: 1.2)
    static let trophySheetSub = PublicTextStyle(13, color: trophySheetMuted, maxScale: 1.2)
    static let trophyActionRow = PublicTextStyle(17, color: PublicColor.white, maxScale: 1.2)

    static let cellLabel = PublicTextStyle(11, tabular: true, color: PublicColor.muted, maxScale: 1.2)
    static let criticalLabel = PublicTextStyle(11, .semibold, color: PublicColor.figureDim, maxScale: 1.2)
    static let sideLabel = PublicTextStyle(13, .semibold, color: PublicColor.figureDim)
    static let plus = PublicTextStyle(13, .semibold, color: PublicColor.muted)
    static let tag = PublicTextStyle(11, .semibold, color: PublicColor.figureDim, maxScale: 1.3)
    static let teamNames = PublicTextStyle(12, color: PublicColor.figureDim)
    static let notAttempted = PublicTextStyle(15, .semibold, color: PublicColor.muted)
    static let barLabel = PublicTextStyle(9, .semibold, color: PublicColor.muted, maxScale: 1.2)
    static let legend = PublicTextStyle(12, color: PublicColor.figureDim)
    static let month = PublicTextStyle(10.5, .semibold, tracking: 0.06, color: PublicColor.muted, maxScale: 1.2)
    static let chartEnd = PublicTextStyle(12, .bold, tabular: true, maxScale: 1.2)
    static let keyLabel = PublicTextStyle(14, .bold)
    static let glyph = PublicTextStyle(30, .black, expanded: true, italic: true, maxScale: 1.2)
    static let gridDate = PublicTextStyle(8.5, .bold, tabular: true, color: faint, maxScale: 1.1)
    static let chevron = PublicTextStyle(13, .semibold, color: faint)
    static let faceInitials = PublicTextStyle(13, .heavy, expanded: true, italic: true, maxScale: 1)
    static let faceInitialsSmall = PublicTextStyle(10, .heavy, expanded: true, italic: true, maxScale: 1)
    static let bossInitials = PublicTextStyle(30, .black, expanded: true, italic: true, maxScale: 1)
    static let trackDay = PublicTextStyle(11, tabular: true, color: PublicColor.muted, maxScale: 1.2)
    static let chartKicker = PublicTextStyle(9.5, .bold, tracking: 0.1, color: PublicColor.muted, maxScale: 1.1)
    static let listDate = PublicTextStyle(13, .semibold, tabular: true)
    static let listName = PublicTextStyle(15, .semibold)
    static let listGlyph = PublicTextStyle(18, .black, expanded: true, italic: true, maxScale: 1.2)
    static let buffTitle = PublicTextStyle(15, .semibold)
    static let buffInitial = PublicTextStyle(14, .heavy, expanded: true, italic: true, color: PublicColor.muted, maxScale: 1)
    static let bestGlyph = PublicTextStyle(26, .black, expanded: true, italic: true, maxScale: 1.2)
    static let shareGlyph = PublicTextStyle(24, .black, expanded: true, italic: true, maxScale: 1)
    static let shareIcon = PublicTextStyle(15, .medium, color: PublicColor.muted)
    static let divider = PublicTextStyle(11, .semibold, tracking: 0.04, color: PublicColor.detail, maxScale: 1.3)
    static let toggle = PublicTextStyle(15)
    static let gridDay = PublicTextStyle(10, .bold, tabular: true, color: faint, maxScale: 1.1)

    static let scanMenuCompact = PublicTextStyle(15, .medium, color: PublicColor.detail, maxScale: 1.25)
    static let scanMenuBar = PublicTextStyle(17, color: PublicColor.detail, maxScale: 1.2)
    static let scanBackBar = PublicTextStyle(17, color: PublicColor.text, maxScale: 1.2)
    static let scanEntryTitle = PublicTextStyle(17, .semibold, color: PublicColor.text, maxScale: 1.25)
    static let scanFoldedTitle = PublicTextStyle(15, .semibold, color: scanSoftText, maxScale: 1.25)
    static let scanScopeTitle = PublicTextStyle(34, .bold, tracking: -0.02, color: PublicColor.text, maxScale: 1.2)
    static let scanScopeSubtitle = PublicTextStyle(15, color: PublicColor.detail, maxScale: 1.25)
    static let scanScopeBayName = PublicTextStyle(15, .bold, color: PublicColor.white, maxScale: 1.2)
    static let scanCycleHeading = PublicTextStyle(22, .bold, tracking: -0.01, color: PublicColor.text, maxScale: 1.2)
    static let scanButtonLabel = PublicTextStyle(17, .semibold, color: PublicColor.ground, maxScale: 1.2)
    static let scanCustomTitle = PublicTextStyle(17, .semibold, color: scanSoftText, maxScale: 1.25)
    static let scanSweepTitle = PublicTextStyle(28, .bold, tracking: -0.02, color: PublicColor.text, maxScale: 1.2)
    static let scanSweepBayName = PublicTextStyle(14, .bold, color: PublicColor.white, maxScale: 1.2)
    static let scanDeckBossName = PublicTextStyle(17, .bold, tracking: -0.01, color: PublicColor.white, maxScale: 1.2)
    static let scanGradeWord = PublicTextStyle(13, .bold, tracking: 0.08, color: PublicColor.text, maxScale: 1.2)
    static let scanAgentNames = PublicTextStyle(12, color: PublicColor.detail, maxScale: 1.25)
    static let scanCounter = PublicTextStyle(13, .semibold, tabular: true, color: PublicColor.text, maxScale: 1.2)
    static let scanCounterHint = PublicTextStyle(13, color: PublicColor.muted, maxScale: 1.2)
    static let scanThinRoster = PublicTextStyle(12.5, color: PublicColor.glassDetail, maxScale: 1.15)
    static let scanWhyTitle = PublicTextStyle(22, .bold, tracking: -0.01, color: PublicColor.text, maxScale: 1.25)
    static let scanWhyLead = PublicTextStyle(15, .semibold, color: PublicColor.text, maxScale: 1.3)
    static let scanWhyBody = PublicTextStyle(15, color: PublicColor.detail, maxScale: 1.3)

    static let scanScopeRadius: CGFloat = 28
    static let scanScopeWellRadius: CGFloat = 21
    static let scanCardRadius: CGFloat = 24
    static let scanPortraitRadius: CGFloat = 16
    static let scanSweepPortraitRadius: CGFloat = 15
    static let scanMiniSliceRadius: CGFloat = 6
    static let scanChipRadius: CGFloat = 6
    static let scanGradePillRadius: CGFloat = 13
    static let scanLockBadgeRadius: CGFloat = 10
    static let scanDotRadius: CGFloat = 3
    static let scanLampRadius: CGFloat = 2

    static let scanSoftText = Color(hex: 0xE4E5E8)
    static let scanWellGround = Color(hex: 0x0A0B0D)
    static let scanHintIcon = Color(hex: 0x6E7278)
    static let scanAmberDot = Color(hex: 0xFFB020)
    static let scanActiveGradeFill = Color(rgba: 0xFFFFFF17)
    static let scanActiveGradeRing = Color(rgba: 0xFFFFFF12)
    static let scanFoldedTop = Color(hex: 0x232528)
    static let scanFoldedBottom = Color(hex: 0x1C1D20)
    static let scanPhosphorSweep = Color(rgba: 0x8DFF9ECC)
    static let scanLampGood = Color(hex: 0xD0D2D6)
    static let scanLampSweep = Color(rgba: 0xF5F5F566)

    static let dim = PublicColor.dimMetal
    static let openSilver = Color(hex: 0xB9BCC1)
    static let keyBottom = Color(hex: 0x1C1D20)
    static let shareStops: [Gradient.Stop] = [
        .init(color: Color(hex: 0x202226), location: 0),
        .init(color: Color(hex: 0x141517), location: 0.55),
        .init(color: Color(hex: 0x101113), location: 1),
    ]
    static let shareRadius: CGFloat = 20
    static let trophyInnerRadius: CGFloat = 16
    static let socketRadius: CGFloat = 8
    static let ceremonyStarRadius: CGFloat = 12
    static let ceremonyLitStarRadius: CGFloat = 14
    static let pipRadius: CGFloat = 3
    static let trophyPillRadius: CGFloat = 10
    static let trophyMiniThumbRadius: CGFloat = 7
    static let trophyDrawerRadius: CGFloat = 38
    static let trophyActionRadius: CGFloat = 12
    static let seasonSlotRadius: CGFloat = 3
    static let faint = Color(hex: 0x6A6E75)
    static let silver = PublicColor.figureDim
    static let silverDeep = Color(hex: 0x8A8D92)
    static let fresh = PublicColor.liveGreen
    static let shiyuLine = Color(hex: 0xC9CCD1)
    static let ratingS = Color(hex: 0xFF7A1A)
    static let ratingB = Color(hex: 0x6FB7FF)
    static let tagGround = Color(rgba: 0xFFFFFF0F)
    static let stageChipGround = Color(rgba: 0xFFFFFF1F)
    static let stageChipInk = Color(hex: 0xF0F0F2)
    static let stageTintInk = Color(hex: 0xE6E8FF)
    static let track = Color(rgba: 0xFFFFFF0D)
    static let rail = Color(rgba: 0xFFFFFF14)
    static let unlitStarAmber = Color(rgba: 0xFFB40040)
    static let unlitStarWhite = Color(rgba: 0xFFFFFF26)
    static let socketAmberInk = Color(hex: 0x5A4618)
    static let socketAmberGlow = Color(rgba: 0xFFB40026)
    static let socketAmberHalo = Color(rgba: 0xFFB40066)
    static let lcdSubInk = Color(hex: 0x5FBF72)
    static let lcdDigitGlow = Color(rgba: 0x50FF7899)
    static let sheetTop = Color(hex: 0x1C1D20)
    static let sheetMid = Color(hex: 0x141517)
    static let sheetBottom = Color(hex: 0x121315)
    static let grabberInk = Color(rgba: 0xFFFFFF4D)
    static let ceremonyCloseTop = Color(rgba: 0x464A50D9)
    static let ceremonyCloseBottom = Color(rgba: 0x26282CD9)
    static let litStarHalo = Color(rgba: 0xFFFFFF73)
    static let litPipGlow = Color(rgba: 0xFFFFFFB3)
    static let stageBorder = Color(rgba: 0xFFFFFF2E)
    static let stageOuterLine = Color(rgba: 0x00000040)
    static let trophyBackdropCenter = Color(hex: 0x1A1C4A)
    static let trophyDrawerGround = Color(hex: 0x1C1C1E)
    static let trophyActionGroup = Color(hex: 0x2C2C2E)
    static let trophyCloseButton = Color(rgba: 0xFFFFFF1F)
    static let trophyCloseIcon = Color(hex: 0xAEAEB2)
    static let trophyDivider = Color(rgba: 0xFFFFFF1A)
    static let trophySheetMuted = Color(hex: 0x8E8E93)
    static let trophySlabTop = Color(hex: 0x22243A)
    static let trophySlabMid = Color(hex: 0x17182A)
    static let trophySlabBottom = Color(hex: 0x111220)
    static let trophyKickerInk = Color(rgba: 0xFFFFFFE6)
    static let trophyDateInk = Color(rgba: 0xC9CEFFB3)
    static let trophySubInk = Color(hex: 0xA9AEC8)
    static let trophyFooterInk = Color(hex: 0xC9CEFF)
    static let trophyFooterMuted = Color(hex: 0x7D82A6)
    static let trophyPillGround = Color(rgba: 0xFFFFFF0F)
    static let trophyPillHighlight = Color(rgba: 0xFFFFFF1F)
    static let trophyPillBorder = Color(rgba: 0xFFFFFF14)
    static let chromaDividerStops: [Gradient.Stop] = [
        .init(color: Color(rgba: 0x9AA6FF00), location: 0),
        .init(color: Color(hex: 0xC9D0FF), location: 0.20),
        .init(color: Color(hex: 0xFFFFFF), location: 0.45),
        .init(color: Color(hex: 0xFFC6E8), location: 0.62),
        .init(color: Color(hex: 0x9EE8FF), location: 0.80),
        .init(color: Color(rgba: 0x9AA6FF00), location: 1),
    ]
    static let fireCore = Color(hex: 0xA23C12)
    static let fireMid = Color(hex: 0x4A190B)
    static let fireDeep = Color(hex: 0x150A08)
    static let fireFloor = Color(hex: 0xFF6A2A)
    static let fireHorizon = Color(hex: 0xFF8A4A)
    static let fireCone = Color(hex: 0xFFD0B8)
    static let fireSlabTop = Color(hex: 0x35201A)
    static let fireSlabMid = Color(hex: 0x241511)
    static let fireSlabBottom = Color(hex: 0x190E0C)

    static let iceCore = Color(hex: 0x19708E)
    static let iceMid = Color(hex: 0x0C2D3B)
    static let iceDeep = Color(hex: 0x070C10)
    static let iceFloor = Color(hex: 0x6FE3FF)
    static let iceHorizon = Color(hex: 0x8FEAFF)
    static let iceCone = Color(hex: 0xC7F4FF)
    static let iceSlabTop = Color(hex: 0x1B2B36)
    static let iceSlabMid = Color(hex: 0x121E26)
    static let iceSlabBottom = Color(hex: 0x0D151B)

    static let electricCore = Color(hex: 0x3A40CC)
    static let electricHeroCore = Color(hex: 0x4C57FF)
    static let electricMid = Color(hex: 0x191A5C)
    static let electricHeroMid = Color(hex: 0x23257E)
    static let electricDeep = Color(hex: 0x08081A)
    static let electricHeroDeep = Color(hex: 0x0B0B24)
    static let electricFloor = Color(hex: 0x7C88FF)
    static let electricHeroFloor = Color(hex: 0x8C96FF)
    static let electricHorizon = Color(hex: 0x9AA6FF)
    static let electricHeroHorizon = Color(hex: 0xC3CAFF)
    static let electricCone = Color(hex: 0xC9D0FF)

    static let physicalCore = Color(hex: 0x8F6A14)
    static let physicalMid = Color(hex: 0x3D2B08)
    static let physicalDeep = Color(hex: 0x120E06)
    static let physicalFloor = Color(hex: 0xF2C14E)
    static let physicalHorizon = Color(hex: 0xFFD97D)
    static let physicalCone = Color(hex: 0xFFF0C2)
    static let physicalSlabTop = Color(hex: 0x332B19)
    static let physicalSlabMid = Color(hex: 0x241D11)
    static let physicalSlabBottom = Color(hex: 0x18130B)

    static let etherCore = Color(hex: 0x8E1F63)
    static let etherMid = Color(hex: 0x3B0D2B)
    static let etherDeep = Color(hex: 0x110610)
    static let etherFloor = Color(hex: 0xFF4FB0)
    static let etherHorizon = Color(hex: 0xFF8AD0)
    static let etherCone = Color(hex: 0xFFC7E8)
    static let etherSlabTop = Color(hex: 0x331B2E)
    static let etherSlabMid = Color(hex: 0x221220)
    static let etherSlabBottom = Color(hex: 0x170C16)

    static let windCore = Color(hex: 0x1B7E58)
    static let windMid = Color(hex: 0x0C3626)
    static let windDeep = Color(hex: 0x06100C)
    static let windFloor = Color(hex: 0x5CE0A0)
    static let windHorizon = Color(hex: 0x92F2C4)
    static let windCone = Color(hex: 0xC9FFE5)
    static let windSlabTop = Color(hex: 0x1A2E26)
    static let windSlabMid = Color(hex: 0x11201A)
    static let windSlabBottom = Color(hex: 0x0C1612)

    static let neutralCore = Color(hex: 0x3A3D45)
    static let neutralMid = Color(hex: 0x1E2025)
    static let neutralDeep = Color(hex: 0x0C0D10)
    static let neutralFloor = Color(hex: 0x9EA2AC)
    static let neutralHorizon = Color(hex: 0xC8CCD6)
    static let neutralCone = Color(hex: 0xE6E8EE)
    static let neutralSlabTop = Color(hex: 0x24262B)
    static let neutralSlabMid = Color(hex: 0x18191D)
    static let neutralSlabBottom = Color(hex: 0x111215)
}

struct EndgameStagePalette {
    let core: Color
    let mid: Color
    let deep: Color
    let floor: Color
    let horizon: Color
    let cone: Color
    let slabTop: Color
    let slabMid: Color
    let slabBottom: Color

    static func forAttribute(_ attribute: Attribute?, hero: Bool = false) -> EndgameStagePalette {
        switch attribute {
        case .fire:
            EndgameStagePalette(core: EndgameStyle.fireCore, mid: EndgameStyle.fireMid, deep: EndgameStyle.fireDeep,
                                floor: EndgameStyle.fireFloor, horizon: EndgameStyle.fireHorizon, cone: EndgameStyle.fireCone,
                                slabTop: EndgameStyle.fireSlabTop, slabMid: EndgameStyle.fireSlabMid,
                                slabBottom: EndgameStyle.fireSlabBottom)
        case .ice:
            EndgameStagePalette(core: EndgameStyle.iceCore, mid: EndgameStyle.iceMid, deep: EndgameStyle.iceDeep,
                                floor: EndgameStyle.iceFloor, horizon: EndgameStyle.iceHorizon, cone: EndgameStyle.iceCone,
                                slabTop: EndgameStyle.iceSlabTop, slabMid: EndgameStyle.iceSlabMid,
                                slabBottom: EndgameStyle.iceSlabBottom)
        case .electric:
            EndgameStagePalette(core: hero ? EndgameStyle.electricHeroCore : EndgameStyle.electricCore,
                                mid: hero ? EndgameStyle.electricHeroMid : EndgameStyle.electricMid,
                                deep: hero ? EndgameStyle.electricHeroDeep : EndgameStyle.electricDeep,
                                floor: hero ? EndgameStyle.electricHeroFloor : EndgameStyle.electricFloor,
                                horizon: hero ? EndgameStyle.electricHeroHorizon : EndgameStyle.electricHorizon,
                                cone: EndgameStyle.electricCone,
                                slabTop: EndgameStyle.trophySlabTop, slabMid: EndgameStyle.trophySlabMid,
                                slabBottom: EndgameStyle.trophySlabBottom)
        case .physical:
            EndgameStagePalette(core: EndgameStyle.physicalCore, mid: EndgameStyle.physicalMid, deep: EndgameStyle.physicalDeep,
                                floor: EndgameStyle.physicalFloor, horizon: EndgameStyle.physicalHorizon,
                                cone: EndgameStyle.physicalCone,
                                slabTop: EndgameStyle.physicalSlabTop, slabMid: EndgameStyle.physicalSlabMid,
                                slabBottom: EndgameStyle.physicalSlabBottom)
        case .ether:
            EndgameStagePalette(core: EndgameStyle.etherCore, mid: EndgameStyle.etherMid, deep: EndgameStyle.etherDeep,
                                floor: EndgameStyle.etherFloor, horizon: EndgameStyle.etherHorizon, cone: EndgameStyle.etherCone,
                                slabTop: EndgameStyle.etherSlabTop, slabMid: EndgameStyle.etherSlabMid,
                                slabBottom: EndgameStyle.etherSlabBottom)
        case .wind:
            EndgameStagePalette(core: EndgameStyle.windCore, mid: EndgameStyle.windMid, deep: EndgameStyle.windDeep,
                                floor: EndgameStyle.windFloor, horizon: EndgameStyle.windHorizon, cone: EndgameStyle.windCone,
                                slabTop: EndgameStyle.windSlabTop, slabMid: EndgameStyle.windSlabMid,
                                slabBottom: EndgameStyle.windSlabBottom)
        default:
            EndgameStagePalette(core: EndgameStyle.neutralCore, mid: EndgameStyle.neutralMid, deep: EndgameStyle.neutralDeep,
                                floor: EndgameStyle.neutralFloor, horizon: EndgameStyle.neutralHorizon,
                                cone: EndgameStyle.neutralCone,
                                slabTop: EndgameStyle.neutralSlabTop, slabMid: EndgameStyle.neutralSlabMid,
                                slabBottom: EndgameStyle.neutralSlabBottom)
        }
    }
}

struct EndgameSectionHeader<Trailing: View>: View {
    let title: String
    let trailing: Trailing

    init(_ title: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).publicText(EndgameStyle.sectionTitle).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 4)
    }
}

struct EndgameHairline: View {
    var leading: CGFloat = 0

    var body: some View {
        StationHairline(leading: leading)
    }
}
