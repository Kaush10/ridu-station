import SwiftUI

public extension LipTone {
    var accessibilityLabel: String {
        switch self {
        case .green: "All clear"
        case .amber: "Needs attention soon"
        case .cobalt: "Battery full"
        case .crimson: "Needs attention now"
        case .unlit: "Idle"
        }
    }

    var spillColor: Color? {
        switch self {
        case .green: PublicColor.spillGreen
        case .amber: PublicColor.spillAmber
        case .cobalt: PublicColor.spillCobalt
        case .crimson: PublicColor.spillCrimson
        case .unlit: nil
        }
    }

    var lamp: PublicSurface {
        lamp(for: .rest, reduceMotion: false)
    }

    func lamp(for state: LipLamp.State, reduceMotion: Bool) -> PublicSurface {
        let bezel = PublicShadow.outer(0, 0, 0, 2, 0x0D0E10FF)
        let activeState: LipLamp.State = reduceMotion && state == .glint ? .open : state
        func lit(_ edge: UInt32, _ core: UInt32, _ glowColor: UInt32) -> PublicSurface {
            let glowRadius: CGFloat
            let glowAlpha: UInt32
            let paintEdge: UInt32
            let paintCore: UInt32
            switch activeState {
            case .rest:
                glowRadius = reduceMotion ? 0 : 10
                glowAlpha = 0x8C
                paintEdge = edge
                paintCore = core
            case .open:
                glowRadius = reduceMotion ? 0 : 14
                glowAlpha = 0xA6
                paintEdge = edge
                paintCore = core
            case .armed:
                glowRadius = reduceMotion ? 0 : 16
                glowAlpha = 0xB3
                paintEdge = core
                paintCore = 0xFFF2CC
            case .glint:
                glowRadius = 22
                glowAlpha = 0xCC
                paintEdge = core
                paintCore = 0xFFFFFF
            }
            var shadows = [bezel]
            if glowRadius > 0 {
                shadows.append(.outer(0, 0, glowRadius, 0, glowColor << 8 | glowAlpha))
            }
            return PublicSurface(shape: .rounded(2),
                                 paints: [.horizontal([(paintEdge << 8 | 0xFF, 0), (paintCore << 8 | 0xFF, 0.5), (paintEdge << 8 | 0xFF, 1)])],
                                 shadows: shadows)
        }
        switch self {
        case .green: return lit(0x26A641, 0x39D353, 0x39D353)
        case .amber: return lit(0xC98A0C, 0xFFB400, 0xFFB400)
        case .cobalt: return lit(0x2A45D6, 0x5B82FF, 0x5B82FF)
        case .crimson: return lit(0xC21A2E, 0xFF5466, 0xFF5466)
        case .unlit:
            switch activeState {
            case .rest:
                return PublicSurface(shape: .rounded(2), paints: [.vertical([(0x26282CFF, 0), (0x3A3D42FF, 0.55), (0x4A4D53FF, 1)])],
                                     shadows: [.inset(0, 1, 1, 0, 0x000000B3), bezel, .outer(0, 1, 0, 0, 0xFFFFFF1A)])
            case .open:
                return PublicSurface(shape: .rounded(2),
                                     paints: [.horizontal([(0xFFFFFF7A, 0), (0xFFFFFF99, 0.5), (0xFFFFFF7A, 1)])],
                                     shadows: reduceMotion ? [bezel] : [bezel, .outer(0, 0, 10, 0, 0xFFFFFF40)])
            case .armed:
                return PublicSurface(shape: .rounded(2),
                                     paints: [.horizontal([(0xFFFFFFCC, 0), (0xFFFFFFFF, 0.5), (0xFFFFFFCC, 1)])],
                                     shadows: reduceMotion ? [bezel] : [bezel, .outer(0, 0, 14, 0, 0xFFFFFF73)])
            case .glint:
                return PublicSurface(shape: .rounded(2),
                                     paints: [.horizontal([(0xFFFFFFE6, 0), (0xFFFFFFFF, 0.5), (0xFFFFFFE6, 1)])],
                                     shadows: [bezel, .outer(0, 0, 18, 0, 0xFFFFFF99)])
            }
        }
    }
}

public struct LipLamp: View {
    nonisolated public enum State: Hashable, Sendable {
        case rest, open, armed, glint
    }

    public static let slot = CGSize(width: 120, height: 20)
    public static let lamp = CGSize(width: 100, height: 4)

    private let tone: LipTone
    private let state: State
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(tone: LipTone) {
        self.tone = tone
        self.state = .rest
    }

    public init(tone: LipTone, state: State) {
        self.tone = tone
        self.state = state
    }

    public var body: some View {
        tone.lamp(for: state, reduceMotion: reduceMotion).sized(Self.lamp)
            .id(LipLampIdentity(tone: tone, state: state))
            .transition(.opacity.animation(state == .glint ? PublicMotion.light : PublicMotion.lipGlintFade))
            .frame(width: Self.slot.width, height: Self.slot.height)
            .accessibilityElement()
            .accessibilityLabel(tone.accessibilityLabel)
    }
}

private struct LipLampIdentity: Hashable {
    let tone: LipTone
    let state: LipLamp.State
}

nonisolated public struct PublicBulb: Hashable, Sendable {
    public var name: String
    public var lit: Bool

    public init(_ name: String, lit: Bool) {
        self.name = name
        self.lit = lit
    }
}

public struct PublicBulbs: View {
    private let bulbs: [PublicBulb]

    public init(_ bulbs: [PublicBulb]) {
        self.bulbs = bulbs
    }

    public var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(bulbs.enumerated()), id: \.offset) { index, bulb in
                if index > 0 {
                    RoundedRectangle(cornerRadius: PublicRadius.tick)
                        .fill(bulbs[index - 1].lit && bulb.lit ? PublicColor.lampGreenDim : PublicColor.unlit)
                        .frame(height: 2)
                        .frame(minWidth: 4)
                }
                HStack(spacing: 5) {
                    PublicBulbLamp(lit: bulb.lit)
                    Text(bulb.name)
                        .publicText(PublicType.bulbName, color: bulb.lit ? PublicColor.detail : PublicColor.faint)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(bulbs.count { $0.lit }) of \(bulbs.count) dailies done")
        .accessibilityValue(bulbs.map { "\($0.name): \($0.lit ? "done" : "not done")" }.joined(separator: ", "))
    }
}

public struct PublicBulbLamp: View {
    private let lit: Bool

    public init(lit: Bool) {
        self.lit = lit
    }

    private static let litSurface = PublicSurface(
        shape: .capsule, paints: [.solid(PublicColor.lampGreen)],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFF80), .outer(0, 0, 0, 2, 0x0B0C0EFF), .outer(0, 0, 8, 0, 0x39D3538C)]
    )
    private static let unlitSurface = PublicSurface(
        shape: .capsule, paints: [.solid(PublicColor.unlit)],
        shadows: [.outer(0, 0, 0, 2, 0x0B0C0EFF)]
    )

    public var body: some View {
        (lit ? Self.litSurface : Self.unlitSurface)
            .sized(CGSize(width: 10, height: 10))
            .animation(PublicMotion.light, value: lit)
    }
}

nonisolated public enum ActivityLampState: Hashable, Sendable {
    case done
    case coreDone
    case off
}

public struct ActivityLamp: View {
    private let state: ActivityLampState
    private let size: CGFloat

    public init(_ state: ActivityLampState, size: CGFloat = 16) {
        self.state = state
        self.size = size
    }

    public var body: some View {
        let safeSize = size.isFinite ? max(0, size) : 0
        let color: Color = switch state {
        case .done: PublicColor.lampGreen
        case .coreDone: PublicColor.lampGreenDim
        case .off: PublicColor.lampOff
        }
        PublicSurface(shape: .rounded(min(6, safeSize * 0.3)), paints: [.solid(color)],
                      shadows: [.inset(0, 1, 0, 0, 0xFFFFFF59), .inset(0, -7, 8, 0, 0x0000002E)])
            .sized(CGSize(width: safeSize, height: safeSize))
    }
}


nonisolated public struct PublicReadoutPips: Hashable, Sendable {
    public var dailies: [Bool]
    public var weeklies: [Bool]

    public init(dailies: [Bool], weeklies: [Bool]) {
        self.dailies = dailies
        self.weeklies = weeklies
    }

    var summary: String {
        "\(dailies.count { $0 }) of \(dailies.count) dailies, \(weeklies.count { $0 }) of \(weeklies.count) weeklies"
    }
}

nonisolated public struct PublicHeadEventsStatus: Equatable, Sendable {
    public let toClaim: Int
    public let claimed: Int
    public let versionTag: String?
    public let accessibilitySummary: String

    public init(toClaim: Int, claimed: Int, versionTag: String?, accessibilitySummary: String) {
        self.toClaim = max(0, toClaim)
        self.claimed = max(0, claimed)
        self.versionTag = versionTag
        self.accessibilitySummary = accessibilitySummary
    }

    public var label: String {
        toClaim > 0 ? "CLAIM \(toClaim)" : "ALL IN"
    }

    public var totalCells: Int {
        let safeToClaim = max(0, toClaim)
        let safeClaimed = max(0, claimed)
        let (sum, overflow) = safeToClaim.addingReportingOverflow(safeClaimed)
        return min(8, overflow ? Int.max : sum)
    }

    public var litCells: Int {
        let safeToClaim = max(0, toClaim)
        let safeClaimed = max(0, claimed)
        let (sum, overflow) = safeToClaim.addingReportingOverflow(safeClaimed)
        if !overflow {
            guard sum > 0 else { return 0 }
            if sum <= 8 { return safeClaimed }
            let scaled = (Double(safeClaimed) / Double(sum) * 8).rounded()
            return scaled.isFinite ? max(0, min(8, Int(scaled))) : 0
        }
        let denominator = Double(safeToClaim) + Double(safeClaimed)
        guard denominator.isFinite, denominator > 0 else { return 0 }
        let scaled = (Double(safeClaimed) / denominator * 8).rounded()
        return scaled.isFinite ? max(0, min(8, Int(scaled))) : 0
    }
}

nonisolated public struct PublicHeadEndgameStatus: Equatable, Sendable {
    public enum Mode: Equatable, Sendable {
        case assault(bossStars: [Int])
        case shiyu(cleared: Int, total: Int, rating: String?)

        public var label: String {
            switch self {
            case .assault: "ASSAULT"
            case .shiyu: "SHIYU"
            }
        }
    }

    public let mode: Mode
    public let timer: String?
    public let isUrgent: Bool
    public let accessibilitySummary: String

    public init(mode: Mode, timer: String?, isUrgent: Bool, accessibilitySummary: String) {
        self.mode = mode
        self.timer = timer
        self.isUrgent = isUrgent
        self.accessibilitySummary = accessibilitySummary
    }
}

nonisolated public struct PublicHeadAgentsStatus: Equatable, Sendable {
    public enum Tier: Int, Hashable, Sendable {
        case high = 2
        case mid = 1
        case low = 0
    }

    public let count: Int
    public let tiers: [Tier]
    public let averageGrade: String?
    public let accessibilitySummary: String

    public init(count: Int, tiers: [Tier], averageGrade: String?, accessibilitySummary: String) {
        self.count = max(0, count)
        self.tiers = tiers
        self.averageGrade = averageGrade
        self.accessibilitySummary = accessibilitySummary
    }
}

nonisolated public enum PublicHeadReadout: Equatable, Sendable {
    case battery(PublicHeadBatteryStatus)
    case events(PublicHeadEventsStatus)
    case endgame(PublicHeadEndgameStatus)
    case agents(PublicHeadAgentsStatus)
    case readingAgents
    case today(PublicHeadTodayStatus)

    var lip: LipTone? {
        switch self {
        case .battery(let status): status.lip
        case .today(let status): status.lip
        case .events, .endgame, .agents, .readingAgents: nil
        }
    }

    var accessibilityValue: String {
        switch self {
        case .battery(let status): status.accessibilityValue
        case .events(let status): status.accessibilitySummary
        case .endgame(let status): status.accessibilitySummary
        case .agents(let status): status.accessibilitySummary
        case .readingAgents: "Reading agents"
        case .today(let status): status.accessibilityValue
        }
    }
}

struct PublicLCD: View {
    let text: String
    var pips: PublicReadoutPips?
    var readoutStatus: PublicHeadReadout?

    var body: some View {
        Group {
            switch readoutStatus {
            case .battery(let status):
                battery(status)
            case .events(let status):
                events(status)
            case .endgame(let status):
                endgame(status)
            case .agents(let status):
                agents(status)
            case .readingAgents:
                HStack(spacing: 2) {
                    Text(text).fixedPublicFont(.lcd(12, .bold)).tracking(0.48)
                        .foregroundStyle(PublicColor.lcdInk).publicGlow(PublicColor.lcdGlow, radius: 3)
                    Spacer(minLength: 4)
                    ForEach(0..<6, id: \.self) { cell in
                        PublicColor.lcdInk.opacity(cell < 3 ? 1 : 0.2).frame(width: 6, height: 10)
                    }
                }
                .padding(.horizontal, 2)
            case .today(let status):
                PublicHeadTodayReadout(status: status)
                    .padding(.horizontal, -10)
            case nil:
                HStack(spacing: 12) {
                    Text(text)
                        .fixedPublicFont(.lcd(12, .medium))
                        .tracking(1.2)
                        .foregroundStyle(PublicColor.lcdInk)
                        .publicGlow(PublicColor.lcdGlow, radius: 3)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .contentTransition(.numericText())
                    if let pips {
                        PublicReadoutPipsCanvas(pips: pips).equatable()
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
        .frame(height: PublicMetric.lcdHeight)
        .background {
            PublicSurface.lcdReadout.equatable()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(readoutStatus?.accessibilityValue ?? text.lowercased())
        .accessibilityValue(readoutStatus == nil ? pips?.summary ?? "" : "")
    }

    private func battery(_ status: PublicHeadBatteryStatus) -> some View {
        let ink = status.reading?.state.palette.ink ?? PublicColor.muted
        return HStack(spacing: 7) {
            BatteryChamberGlyph(status.reading?.state, size: 16)
            if let quantity = status.quantity {
                Text(quantity)
                    .fixedPublicFont(.lcd(12, .bold))
                    .tracking(0.5)
                    .publicGlow(ink.opacity(0.5), radius: 3)
                    .contentTransition(.numericText())
                    .fixedSize()
            }
            BatteryChamberStrip(reading: status.reading)
                .frame(width: 34)
            Text(status.detail)
                .fixedPublicFont(.lcd(12, .medium))
                .tracking(1.2)
                .publicGlow(ink.opacity(0.5), radius: 3)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText())
                .layoutPriority(1)
        }
        .foregroundStyle(ink)
    }

    private func events(_ status: PublicHeadEventsStatus) -> some View {
        HStack(spacing: 8) {
            PublicLCDPixelGlyph(.ticket)
            Text(status.label)
                .fixedPublicFont(.lcd(12, .medium))
                .tracking(1.2)
                .foregroundStyle(PublicColor.lcdInk)
                .publicGlow(PublicColor.lcdGlow, radius: 3)
                .lineLimit(1)
                .fixedSize()
            if status.totalCells > 0 {
                PublicEventsTapeCanvas(lit: status.litCells, total: status.totalCells).equatable()
            }
            if let versionTag = status.versionTag {
                Text(versionTag)
                    .fixedPublicFont(.lcd(12, .medium))
                    .tracking(1.2)
                    .foregroundStyle(PublicColor.lcdInk.opacity(0.62))
                    .publicGlow(PublicColor.lcdGlow, radius: 3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
    }

    private func endgame(_ status: PublicHeadEndgameStatus) -> some View {
        HStack(spacing: 8) {
            PublicLCDPixelGlyph(.reticle)
            Text(status.mode.label)
                .fixedPublicFont(.lcd(12, .medium))
                .tracking(1.2)
                .foregroundStyle(PublicColor.lcdInk)
                .publicGlow(PublicColor.lcdGlow, radius: 3)
                .lineLimit(1)
                .fixedSize()
            switch status.mode {
            case .assault(let bossStars):
                PublicEndgameStarRackCanvas(bossStars: bossStars).equatable()
            case .shiyu(let cleared, let total, let rating):
                PublicEndgameShiyuRackCanvas(cleared: cleared, total: total).equatable()
                if let rating {
                    Text(rating)
                        .fixedPublicFont(.lcd(12, .bold))
                        .tracking(0.8)
                        .foregroundStyle(PublicColor.lcdInk)
                        .publicGlow(PublicColor.lcdGlow, radius: 3)
                        .fixedSize()
                }
            }
            if let timer = status.timer {
                Text(timer)
                    .fixedPublicFont(.lcd(12, .medium))
                    .tracking(1.2)
                    .foregroundStyle(status.isUrgent ? PublicColor.lcdAmberInk : PublicColor.lcdInk.opacity(0.62))
                    .publicGlow(status.isUrgent ? PublicColor.lcdAmberGlow : PublicColor.lcdGlow, radius: 3)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }

    private func agents(_ status: PublicHeadAgentsStatus) -> some View {
        HStack(spacing: 8) {
            PublicLCDPixelGlyph(.silhouette)
            Text("\(status.count)")
                .fixedPublicFont(.lcd(12, .medium))
                .tracking(1.0)
                .foregroundStyle(PublicColor.lcdInk)
                .publicGlow(PublicColor.lcdGlow, radius: 3)
                .lineLimit(1)
                .fixedSize()
            if !status.tiers.isEmpty {
                PublicAgentsSpectrumCanvas(tiers: status.tiers).equatable()
            } else {
                Spacer(minLength: 4)
                Text("SHOWCASE ·").fixedPublicFont(.lcd(12, .medium)).tracking(1)
                    .foregroundStyle(PublicColor.lcdInk)
                    .publicGlow(PublicColor.lcdGlow, radius: 3)
            }
            if let averageGrade = status.averageGrade {
                Text("AVG \(averageGrade)")
                    .fixedPublicFont(.lcd(12, .medium))
                    .tracking(1.0)
                    .foregroundStyle(PublicColor.lcdInk)
                    .publicGlow(PublicColor.lcdGlow, radius: 3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .fixedSize()
            }
        }
    }
}

/// How far the widest LCD mark glow reaches.
nonisolated private let lcdMarkBleed: CGFloat = 6

private extension View {
    /// A canvas can't draw outside its own layer, so an LCD mark's layer reaches past its frame on every side to hold
    /// the glow. Start the drawing at `lcdMarkBleed`.
    func lcdMarkFrame(_ size: CGSize) -> some View {
        frame(width: size.width + lcdMarkBleed * 2, height: size.height + lcdMarkBleed * 2)
            .padding(-lcdMarkBleed)
            .accessibilityHidden(true)
    }
}

struct PublicLCDPixelGlyph: View {
    enum Kind { case ticket, reticle, silhouette }

    let kind: Kind

    init(_ kind: Kind) {
        self.kind = kind
    }

    private var size: CGSize {
        switch kind {
        case .ticket: CGSize(width: 11, height: 8)
        case .reticle: CGSize(width: 7, height: 7)
        case .silhouette: CGSize(width: 7, height: 8)
        }
    }

    private var runs: [(x: Int, y: Int, w: Int)] {
        switch kind {
        case .ticket:
            [
                (0, 0, 11),
                (0, 1, 3), (4, 1, 7),
                (0, 2, 11),
                (1, 3, 2), (4, 3, 6),
                (1, 4, 9),
                (0, 5, 3), (4, 5, 7),
                (0, 6, 11),
                (0, 7, 3), (4, 7, 7),
            ]
        case .reticle:
            [
                (2, 0, 3),
                (1, 1, 1), (5, 1, 1),
                (0, 2, 1), (3, 2, 1), (6, 2, 1),
                (0, 3, 1), (2, 3, 3), (6, 3, 1),
                (0, 4, 1), (3, 4, 1), (6, 4, 1),
                (1, 5, 1), (5, 5, 1),
                (2, 6, 3),
            ]
        case .silhouette:
            [
                (2, 0, 3),
                (1, 1, 5),
                (1, 2, 5),
                (2, 3, 3),
                (1, 5, 5),
                (0, 6, 7),
                (0, 7, 7),
            ]
        }
    }

    var body: some View {
        let runs = runs
        Canvas { context, _ in
            context.translateBy(x: lcdMarkBleed, y: lcdMarkBleed)
            var path = Path()
            for run in runs {
                path.addRect(CGRect(x: CGFloat(run.x), y: CGFloat(run.y), width: CGFloat(run.w), height: 1))
            }
            var glow = context
            glow.addFilter(.shadow(color: PublicColor.lcdGlow, radius: 2))
            glow.fill(path, with: .color(PublicColor.lcdInk))
        }
        .lcdMarkFrame(size)
    }
}

struct PublicEventsTapeCanvas: View, Equatable {
    let lit: Int
    let total: Int

    nonisolated private static let cell: CGFloat = 6
    nonisolated private static let gap: CGFloat = 3

    var body: some View {
        let lit = lit, total = total
        let width = CGFloat(total) * Self.cell + CGFloat(max(0, total - 1)) * Self.gap
        Canvas { context, _ in
            context.translateBy(x: lcdMarkBleed, y: lcdMarkBleed)
            for index in 0..<total {
                let rect = CGRect(x: CGFloat(index) * (Self.cell + Self.gap), y: 0, width: Self.cell, height: Self.cell)
                if index < lit {
                    PublicDraw.surface(&context, in: rect, shape: .rounded(1),
                                       paints: [.solid(PublicColor.lcdInk)],
                                       shadows: [.outer(0, 0, 4, 0, 0x50FF7866)])
                } else {
                    PublicDraw.surface(&context, in: rect, shape: .rounded(1),
                                       paints: [],
                                       shadows: [.inset(0, 0, 0, 1, 0x8DFF9E8C)])
                }
            }
        }
        .lcdMarkFrame(CGSize(width: width, height: Self.cell))
    }
}

struct PublicEndgameStarRackCanvas: View, Equatable {
    let bossStars: [Int]

    nonisolated private static let starSize: CGFloat = 7
    nonisolated private static let starGap: CGFloat = 2
    nonisolated private static let groupGap: CGFloat = 7
    nonisolated private static let starsPerBoss = 3

    private static let starPath: Path = {
        let runs: [(x: Int, y: Int, w: Int)] = [
            (3, 0, 1),
            (3, 1, 1),
            (0, 2, 7),
            (1, 3, 5),
            (2, 4, 3),
            (1, 5, 2), (4, 5, 2),
            (0, 6, 2), (5, 6, 2),
        ]
        var path = Path()
        for run in runs {
            path.addRect(CGRect(x: CGFloat(run.x), y: CGFloat(run.y), width: CGFloat(run.w), height: 1))
        }
        return path
    }()

    var body: some View {
        let groups = bossStars.isEmpty ? [0, 0, 0] : Array(bossStars.prefix(3))
        let groupWidth = CGFloat(Self.starsPerBoss) * Self.starSize + CGFloat(Self.starsPerBoss - 1) * Self.starGap
        let width = CGFloat(groups.count) * groupWidth + CGFloat(max(0, groups.count - 1)) * Self.groupGap
        Canvas { context, _ in
            context.translateBy(x: lcdMarkBleed, y: lcdMarkBleed)
            var lit = Path()
            var dim = Path()
            for (groupIndex, stars) in groups.enumerated() {
                let groupX = CGFloat(groupIndex) * (groupWidth + Self.groupGap)
                for starIndex in 0..<Self.starsPerBoss {
                    let x = groupX + CGFloat(starIndex) * (Self.starSize + Self.starGap)
                    let path = Self.starPath.applying(CGAffineTransform(translationX: x, y: 0))
                    if starIndex < stars {
                        lit.addPath(path)
                    } else {
                        dim.addPath(path)
                    }
                }
            }
            context.fill(dim, with: .color(PublicColor.lcdInk.opacity(0.16)))
            if !lit.isEmpty {
                var glow = context
                glow.addFilter(.shadow(color: PublicColor.lcdGlow, radius: 1.5))
                glow.fill(lit, with: .color(PublicColor.lcdInk))
            }
        }
        .lcdMarkFrame(CGSize(width: width, height: Self.starSize))
    }
}

struct PublicEndgameShiyuRackCanvas: View, Equatable {
    let cleared: Int
    let total: Int

    nonisolated private static let cellWidth: CGFloat = 5
    nonisolated private static let cellHeight: CGFloat = 7
    nonisolated private static let gap: CGFloat = 3

    var body: some View {
        let cleared = cleared, total = max(1, total)
        let width = CGFloat(total) * Self.cellWidth + CGFloat(max(0, total - 1)) * Self.gap
        Canvas { context, _ in
            context.translateBy(x: lcdMarkBleed, y: lcdMarkBleed)
            for index in 0..<total {
                let rect = CGRect(x: CGFloat(index) * (Self.cellWidth + Self.gap), y: 0,
                                  width: Self.cellWidth, height: Self.cellHeight)
                if index < cleared {
                    PublicDraw.surface(&context, in: rect, shape: .rounded(1),
                                       paints: [.solid(PublicColor.lcdInk)],
                                       shadows: [.outer(0, 0, 4, 0, 0x50FF7866)])
                } else {
                    PublicDraw.surface(&context, in: rect, shape: .rounded(1),
                                       paints: [.solid(PublicColor.lcdInk.opacity(0.16))])
                }
            }
        }
        .lcdMarkFrame(CGSize(width: width, height: Self.cellHeight))
    }
}

private struct PublicAgentsSpectrumCanvas: View, Equatable {
    let tiers: [PublicHeadAgentsStatus.Tier]

    nonisolated private static let maxWidth: CGFloat = 112
    nonisolated private static let barHeight: CGFloat = 14
    nonisolated private static let preferredBarWidth: CGFloat = 2
    nonisolated private static let preferredGap: CGFloat = 1.5

    var body: some View {
        let tiers = tiers
        let count = tiers.count
        let naturalWidth = CGFloat(count) * Self.preferredBarWidth + CGFloat(max(0, count - 1)) * Self.preferredGap
        let width = min(Self.maxWidth, naturalWidth)
        Canvas { context, size in
            guard count > 0 else { return }
            let pitch = count > 1
                ? min(Self.preferredBarWidth + Self.preferredGap, (size.width - 1) / CGFloat(count - 1))
                : size.width
            let barWidth = count == 1 ? Self.preferredBarWidth : max(1, min(Self.preferredBarWidth, pitch - 1))
            for (index, tier) in tiers.enumerated() {
                let x = CGFloat(index) * pitch
                context.fill(Path(CGRect(x: x, y: 0, width: barWidth, height: size.height)),
                             with: .color(PublicColor.lcdInk.opacity(0.10)))
                let fillHeight: CGFloat
                let fillOpacity: Double
                switch tier {
                case .high:
                    fillHeight = 14
                    fillOpacity = 1.0
                case .mid:
                    fillHeight = 10
                    fillOpacity = 0.62
                case .low:
                    fillHeight = 5
                    fillOpacity = 0.36
                }
                let rect = CGRect(x: x, y: size.height - fillHeight, width: barWidth, height: fillHeight)
                context.fill(Path(rect), with: .color(PublicColor.lcdInk.opacity(fillOpacity)))
            }
        }
        .frame(width: max(Self.preferredBarWidth, width), height: Self.barHeight)
        .accessibilityHidden(true)
    }
}

private struct PublicReadoutPipsCanvas: View, Equatable {
    let pips: PublicReadoutPips

    nonisolated private static let dot = CGSize(width: 5, height: 5)
    nonisolated private static let dash = CGSize(width: 9, height: 3)
    nonisolated private static let gap: CGFloat = 3
    nonisolated private static let groupGap: CGFloat = 8

    private static func width(_ count: Int, _ size: CGSize) -> CGFloat {
        count > 0 ? CGFloat(count) * size.width + CGFloat(count - 1) * gap : 0
    }

    var body: some View {
        let pips = pips
        let dots = Self.width(pips.dailies.count, Self.dot), dashes = Self.width(pips.weeklies.count, Self.dash)
        let between = dots > 0 && dashes > 0 ? Self.groupGap : 0
        Canvas { context, size in
            func draw(_ lit: [Bool], _ piece: CGSize, from x: CGFloat) {
                for (index, on) in lit.enumerated() {
                    let rect = CGRect(x: x + CGFloat(index) * (piece.width + Self.gap), y: (size.height - piece.height) / 2,
                                      width: piece.width, height: piece.height)
                    PublicDraw.surface(&context, in: rect, shape: .rounded(1),
                                       paints: [.solid(on ? PublicColor.lcdInk : PublicColor.lcdInk.opacity(0.12))],
                                       shadows: on ? [.outer(0, 0, 5, 0, 0x50FF7899)] : [])
                }
            }
            draw(pips.dailies, Self.dot, from: 0)
            draw(pips.weeklies, Self.dash, from: dots + between)
        }
        .frame(width: dots + between + dashes, height: Self.dot.height)
        .accessibilityHidden(true)
    }
}
