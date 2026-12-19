import StationCore
import StationDesignKit
import SwiftUI

/// The materials and inks one skin casts every card in. Both cards read from here, so a skin is one entry.
nonisolated struct ShareCardTheme: Sendable {
    struct Inks: Sendable {
        let figure: Color
        let legend: Color
        let accent: Color

        init(_ figure: UInt32, _ legend: UInt32, _ accent: UInt32) {
            self.figure = Color(rgba: figure)
            self.legend = Color(rgba: legend)
            self.accent = Color(rgba: accent)
        }
    }

    /// The picture window, whether an agent's or a boss's.
    struct Window: Sendable {
        let frame: ShareCardMaterial
        let inset: CGFloat
        let frameRadius: CGFloat
        let screenRadius: CGFloat
    }

    struct GradeTile: Sendable {
        let rim: ShareCardMaterial
        let face: ShareCardMaterial
        let label: Color
        let rolls: Color
    }

    let skin: ShareCardSkin
    /// Ink on the slabs.
    let panel: Inks
    /// Ink in the recesses.
    let well: Inks
    let phosphor: Color
    let lamp: UInt32
    let vent: UInt32
    let strip: UInt32

    let rim: ShareCardMaterial
    let body: ShareCardMaterial
    let bodyInset: CGFloat
    let slab: ShareCardMaterial
    let discSlab: ShareCardMaterial
    let recess: ShareCardMaterial
    /// The disc's substat box.
    let ledger: ShareCardMaterial
    let statScreen: ShareCardMaterial
    let rule: UInt32
    let statGlow: ShareCardGlow?
    let targetPlate: UInt32

    let agentWindow: Window
    let agentGlow: ShareCardPaint
    let ring: Color
    let windowGlass: ShareCardMaterial
    let grade: GradeTile
    let chipLit: ShareCardMaterial
    let chipDim: ShareCardMaterial
    let chipDimInk: Color
    let cellWell: ShareCardMaterial

    let stageWindow: Window
    let scoreScreen: ShareCardMaterial
    let scoreInk: Color
    let scoreGlow: ShareCardGlow?
    let starLight: UInt32
    let starInk: Color

    var isPrint: Bool { skin == .interKnotPress }

    var rulerInk: UInt32 {
        switch skin {
        case .hardware: 0x878D90FF
        case .crtBroadcast: 0x96BE9DFF
        case .interKnotPress: Self.black
        case .titanium: 0x46505BFF
        }
    }

    /// The numbered tile that starts a Shiyu row. Titanium and the press set it dark, so it stands off their pale slabs.
    var nodeTile: ShareCardMaterial {
        switch skin {
        case .hardware: .slab([.blend(152, [(0x41444AFF, 0), (0x212327FF, 0.68)])])
        case .crtBroadcast: discSlab
        case .interKnotPress: .flat(Self.black)
        case .titanium: .slab([.blend(150, [(0x364050FF, 0), (0x080A10FF, 0.6)])])
        }
    }

    var nodeInks: Inks { isPrint ? Inks(Self.lime, Self.stock, Self.lime) : skin == .titanium ? well : panel }

    /// Print has no rounded corners.
    func radius(_ value: CGFloat) -> CGFloat { isPrint ? 0 : value }

    static func of(_ skin: ShareCardSkin) -> ShareCardTheme {
        switch skin {
        case .hardware: hardware
        case .crtBroadcast: crtBroadcast
        case .interKnotPress: interKnotPress
        case .titanium: titanium
        }
    }

    // MARK: Lit cells

    func cell(_ rgba: UInt32) -> ShareCardMaterial {
        guard !isPrint else { return .flat(Self.lime) }
        return ShareCardMaterial(paints: [.blend(180, [(0xF1FFF1FF, 0), (rgba, 0.28), (rgba, 0.76), (0x00000044, 1)])],
                                 shadows: [.outer(0, 0, 8, 0, rgba & 0xFFFFFF00 | 0x80)], isTranslucent: true)
    }

    static let cellOff = ShareCardMaterial.flat(0x303338FF)
    static let cellGreen: UInt32 = 0x1FDC4AFF

    // MARK: Tiers

    /// The build grade's ink on its tile.
    func gradeInk(_ tier: BuildGrade.Tier) -> ShareCardInk {
        switch skin {
        case .interKnotPress: return .hex(Self.black)
        case .titanium: return .gradient(angle: 126, stops: Self.foil)
        case .crtBroadcast: return .blend(180, [(0xF1FFD9FF, 0), (0x6AFF91FF, 1)])
        case .hardware:
            guard let tint = Self.tint(tier), tint != Self.gold else {
                return .blend(180, [(0xFFFFFAFF, 0.1), (0xFFF4BCFF, 0.48), (0xFFCD65FF, 0.49), (0xFFEFACFF, 0.82), (0xA47624FF, 1)])
            }
            return .blend(180, [(0xFFFFFFFF, 0.1), (0xFFFFFFFF, 0.48), (tint, 0.49), (0xFFFFFFFF, 1)])
        }
    }

    /// A disc's tier in the corner of its slab.
    func discTierInk(_ tier: BuildGrade.Tier) -> ShareCardInk {
        switch skin {
        case .interKnotPress: return .hex(Self.black)
        case .titanium: return .blend(115, [(0x0F263AFF, 0), (0x2444A3FF, 0.5), (0x4E2350FF, 1)])
        case .hardware, .crtBroadcast:
            guard let tint = Self.tint(tier) else { return .color(panel.legend) }
            return tint == Self.gold ? .color(panel.accent) : .hex(tint)
        }
    }

    private static func tint(_ tier: BuildGrade.Tier) -> UInt32? {
        switch tier {
        case .zero: 0xB2E7FFFF
        case .god, .sss, .s: gold
        case .ss: 0xDDCAFFFF
        case .a: 0xC86BFFFF
        case .b: nil
        }
    }

    // MARK: Shared paints

    static let black: UInt32 = 0x111214FF
    static let gold: UInt32 = 0xFFD478FF
    static let stock: UInt32 = 0xF4EBD5FF
    static let vermilion: UInt32 = 0xF43819FF
    static let cobalt: UInt32 = 0x1638BDFF
    static let lime: UInt32 = 0xD5FF30FF

    /// The chroma foil around titanium's windows, tiles and edge.
    static let foilStops: [(UInt32, CGFloat)] = [
        (0x9CFFD7FF, 0), (0xA7DBFFFF, 0.13), (0xEBABFFFF, 0.26), (0xFFF7ABFF, 0.36), (0xFFFFFFFF, 0.42),
        (0x86F1FDFF, 0.55), (0x798EF0FF, 0.69), (0xFABDFFFF, 0.82), (0xF4FFD1FF, 1),
    ]
    static let foil = ShareCardPaint.oklab(foilStops)
    static let foilPaint = ShareCardPaint.surface(.linear(angle: 126, stops: foil))

    private static let brushed: [ShareCardPaint] = [
        .linear(118, [(0x96A2ACFF, 0), (0xF5F8FAFF, 0.22), (0xBEC7D0FF, 0.44), (0xE6E9EFFF, 0.71), (0x929BA6FF, 1)]),
        .stripes(0, 0x06101F0B, from: 1, to: 2, every: 4),
        .stripes(0, 0xFFFFFF20, to: 1, every: 4),
    ]
    static let laid: [ShareCardPaint] = [.solid(stock), .stripes(105, 0x53300A08, to: 1, every: 3)]
    private static let ruled: [PublicShadow] = [.inset(0, 0, 0, 2, 0x151412FF)]
    private static let printed = ShareCardMaterial(paints: laid, shadows: ruled)

    static let tag = ShareCardMaterial.glass([.blend(145, [(0x454448A6, 0), (0x0A090D9C, 1)])])
    private static let sheen = ShareCardPaint.blend(126, [
        (0xFFFFFF20, 0.09), (0x00000000, 0.10), (0x00000000, 0.18), (0xFFFFFF16, 0.18), (0xFFFFFF16, 0.20), (0x00000000, 0.21),
    ])
    private static let windowSheen = ShareCardPaint.linear(160, [(0xFFFFFF1F, 0), (0xFFFFFF00, 0.30)])
    static let pictureGlass = ShareCardMaterial(paints: [.scanlines, windowSheen], shadows: [
        .inset(0, 0, 40, 0, 0x000000A6), .inset(0, 2, 6, 0, 0x000000CC), .inset(0, 1, 0, 0, 0xFFFFFF1F),
    ])
    private static let tileEdge: [PublicShadow] = [.inset(0, 1, 0, 0, 0xFFFFFFA8), .outer(0, 5, 15, 0, 0x00000088)]

    private static func statScreen(_ glow: UInt32) -> ShareCardMaterial {
        .well([.radial(.init(center: UnitPoint(x: 0.4, y: 0), extent: .farthestCorner,
                             stops: ShareCardPaint.plain([(glow, 0), (0x090B0CFF, 0.72)]))), .scanlines])
    }

    private static let totalScreen = ShareCardMaterial.well([
        .radial(.init(center: UnitPoint(x: 0.18, y: 0), extent: .farthestCorner,
                      stops: ShareCardPaint.plain([(0x16351EFF, 0), (0x07120CFF, 0.49), (0x060808FF, 1)]))), .scanlines,
    ])

    // MARK: Skins

    private static let hardware = ShareCardTheme(
        skin: .hardware,
        panel: Inks(0xF5F5F5FF, 0xC2C6CCFF, gold), well: Inks(0xF5F5F5FF, 0xC2C6CCFF, gold),
        phosphor: Color(rgba: 0x8DFF9EFF), lamp: 0x1FDC4AFF, vent: 0x0C0D0EFF, strip: 0x39D353FF,
        rim: ShareCardMaterial(paints: [.blend(150, [(0x787B81FF, 0), (0x393B3FFF, 0.13), (0x18191DFF, 0.42), (0x414349FF, 0.82),
                                                     (0x0D0E10FF, 1)])]),
        body: .slab([slabPaint]), bodyInset: 3,
        slab: .slab([slabPaint]),
        discSlab: .slab([.blend(148, [(0x414349FF, 0), (0x2B2D31FF, 0.37), (0x1F2125FF, 0.84)])]),
        recess: .well([wellPaint]), ledger: .well([wellPaint]),
        statScreen: statScreen(0x292315FF), rule: 0xFFFFFF1E, statGlow: amberGlow, targetPlate: 0x52E77914,
        agentWindow: Window(frame: .well([.blend(180, [(0x060709FF, 0), (0x131417FF, 0.7), (0x484B50FF, 1)])]),
                            inset: 7, frameRadius: 32, screenRadius: 26),
        agentGlow: .radial(.init(center: UnitPoint(x: 0.7, y: 0.35), extent: .fraction(0.8, 0.9), stops: ShareCardPaint.oklab([
            (0xB78624FF, 0), (0x5A4210FF, 0.33), (0x221906FF, 0.68), (0x0B0905FF, 1),
        ]))),
        ring: Color(rgba: 0xFFD379FF), windowGlass: pictureGlass,
        grade: GradeTile(
            rim: ShareCardMaterial(paints: [.blend(140, [(0xFFF9D5FF, 0), (0xA7762BFF, 0.29), (0x49321AFF, 0.51), (0xFFDF91FF, 0.8),
                                                         (0xAE7928FF, 1)])], shadows: tileEdge),
            face: .glass([.solid(0x241807ED), sheen]), label: Color(rgba: 0xFFE3A5FF), rolls: PublicColor.white),
        chipLit: litChip(0xFFD373FF), chipDim: .flat(0x34383DFF), chipDimInk: Color(rgba: 0xF5F5F5FF),
        cellWell: .well([.solid(0x070909FF)]),
        stageWindow: Window(frame: .well([.blend(180, [(0x050608FF, 0), (0x101115FF, 0.65), (0x505358FF, 1)])]),
                            inset: 7, frameRadius: 29, screenRadius: 23),
        scoreScreen: totalScreen, scoreInk: Color(rgba: 0x8DFF9EFF), scoreGlow: phosphorGlow,
        starLight: 0xFFBF47FF, starInk: Color(rgba: 0xFFE4A5FF)
    )

    private static let crtBroadcast = ShareCardTheme(
        skin: .crtBroadcast,
        panel: Inks(0xCAFFBFFF, 0x8FCA92FF, 0xFFBB55FF), well: Inks(0xCAFFBFFF, 0x8FCA92FF, 0xFFBB55FF),
        phosphor: Color(rgba: 0xA2FF91FF), lamp: 0xFF922BFF, vent: 0x0C0D0EFF, strip: 0xFFAB3DFF,
        rim: ShareCardMaterial(paints: [.blend(154, [(0x66716AFF, 0), (0x26332EFF, 0.16), (0x131B15FF, 0.83), (0x444E45FF, 1)])]),
        body: .slab([.blend(160, [(0x36423BFF, 0), (0x19231FFF, 0.47), (0x26332DFF, 1)])]), bodyInset: 3,
        slab: .slab([.blend(180, [(0x27342FFF, 0), (0x192620FF, 1)])]),
        discSlab: .slab([.blend(145, [(0x21392FFF, 0), (0x142218FF, 1)])]),
        recess: tube, ledger: tube,
        statScreen: statScreen(0x164825FF), rule: 0xFFFFFF1E, statGlow: amberGlow, targetPlate: 0x52E77914,
        agentWindow: Window(frame: .well([.blend(180, [(0x010603FF, 0), (0x101C18FF, 0.72), (0x58635AFF, 1)])]),
                            inset: 15, frameRadius: 50, screenRadius: 44),
        agentGlow: .radial(.init(center: UnitPoint(x: 0.65, y: 0.4), extent: .fraction(0.77, 0.75), stops: ShareCardPaint.oklab([
            (0x4EB663FF, 0), (0x0B4826FF, 0.48), (0x031609FF, 0.9),
        ]))),
        ring: Color(rgba: 0x8FFFACFF),
        windowGlass: ShareCardMaterial(paints: [.scanlines, windowSheen], shadows: [
            .inset(0, 0, 64, 0, 0x000000DE), .inset(0, 0, 12, 0, 0x6BFF7D77),
        ]),
        grade: GradeTile(rim: ShareCardMaterial(paints: [.blend(180, [(0x74FE89FF, 0), (0x105131FF, 1)])], shadows: tileEdge),
                         face: .glass([.solid(0x002910FF), sheen]), label: Color(rgba: 0xA2FF91FF), rolls: PublicColor.white),
        chipLit: litChip(0xFFD373FF), chipDim: .flat(0x34383DFF), chipDimInk: Color(rgba: 0xCAFFBFFF),
        cellWell: .well([.solid(0x070909FF)]),
        stageWindow: Window(frame: .well([.blend(180, [(0x020805FF, 0), (0x263A2CFF, 0.78), (0x526154FF, 1)])]),
                            inset: 14, frameRadius: 46, screenRadius: 40),
        scoreScreen: totalScreen, scoreInk: Color(rgba: 0xA2FF91FF), scoreGlow: phosphorGlow,
        starLight: 0x70FF71FF, starInk: Color(rgba: 0x98FF82FF)
    )

    private static let interKnotPress = ShareCardTheme(
        skin: .interKnotPress,
        panel: Inks(0x151412FF, 0x413D35FF, 0x1434B8FF), well: Inks(0x151412FF, 0x413D35FF, 0x1434B8FF),
        phosphor: Color(rgba: 0x153BCCFF), lamp: vermilion, vent: black, strip: black,
        rim: ShareCardMaterial(paints: laid), body: ShareCardMaterial(), bodyInset: 0,
        slab: ShareCardMaterial(paints: [.solid(stock)], shadows: ruled),
        discSlab: ShareCardMaterial(paints: [.solid(stock)], shadows: ruled),
        recess: printed, ledger: .flat(0xFAF3E3FF),
        statScreen: printed, rule: 0x15141250, statGlow: nil, targetPlate: lime,
        agentWindow: Window(frame: .flat(black), inset: 7, frameRadius: 0, screenRadius: 0),
        agentGlow: .linear(112, [(0x1534C3FF, 0), (0x1534C3FF, 0.47), (0xFA4826FF, 0.47), (0xEF311CFF, 1)]),
        ring: .clear, windowGlass: ShareCardMaterial(),
        grade: GradeTile(rim: .flat(lime), face: .flat(lime), label: Color(rgba: black), rolls: Color(rgba: black)),
        chipLit: .flat(lime), chipDim: .flat(0xD7CBB8FF), chipDimInk: Color(rgba: 0x151412FF),
        cellWell: .flat(black),
        stageWindow: Window(frame: ShareCardMaterial.well([.solid(black)]), inset: 7, frameRadius: 0, screenRadius: 0),
        scoreScreen: ShareCardMaterial(paints: [.solid(lime)], shadows: ruled), scoreInk: Color(rgba: black), scoreGlow: nil,
        starLight: lime, starInk: Color(rgba: 0x121212FF)
    )

    private static let titanium = ShareCardTheme(
        skin: .titanium,
        panel: Inks(0x13191EFF, 0x303841FF, black), well: Inks(0xF5F5F5FF, 0xC2C6CCFF, 0xA0E8FFFF),
        phosphor: Color(rgba: 0x8DFF9EFF), lamp: 0x1FDC4AFF, vent: 0x343E49FF, strip: 0x39D353FF,
        rim: ShareCardMaterial(paints: [foilPaint]), body: .slab(brushed), bodyInset: 5,
        slab: .slab(brushed), discSlab: .slab(brushed),
        recess: .well([steelWell]), ledger: .well([steelWell]),
        statScreen: statScreen(0x122135FF), rule: 0xFFFFFF1E, statGlow: amberGlow, targetPlate: 0x52E77914,
        agentWindow: Window(frame: .well([foilPaint]), inset: 7, frameRadius: 32, screenRadius: 26),
        agentGlow: .radial(.init(center: UnitPoint(x: 0.62, y: 0.43), extent: .fraction(0.8, 0.85), stops: ShareCardPaint.oklab([
            (0x6F9FC2FF, 0), (0x192A44FF, 0.55), (0x030811FF, 0.9),
        ]))),
        ring: Color(rgba: 0xB9F8FFFF), windowGlass: pictureGlass,
        grade: GradeTile(rim: ShareCardMaterial(paints: [foilPaint], shadows: tileEdge),
                         face: .glass([.solid(0x101A26FF), sheen]), label: Color(rgba: 0xC4E7FFFF), rolls: PublicColor.white),
        chipLit: litChip(0xA7E7FFFF), chipDim: .flat(0x34383DFF), chipDimInk: Color(rgba: 0xF5F5F5FF),
        cellWell: .well([.solid(0x070909FF)]),
        stageWindow: Window(frame: .well([foilPaint]), inset: 7, frameRadius: 29, screenRadius: 23),
        scoreScreen: totalScreen, scoreInk: Color(rgba: 0x8DFF9EFF), scoreGlow: phosphorGlow,
        starLight: 0xFFBF47FF, starInk: Color(rgba: 0xFFE4A5FF)
    )

    private static let slabPaint = ShareCardPaint.blend(180, [(0x2C2E32FF, 0), (0x232528FF, 0.46), (0x1C1D20FF, 1)])
    private static let wellPaint = ShareCardPaint.blend(180, [(0x0B0C0EFF, 0), (0x101113FF, 1)])
    private static let steelWell = ShareCardPaint.blend(180, [(0x03060BFF, 0), (0x10151CFF, 1)])
    private static let tube = ShareCardMaterial.well([.linear(180, [(0x06120BFF, 0), (0x102318FF, 1)]), .scanlines])
    private static let amberGlow = ShareCardGlow(color: Color(rgba: 0xFFBB353D), blur: 11)
    private static let phosphorGlow = ShareCardGlow(color: Color(rgba: 0x5EFF8F55), blur: 18)

    private static func litChip(_ rgba: UInt32) -> ShareCardMaterial {
        ShareCardMaterial(paints: [.solid(rgba)], shadows: [.outer(0, 0, 8, 0, 0xFFCB4450)])
    }
}
