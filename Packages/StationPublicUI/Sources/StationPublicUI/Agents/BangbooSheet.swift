import StationCore
import StationDesignKit
import SwiftUI

struct BangbooSheet: View {
    let bangboo: Int
    @State private var current: Int?
    @State private var openPartners = false
    @Environment(PublicStation.self) private var station

    var body: some View {
        StationDrawer(.overhang, layout: .plain, prefersFull: openPartners || AgentDrawerFixture.board == "04.12") {
            if let board = BangbooBoard(station.inputs, bangboo: current ?? bangboo) {
                OwnedBangbooDrawer(board: board, openPartners: $openPartners, onStep: { current = $0 })
            } else {
                Text("This Bangboo isn't in your roster.").publicText(BuildStyle.body).padding(24)
            }
        }
        .presentationBackground { AgentSheetStyle.halfGround }
    }
}

private struct OwnedBangbooDrawer: View {
    let board: BangbooBoard
    @Binding var openPartners: Bool
    let onStep: (Int) -> Void
    @State private var bonus: WikiCondition?
    @Namespace private var morph
    @Environment(\.stationDrawerLandedLarge) private var full
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation

    var body: some View {
        VStack(spacing: full ? 12 : 16) {
            if full {
                AgentDrawerStrip(title: board.bangboo.name, subtitle: board.subtitle, portrait: board.portrait,
                                 pager: board.compactPager, rank: board.rarity, fitsPortrait: true) { EmptyView() }
                    .modifier(BuildGeometry(id: "bangboo", namespace: morph, reduceMotion: reduceMotion))
                    .simultaneousGesture(pageGesture)
                details
            } else {
                VStack(spacing: 16) {
                    hero
                        .modifier(BuildGeometry(id: "bangboo", namespace: morph, reduceMotion: reduceMotion))
                        .simultaneousGesture(pageGesture)
                    wells
                    if let partners = board.leadPartners {
                        Button { openPartners = true } label: {
                            BangbooPartnerRow(partners: partners)
                        }
                        .buttonStyle(AgentsPressStyle())
                    }
                }
                .padding(.bottom, 16)
                .fixedSize(horizontal: false, vertical: true)
                .stationHero()
                Spacer(minLength: 0)
            }
        }
        .padding(.top, 22)
        .padding(.horizontal, full ? 16 : 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(PublicMotion.reducedToFade(PublicMotion.land, reduceMotion), value: full)
        .animation(PublicMotion.reducedToFade(PublicMotion.land, reduceMotion), value: board.bangboo.id)
        .sensoryFeedback(PublicHaptics.segment, trigger: board.bangboo.id)
        .onChange(of: full) { _, isFull in
            if !isFull { openPartners = false }
        }
        .task(id: board.bangboo.id) {
            bonus = nil
            let kit = await station.loadBangbooKit(named: board.bangboo.name)
            guard !Task.isCancelled, case .ready(let entry, _) = kit else { return }
            bonus = entry.additionalAbility?.condition
        }
    }

    private var hero: some View {
        GeometryReader { box in
            ZStack(alignment: .trailing) {
                RadialGradient(colors: [Attribute.tint(board.attribute).opacity(0.38), PublicColor.artGround],
                               center: UnitPoint(x: 0.74, y: 0.36), startRadius: 12, endRadius: 210)
                PublicRemoteImage(board.portrait, fit: true)
                    .frame(width: min(132, box.size.width / 2), height: 198)
                    .padding(.trailing, 26)
                LinearGradient(colors: [.black.opacity(0.72), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .crtGlass(radius: 12, depth: .hero)
            .overlay(alignment: .topLeading) {
                HStack(spacing: 0) {
                    pageKey(-1)
                    Text(board.pager).publicText(PublicTextStyle(12, .semibold, tabular: true))
                    pageKey(1)
                }
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        if let rarity = board.rarity {
                            Text(rarity.rawValue).publicText(PublicTextStyle(13, .black, italic: true, color: PublicColor.onLit))
                                .frame(width: 20, height: 20)
                                .background(rarity == .s ? PublicColor.rankS : PublicColor.rankA, in: .rect(cornerRadius: 4))
                        }
                        if let faction = board.faction {
                            OfficialIcon(faction: faction, size: 16)
                            Text(faction.uppercased())
                                .publicText(PublicTextStyle(9, .medium, tracking: 0.06, color: PublicColor.white.opacity(0.6)))
                        }
                    }
                    Text(board.bangboo.name)
                        .publicText(PublicTextStyle(32, .black, expanded: true, tracking: -0.02, maxScale: 1.2))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    HStack(spacing: 5) {
                        if let attribute = board.attribute {
                            OfficialIcon(attribute, size: 14)
                            Text("\(attribute.rawValue) · Bangboo")
                        } else {
                            Text("Bangboo")
                        }
                    }
                    .publicText(AgentSheetStyle.identity)
                }
                .padding(12)
            }
        }
        .clipShape(.rect(cornerRadius: 12))
        .padding(6)
        .frame(height: 232)
        .publicSurface(AgentSheetStyle.card(18))
    }

    private func pageKey(_ direction: Int) -> some View {
        Button {
            if let next = board.neighbour(direction) { onStep(next) }
        } label: {
            Image(systemName: direction < 0 ? "chevron.left" : "chevron.right")
                .fixedPublicFont(.text(13, .semibold))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(board.neighbour(direction) == nil)
        .accessibilityLabel(direction < 0 ? "Previous Bangboo" : "Next Bangboo")
    }

    private var pageGesture: some Gesture {
        DragGesture(minimumDistance: 22).onEnded { drag in
            let offset = drag.translation
            guard abs(offset.width) > abs(offset.height) * 1.5 else { return }
            if let next = board.neighbour(offset.width < 0 ? 1 : -1) { onStep(next) }
        }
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
                if let bonus, let required = bonus.minimumCounts.first, let roster = station.inputs.roster,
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
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    CompanionDetailView(subject: "Bangboo skills", load: {
                        await station.loadBangbooKit(named: board.bangboo.name)
                    }) { entry, cachedAt in
                        OwnedBangbooKit(entry: entry, board: board, cachedAt: cachedAt)
                    }
                    .id(board.bangboo.id)
                    Rectangle().fill(AgentSheetStyle.hairline).frame(height: 1)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("PARTNERS").publicText(PublicType.kicker)
                        ForEach([board.factionPartners, board.attributePartners].compactMap { $0 }, id: \.basis) { partners in
                            BangbooPartnerRow(partners: partners, hop: { navigation.presentBuild(of: $0, on: .agents) })
                        }
                    }
                    .id("partners")
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .clipShape(.rect(cornerRadius: 28))
            .publicSurface(AgentSheetStyle.frontSlab)
            .padding(.bottom, 12)
            .onChange(of: openPartners, initial: true) { _, open in
                if open { scroll.scrollTo("partners", anchor: .bottom) }
            }
        }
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
                            .buttonStyle(.plain)
                            .accessibilityLabel("Open \(agent.name)’s build")
                    } else {
                        avatar(agent)
                    }
                }
            }
            .frame(width: 64, alignment: .leading)
            if let hop, let lead = partners.agents.first {
                Button { hop(lead.id) } label: { label }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens \(lead.name)’s build")
            } else {
                label
            }
        }
        .padding(.horizontal, 2)
        .frame(minHeight: 40)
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
    let cachedAt: Date?
    @Environment(PublicStation.self) private var station

    var body: some View {
        let skills = [
            ("Active skill", entry.activeSkill), ("Additional ability", entry.additionalAbility), ("Chain attack", entry.chainAttack),
        ]
        AgentSheetKicker(text: "Skills · From the wiki") {
            if let cachedAt { AgentSavedReference(date: cachedAt, showsTime: false) }
        }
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
                    Text("Yours: Lv \(board.bangboo.level)").publicText(BuildStyle.small)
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
        .background(Color(rgba: 0x26282CFF), in: .capsule)
        .overlay { Capsule().strokeBorder(Color(rgba: 0xFFFFFF14)) }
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
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .background {
                        if selected {
                            LinearGradient(colors: [Color(rgba: 0xE9EAECFF), Color(rgba: 0xBFC2C7FF)],
                                           startPoint: .top, endPoint: .bottom)
                                .clipShape(.rect(cornerRadius: 7))
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(AgentsPressStyle())
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .publicSurface(PublicSurface(shape: .rounded(10), paints: [.solid(PublicColor.sidebarGround)]))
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
