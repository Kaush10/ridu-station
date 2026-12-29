import StationCore
import StationDesignKit
import SwiftUI

struct BangbooSheet: View {
    let bangboo: Int
    @State var browse: AgentsBrowse?
    let onPage: (Int) -> Void
    @State private var current: Int?
    @State private var openPartners = false
    @Environment(PublicStation.self) private var station

    var body: some View {
        StationDrawer(.heroPeek, prefersFull: openPartners || AgentDrawerFixture.board == "04.12") {
            let order = browse.flatMap { $0.uid == station.inputs.uid ? $0.bangboos : nil } ?? []
            if let board = BangbooBoard(station.inputs, roster: station.agentsBoard,
                                        bangboo: current ?? bangboo, order: order) {
                OwnedBangbooDrawer(board: board, openPartners: $openPartners) { next in
                    current = next
                    onPage(next)
                }
            } else if station.inputs.readingBangboos {
                AgentReadingRow(label: "Reading Bangboos")
            } else {
                Text("Not in your roster.").publicText(BuildStyle.body).padding(24)
            }
        }
    }
}

private struct OwnedBangbooDrawer: View {
    let board: BangbooBoard
    @Binding var openPartners: Bool
    let onStep: (Int) -> Void
    @State private var kit: CompanionDetail<BangbooCodexEntry> = .loading
    @State private var read = CodexRead()
    @Environment(\.stationDrawerLandedLarge) private var full
    @Environment(\.stationSheetSurface) private var surface
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation

    var body: some View {
        VStack(spacing: full ? 12 : 16) {
            VStack(spacing: 16) {
                hero
                wells
                if !full, let partners = board.leadPartners {
                    Button { openPartners = true } label: {
                        BangbooPartnerRow(partners: partners)
                    }
                    .buttonStyle(AgentsPressStyle())
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .stationHero()
            if full { details }
        }
        .animation(PublicMotion.reducedToFade(PublicMotion.drawerSettle, reduceMotion), value: full)
        .animation(PublicMotion.reducedToFade(PublicMotion.land, reduceMotion), value: board.bangboo.id)
        .sensoryFeedback(PublicHaptics.segment, trigger: board.bangboo.id)
        .onChange(of: full) { _, isFull in
            if !isFull { openPartners = false }
        }
        .sensoryFeedback(PublicHaptics.selection, trigger: openPartners) { _, open in open }
        .readDetail($kit, read: $read, resource: board.bangboo.id, offline: station.inputs.isOffline) {
            await station.loadBangbooKit(named: board.bangboo.name)
        }
    }

    private var hero: some View {
        BangbooScreen(id: board.artID, name: board.bangboo.name, portrait: board.portrait,
                      rarity: board.rarity, faction: board.faction, attribute: board.attribute,
                      pager: board.pager, canPage: board.order.count > 1, page: page)
    }

    private func page(_ step: Int) {
        if let next = board.neighbour(step) { onStep(next) }
    }

    private var wells: some View {
        HStack(spacing: 8) {
            AgentDrawerWell(title: "Level") {
                PublicFigure("\(board.bangboo.level)", unit: "/60", style: AgentSheetStyle.tier(22), unitStyle: BuildStyle.small)
            }
            AgentDrawerWell(title: "Rank", value: "R\(board.bangboo.rank)") {
                BuildCells(lit: board.bangboo.rank, of: 5, height: 10)
            }
            AgentDrawerWell(title: "Squad bonus") {
                if case .loading = kit {
                    PublicLoadingIndicator("Reading squad bonus")
                } else if let bonus = kit.value?.additionalAbility?.condition, let required = bonus.minimumCounts.first,
                   let roster = station.inputs.roster,
                   let owned = bonus.ownedCount(in: roster, catalog: station.inputs.catalog) {
                    HStack(spacing: 4) {
                        if case .faction(let faction) = bonus.match { OfficialIcon(faction: faction, size: 18) }
                        Text("\(owned)/\(required)").publicText(AgentSheetStyle.tier(20))
                    }
                } else {
                    Text("–").publicText(AgentSheetStyle.tier(20))
                }
            }
        }
        .frame(height: 64)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 14) {
            let groups = [board.factionPartners, board.attributePartners].compactMap { $0 }
            if !groups.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("PARTNERS").publicText(PublicType.kicker)
                    ForEach(groups, id: \.basis) { partners in
                        BangbooPartnerRow(partners: partners, hop: { navigation.presentBuild(of: $0, on: .agents) })
                    }
                }
                EndgameHairline()
            }
            switch kit {
            case .ready(let entry, _):
                OwnedBangbooKit(entry: entry, board: board).id(board.bangboo.id)
            case .loading:
                CodexLoadingCard(heading: "FROM THE WIKI", subject: "Bangboo skills")
            case .unavailable:
                CodexStatusRow(subject: "Bangboo skills") { read.retry() }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { PublicMorphSurface(AgentSheetStyle.frontSlab) }
    }
}

private struct BangbooPartnerRow: View {
    let partners: BangbooBoard.Partners
    var hop: ((AgentID) -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: -8) {
                ForEach(partners.agents.prefix(3)) { agent in
                    if let hop {
                        Button { hop(agent.id) } label: { avatar(agent) }
                            .buttonStyle(AgentsPressStyle(haptic: PublicHaptics.selection))
                            .accessibilityLabel("Open \(agent.name)’s build")
                    } else {
                        avatar(agent)
                    }
                }
            }
            .frame(width: 64, alignment: .leading)
            if let hop, let lead = partners.agents.first {
                Button { hop(lead.id) } label: { label }
                    .buttonStyle(AgentsPressStyle(haptic: PublicHaptics.selection))
                    .accessibilityHint("Opens \(lead.name)’s build")
            } else {
                label
            }
        }
        .padding(.horizontal, 2)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }

    private var label: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                Text(partners.owned).publicText(BuildStyle.rowTitle)
                if !partners.names.isEmpty { Text(partners.names).publicText(BuildStyle.small).lineLimit(1) }
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .fixedPublicFont(.text(12, .semibold))
                .foregroundStyle(PublicColor.muted)
        }
        .contentShape(.rect)
    }

    private func avatar(_ agent: AgentsBoard.Agent) -> some View {
        AgentSheetAvatar(agent: agent, size: 30)
            .overlay { Circle().strokeBorder(PublicColor.unlit, lineWidth: 1) }
    }
}

private struct OwnedBangbooKit: View {
    let entry: BangbooCodexEntry
    let board: BangbooBoard
    @Environment(PublicStation.self) private var station

    var body: some View {
        let skills = [
            ("Active skill", entry.activeSkill), ("Additional ability", entry.additionalAbility), ("Chain attack", entry.chainAttack),
        ]
        AgentSheetKicker(text: "Skills · From the wiki")
        ForEach(skills, id: \.0) { kind, skill in
            if let skill {
                OwnedBangbooSkill(row: BangbooSkillBoard(kind: kind, skill: skill), owned: board.bangboo.rank,
                                  requirementCount: requirementCount(skill))
                Rectangle().fill(AgentSheetStyle.hairline).frame(height: 1)
            }
        }
        if let stats = BangbooDepthBoard(entry)?.stats, !stats.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text("BASE STATS · LV 60/60").publicText(PublicType.kicker)
                    Spacer(minLength: 4)
                    Text("Yours · Lv \(board.bangboo.level)").publicText(BuildStyle.small)
                }
                HStack(alignment: .top, spacing: 6) {
                    ForEach(stats, id: \.stat) { stat in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(BuildFormat.short(stat.stat)).publicText(PublicType.kicker)
                            Text(BuildFormat.whole(stat))
                                .publicText(PublicTextStyle(13, .bold, tabular: true, color: PublicColor.onAirPhosphor))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(12)
            .publicSurface(AgentSheetStyle.lcd(14))
        }
    }

    private func requirementCount(_ skill: BangbooSkill) -> Int? {
        guard let roster = station.inputs.roster else { return nil }
        return skill.condition?.ownedCount(in: roster, catalog: station.inputs.catalog)
    }
}

private struct OwnedBangbooSkill: View {
    let row: BangbooSkillBoard
    let owned: Int
    let requirementCount: Int?
    @State private var pickedRank: Int?

    private var rank: Int { pickedRank ?? min(5, max(1, owned)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(row.skill.name).publicText(BuildStyle.title)
                Spacer(minLength: 5)
                Text(row.kind.uppercased()).publicText(PublicType.kicker)
            }
            if let condition = row.skill.condition {
                conditionChip(condition)
            }
            StructuredMechanicVerbatim(mechanic: row.effect(rank: rank))
                .publicRoll(rank)
            if !row.ranks.isEmpty {
                rankControl
            }
            if let levels = row.levels, !row.scales.isEmpty {
                scales(levels)
            }
        }
    }

    private func conditionChip(_ condition: WikiCondition) -> some View {
        let required = condition.minimumCounts.first ?? 1
        return HStack(spacing: 8) {
            if case .faction(let faction) = condition.match {
                OfficialIcon(faction: faction, size: 20)
                Text("\(required)+ \(faction)").publicText(PublicTextStyle(12))
            } else {
                Text(condition.text).publicText(PublicTextStyle(12))
            }
            if let requirementCount {
                let ready = requirementCount >= required
                Text(ready ? "\(requirementCount) ✓" : "\(requirementCount)")
                    .publicText(PublicTextStyle(11, .bold, tabular: true,
                                                color: ready ? PublicColor.a1Green : PublicColor.amber))
                    .fixedSize()
            }
        }
        .padding(EdgeInsets(top: 4, leading: 5, bottom: 4, trailing: 10))
        .frame(minHeight: 28)
        .publicSurface(.drawerPill())
        .accessibilityElement(children: .combine)
    }

    private var rankControl: some View {
        HStack(spacing: 4) {
            ForEach(1...5, id: \.self) { number in
                let selected = rank == number
                Button {
                    pickedRank = number
                } label: {
                    VStack(spacing: 0) {
                        Text("R\(number)")
                            .publicText(PublicTextStyle(9, color: selected ? PublicColor.unlit : PublicColor.faint))
                        Text(row.ranks[number] ?? "–")
                            .publicText(PublicTextStyle(12, selected ? .bold : .regular, tabular: true,
                                                        color: selected ? PublicColor.sidebarGround : PublicColor.detail))
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background {
                        if selected {
                            AgentSheetStyle.satin(7)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(AgentsPressStyle())
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .publicSurface(.instrumentWell(radius: 10))
        .sensoryFeedback(PublicHaptics.segment, trigger: rank)
    }

    private func scales(_ levels: ClosedRange<Int>) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 16) { scaleReadouts(levels) }
                .fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 4) { scaleReadouts(levels) }
        }
    }

    @ViewBuilder
    private func scaleReadouts(_ levels: ClosedRange<Int>) -> some View {
        ForEach(row.scales, id: \.label) { scale in
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(scale.label).publicText(PublicTextStyle(12, color: PublicColor.muted))
                Text(scale.scales ? "\(scale.low) → \(scale.high)" : scale.low)
                    .publicText(PublicTextStyle(12, scale.scales ? .bold : .regular, tabular: true,
                                                color: scale.scales ? PublicColor.a1Green : PublicColor.text))
            }
            .accessibilityElement(children: .combine)
        }
        Text("LV \(levels.lowerBound) → \(levels.upperBound)")
            .publicText(PublicTextStyle(10, tabular: true, color: PublicColor.faint))
    }
}

struct BangbooScreen: View {
    let id: String
    let name: String
    let portrait: URL?
    let rarity: Rarity?
    let faction: String?
    let attribute: Attribute?
    var pager = ""
    var canPage = false
    var page: (Int) -> Void = { _ in }
    @Environment(\.stationSheetSurface) private var surface

    var body: some View {
        GeometryReader { box in
            ZStack(alignment: .trailing) {
                let framing = DrawerArtFraming.bangboo
                FramedArtwork(url: portrait, slot: ArtworkSlot(.bangboo, .drawer, id),
                              framing: framing.cacheName, place: framing.place) { EmptyView() }
                    .accessibilityHidden(true)
                LinearGradient(colors: [.black.opacity(0.72), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .deckFace(id)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        if let rarity {
                            Text(rarity.rawValue).publicText(PublicTextStyle(13, .black, italic: true, color: PublicColor.onLit))
                                .frame(width: 20, height: 20)
                                .background(rarity == .s ? PublicColor.rankS : PublicColor.rankA, in: .rect(cornerRadius: 4))
                        }
                        if let faction {
                            OfficialIcon(faction: faction, size: 16)
                            Text(faction.uppercased())
                                .publicText(PublicTextStyle(9, .medium, tracking: 0.04, color: PublicColor.figureDim))
                                .lineLimit(1)
                                .minimumScaleFactor(0.76)
                                .allowsTightening(true)
                        }
                    }
                    StationDisplayHeading(DeckFormat.bangbooTitle(name), size: 40, lineLimit: 2)
                        .accessibilityLabel(name)
                    HStack(spacing: 5) {
                        if let attribute {
                            OfficialIcon(attribute, size: 14)
                            Text("\(attribute.rawValue) · Bangboo")
                        } else {
                            Text("Bangboo")
                        }
                    }
                    .publicText(AgentSheetStyle.identity)
                }
                .frame(maxWidth: box.size.width * 0.52, alignment: .leading)
                .padding(16)
                .deckFace(id)
            }
            .accessibilityElement(children: .combine)
            .contentShape(.rect)
            .accessibilityValue(pager)
            .deckPager(enabled: canPage, page: page)
            .background {
                RadialGradient(colors: [Attribute.tint(attribute).opacity(0.38), PublicColor.artGround],
                               center: UnitPoint(x: 0.74, y: 0.36), startRadius: 12, endRadius: 210)
                    .opacity(surface == .glass ? 0.68 : 1)
            }
            .crtGlass(radius: 12, depth: .hero)
        }
        .clipShape(.rect(cornerRadius: 12))
        .drawerFrame()
        .frame(height: 232)
    }
}
