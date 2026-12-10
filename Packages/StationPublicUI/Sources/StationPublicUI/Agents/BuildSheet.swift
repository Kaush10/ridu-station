import StationCore
import StationDesignKit
import SwiftUI

struct BuildSheet: View {
    let agent: AgentID
    @State var tab: BuildTab
    @State private var picked: DiscSlot?
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let board = BuildBoard(station.inputs, agent: agent) {
            let isReadingBuild = station.inputs.agentReads.readingAgents.contains(agent)
            let buildError = station.inputs.agentReads.agentBuildErrors[agent]
            StationDrawer(.heroPeek, prefersFull: tab != .overview) {
                if tab == .overview {
                    BuildHero(board: board,
                              onHistory: board.build != nil ? { navigation.present(.buildHistory(agent), on: .agents) } : nil,
                              onShare: board.build != nil ? { navigation.present(.shareBuild(agent), on: .agents) } : nil)
                        .stationHero()
                    BuildEngineRow(engine: board.engine, hasBuild: board.build != nil, isReading: isReadingBuild)
                } else {
                    StationDrawerHeader(board.agent.name)
                }
                if let buildError, board.build == nil {
                    BuildReadErrorCard(
                        error: buildError,
                        isReading: isReadingBuild,
                        retry: { Task { await station.readBuild(of: agent, force: true) } },
                        present: { navigation.present($0, on: .agents) }
                    )
                }
                Picker("Section", selection: $tab) {
                    Text("Overview").tag(BuildTab.overview)
                    Text("Discs").tag(BuildTab.discs)
                    Text("Stats").tag(BuildTab.stats)
                    Text("Kit").tag(BuildTab.kit)
                }
                .pickerStyle(.segmented)
                .padding(.top, tab == .overview ? 6 : 0)
                switch tab {
                case .overview: BuildOverview(board: board, region: station.inputs.region)
                case .discs: BuildDiscs(board: board, picked: $picked)
                case .stats: BuildStats(board: board, isReading: isReadingBuild)
                case .kit: AgentKitDetails(name: station.inputs.catalog.agent(agent)?.fullName ?? board.agent.name)
                }
            }
            .animation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion), value: tab)
            .sensoryFeedback(PublicHaptics.segment, trigger: tab)
            .task(id: agent) {
                await station.readBuild(of: agent)
            }
        }
    }
}

struct BuildHero: View {
    let board: BuildBoard
    var onHistory: (() -> Void)? = nil
    var onShare: (() -> Void)? = nil

    var body: some View {
        let agent = board.agent
        VStack(spacing: 12) {
            AgentsPortrait(name: agent.name, art: agent.art, attribute: agent.attribute, radius: PublicRadius.heroArt,
                           depth: .hero, focus: UnitPoint(x: 0.6, y: 0.2), monogram: 120)
                .frame(height: 282)
                .overlay(alignment: .topLeading) {
                    if let rarity = agent.rarity { BuildRankBadge(rarity: rarity).padding(14) }
                }
                .overlay(alignment: .topTrailing) {
                    if onHistory != nil || onShare != nil {
                        StationHeroAction {
                            if let onHistory {
                                Button(action: onHistory) {
                                    Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                                        .fixedPublicFont(.symbol(15, .semibold))
                                        .foregroundStyle(PublicColor.text)
                                        .frame(width: 36, height: 34)
                                        .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Build history")
                            }
                            if let onShare {
                                Button(action: onShare) {
                                    Image(systemName: "square.and.arrow.up")
                                        .fixedPublicFont(.symbol(15, .semibold))
                                        .foregroundStyle(PublicColor.text)
                                        .frame(width: 36, height: 34)
                                        .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Share")
                            }
                        }
                        .padding(10)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 5) {
                        StationDisplayHeading(agent.name)
                        if board.attributeName != nil || agent.specialty != nil {
                            HStack(spacing: 10) {
                                if let name = board.attributeName {
                                    HStack(spacing: 4) {
                                        AgentsAttributeMark(attribute: agent.attribute, sub: agent.subAttribute, size: 12)
                                        Text(name)
                                    }
                                }
                                if let specialty = agent.specialty {
                                    Text(specialty.rawValue)
                                }
                            }
                            .stationDisplayStamp()
                        }
                    }
                    .padding(14)
                }
            HStack(spacing: 8) {
                BuildWell("Level") {
                    if agent.level > 0 {
                        PublicFigure("\(agent.level)", unit: "/60", style: BuildStyle.wellFigure, unitStyle: PublicType.unit)
                    } else {
                        PublicFigure("–", style: BuildStyle.wellFigure)
                    }
                }
                BuildWell("Mindscape · M\(agent.mindscape)") {
                    BuildCells(lit: agent.mindscape, of: 6, height: 16)
                }
                let core = board.build?.skills[.core]
                BuildWell("Core skill · \(BuildFormat.core(core))") {
                    BuildCells(lit: max(0, (core ?? 1) - 1), of: 6, height: 16)
                }
            }
        }
        .padding(14)
        .publicSurface(BuildStyle.heroSlab)
    }
}

struct BuildRankBadge: View {
    let rarity: Rarity

    var body: some View {
        let color = rarity == .s ? PublicColor.rankS : PublicColor.rankA
        Text(rarity.rawValue)
            .publicText(PublicTextStyle(24, .black, expanded: true, italic: true, color: PublicColor.onLit, maxScale: 1))
            .frame(width: 40, height: 40)
            .background(color, in: .rect(cornerRadius: 10))
            .publicCastShadow(color.opacity(0.5), radius: 8, shape: .continuous(10))
            .accessibilityLabel("\(rarity.rawValue)-rank")
    }
}

struct BuildWell<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).publicText(BuildStyle.wellLabel).lineLimit(1).minimumScaleFactor(0.8)
            content
        }
        .padding(EdgeInsets(top: 9, leading: 11, bottom: 10, trailing: 11))
        .frame(maxWidth: .infinity, minHeight: 46, alignment: .topLeading)
        .publicSurface(.well(radius: 14))
        .accessibilityElement(children: .combine)
    }
}

struct BuildCells: View {
    let lit: Int
    let of: Int
    var height: CGFloat = 8
    var color = PublicColor.lampGreen
    var unlit = BuildStyle.skillUnlit
    @Environment(\.stationSheetSurface) private var sheetSurface

    var body: some View {
        let off = sheetSurface == .glass ? PublicColor.glassCellUnlit : unlit
        HStack(spacing: 4) {
            ForEach(0..<max(of, 0), id: \.self) { index in
                Rectangle().fill(index < lit ? color : off).frame(maxWidth: .infinity)
            }
        }
        .frame(height: height)
        .accessibilityLabel("\(lit) of \(of)")
    }
}

struct BuildEngineRow: View {
    let engine: BuildBoard.Engine?
    let hasBuild: Bool
    var isReading = false

    var body: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottom) {
                if let engine {
                    AgentsPortrait(name: engine.name, art: engine.art, radius: 29, depth: .strip)
                    if let rarity = AgentsStyle.rarity(engine.rarity) { RarityLine(rarity) }
                } else {
                    Image(systemName: "plus").publicText(PublicTextStyle(20, .regular, color: PublicColor.faint, maxScale: 1))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(width: 58, height: 58)
            .publicSurface(.well(radius: 29))
            .clipShape(Circle())
            VStack(alignment: .leading, spacing: 5) {
                if let engine {
                    Text(engine.name).publicText(AgentsStyle.rowTitle).lineLimit(1)
                    Text("Lv \(engine.level) · Refinement \(engine.refinement)").publicText(AgentsStyle.rowDetail)
                    BuildCells(lit: engine.refinement, of: 5).frame(width: 72)
                } else {
                    Text("No W-Engine").publicText(AgentsStyle.rowTitle, color: PublicColor.detail)
                    Text(isReading ? "Reading build…" : hasBuild ? "Equip one in game, then refresh" : "Not read yet")
                        .publicText(AgentsStyle.rowDetail)
                }
            }
            Spacer(minLength: 0)
            if engine?.isSignature == true {
                Text("Signature").publicText(BuildStyle.tag)
            }
        }
        .padding(EdgeInsets(top: 9, leading: 9, bottom: 9, trailing: 14))
        .publicSurface(AgentsStyle.card)
        .accessibilityElement(children: .combine)
    }
}

struct BuildReadErrorCard: View {
    let error: HoYoLABError
    let isReading: Bool
    let retry: () -> Void
    let present: (PublicSheetRoute) -> Void

    var body: some View {
        let copy = AgentsFormat.buildsError(error, singleAgent: true)
        VStack(alignment: .leading, spacing: 6) {
            Text(copy.title).publicText(BuildStyle.title)
            Text(copy.detail)
                .publicText(BuildStyle.body)
                .fixedSize(horizontal: false, vertical: true)
            Button(copy.actionTitle) {
                switch copy.action {
                case .retry: retry()
                case .signIn: present(.accountPage(.signIn))
                case .verify, .openHoYoLAB: present(.accountPage(.verify))
                }
            }
            .buttonStyle(.publicKey(.metal, compact: true))
            .disabled(copy.action == .retry && isReading)
            .padding(.top, 4)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(BuildStyle.card)
    }
}

enum BuildStyle {
    static let heroSlab = PublicSurface.slab(shape: .continuous(PublicRadius.heroSlab))
    static let wellLabel = PublicTextStyle(13, .medium, color: PublicColor.muted, maxScale: 1.3)
    static let wellFigure = PublicTextStyle(28, .bold, expanded: true, tabular: true, maxScale: 1.2)
    static let tag = PublicTextStyle(12, .semibold, color: PublicColor.detail)

    static let tier = PublicTextStyle(44, .heavy, tracking: -0.01, italic: true, maxScale: 1.1)
    static let label = PublicTextStyle(13, color: PublicColor.muted)
    static let labelStrong = PublicTextStyle(13, .medium, color: PublicColor.muted)
    static let precision = PublicTextStyle(17, .semibold, tabular: true, maxScale: 1.3)
    static let delta = PublicTextStyle(17, .bold, expanded: true, tabular: true, maxScale: 1.3)
    static let ceiling = PublicTextStyle(15, .semibold, maxScale: 1.3)
    static let ceilingFigure = PublicTextStyle(15, .bold, expanded: true, tabular: true, maxScale: 1.3)
    static let body = PublicTextStyle(13, color: PublicColor.detail)
    static let title = PublicTextStyle(16, .semibold)
    static let rowTitle = PublicTextStyle(15, .semibold)
    static let headroom = PublicTextStyle(22, .bold, expanded: true, tabular: true, color: PublicColor.up, maxScale: 1.2)
    static let small = PublicTextStyle(12, color: PublicColor.muted)
    static let coreStatName = PublicTextStyle(13, .semibold, color: AgentsStyle.gold, maxScale: 1.3)
    static let discTier = PublicTextStyle(13, .heavy, italic: true, maxScale: 1.3)
    static let dockFigure = PublicTextStyle(15, .bold, expanded: true, tabular: true, maxScale: 1.3)
    static let breakpointFigure = PublicTextStyle(17, .bold, expanded: true, tabular: true, maxScale: 1.3)
    static let sectionTitle = PublicTextStyle(21, .bold, tracking: -0.015)
    static let slotValue = PublicTextStyle(22, .bold, expanded: true, tabular: true, maxScale: 1.2)
    static let slotName = PublicTextStyle(13, color: PublicColor.muted, maxScale: 1.3)
    static let lineValue = PublicTextStyle(15, .bold, expanded: true, tabular: true, maxScale: 1.3)
    static let statName = PublicTextStyle(13, color: PublicColor.detail, maxScale: 1.3)
    static let statValue = PublicTextStyle(22, .bold, expanded: true, tabular: true, maxScale: 1.2)
    static let empty = PublicTextStyle(15, .semibold, color: PublicColor.muted)

    static let card = PublicSurface.slab(shape: .continuous(22))
    static let lifted = PublicSurface.metalKey(shape: .rounded(14))
    static let hairline = Color(rgba: 0xFFFFFF12)
    static let barGround = PublicColor.lampOff
    static let skillUnlit = Color(hex: 0x23262B)
    static let meterUnlit = Color(hex: 0x2A2E34)
    static let short = [Color(hex: 0xC98A00), PublicColor.amber]
    static let reached = [Color(hex: 0x26A641), PublicColor.up]
}

struct BuildSectionHeader: View {
    let title: String
    var trailing: String?
    var trailingColor: Color?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).publicText(BuildStyle.sectionTitle).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let trailing { Text(trailing).publicText(BuildStyle.label, color: trailingColor) }
        }
        .padding(.horizontal, 2)
        .padding(.top, 12)
    }
}
