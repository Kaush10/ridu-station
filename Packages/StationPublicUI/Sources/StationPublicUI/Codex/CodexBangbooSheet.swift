import StationCore
import StationDesignKit
import SwiftUI

struct CodexBangbooSheet: View {
    let name: String
    @State private var pagedName: String?
    @State private var detail: CompanionDetail<BangbooDepthBoard> = .loading
    @State private var attempt = 0
    @State private var failures = 0
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let inputs = station.inputs
        let activeName = pagedName ?? name
        let deck = inputs.catalog.bangboos.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let position = deck.firstIndex { CodexKey.normalize($0.name) == CodexKey.normalize(activeName) }
        let catalog = position.map { deck[$0] }
        let roster = inputs.roster ?? AgentRoster()
        let owned = roster.bangboos?.value.first { $0.id == catalog?.id || CodexKey.normalize($0.name) == CodexKey.normalize(activeName) }

        StationDrawer(.heroPeek, spacing: 14, prefersFull: CodexDrawerFixture.opensFull) {
            VStack(alignment: .leading, spacing: 14) {
                CodexCatalogHero(art: inputs.remoteArt ? catalog.flatMap(CodexArtwork.bangbooPortrait) ?? catalog?.portrait : nil,
                                 artSize: CGSize(width: 212, height: 212), artOffset: CGSize(width: 4, height: 4),
                                 position: position, count: deck.count) { direction in
                    guard let position, deck.indices.contains(position + direction) else { return }
                    withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) {
                        detail = .loading
                        pagedName = deck[position + direction].name
                        attempt = 0
                    }
                } identity: {
                    identity(name: activeName, entry: catalog, rank: catalog?.rarity ?? owned?.rarity)
                } action: {
                    EmptyView()
                }
                ownership(owned)
                BangbooCatalogSkills(detail: detail, owned: owned, roster: roster, catalog: inputs.catalog,
                                     region: inputs.region, remoteArt: inputs.remoteArt) { attempt += 1 }
            }
            .stationHero()
        }
        .presentationBackground { CodexSheetStyle.drawerGround }
        .sensoryFeedback(PublicHaptics.failure, trigger: failures)
        .task(id: Read(name: activeName, attempt: attempt, offline: inputs.isOffline)) {
            detail = .loading
            let result = await station.loadBangbooDepth(named: activeName)
            guard !Task.isCancelled else { return }
            withAnimation(PublicMotion.headFade) { detail = result }
            if attempt == 1, case .unavailable(offline: false) = result { failures += 1 }
        }
        .task(id: inputs.uid) {
            if inputs.uid != nil, inputs.roster?.bangboos == nil { await station.readAgents() }
        }
    }

    private func identity(name: String, entry: CatalogBangboo?, rank: Rarity?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if let rank { CodexRankStamp(rank: rank) }
                Text("BANGBOO").publicText(PublicTextStyle(10, .medium, tracking: 0.14, color: PublicColor.figureDim))
            }
            Text(name)
                .publicText(PublicTextStyle(29, .heavy, tracking: -0.02))
                .accessibilityAddTraits(.isHeader)
            if let attr = entry?.attribute {
                HStack(spacing: 6) {
                    CodexAssetIcon(url: CodexArtwork.icon(for: attr), fallback: "·", size: 16)
                    Text(attr.rawValue).publicText(PublicTextStyle(13, .semibold, color: PublicColor.figureDim))
                }
            }
            if let faction = entry?.faction {
                HStack(spacing: 6) {
                    CodexAssetIcon(url: CodexArtwork.icon(forFaction: faction), fallback: "·", size: 16)
                    Text(faction).publicText(PublicTextStyle(13, color: PublicColor.figureDim))
                }
            }
        }
        .frame(maxWidth: 200, alignment: .leading)
    }

    private func ownership(_ owned: HoYoLABBangboo?) -> some View {
        let ink = owned == nil ? PublicColor.dimMetal : PublicColor.lcdInk
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("LEVEL").publicText(PublicTextStyle(10, .medium, tracking: 0.12, color: PublicColor.a1Green.opacity(0.56)))
                Text(owned.map { "\($0.level)/60" } ?? "--/60").publicText(PublicTextStyle(22, .bold, tabular: true, color: ink))
            }
            .frame(width: 96, alignment: .leading)
            PublicColor.a1Green.opacity(0.12).frame(width: 1, height: 40)
            VStack(alignment: .leading, spacing: 6) {
                Text("RANK").publicText(PublicTextStyle(10, .medium, tracking: 0.12, color: PublicColor.a1Green.opacity(0.56)))
                HStack(spacing: 10) {
                    Text(owned.map { "R\($0.rank)" } ?? "–").publicText(PublicTextStyle(22, .bold, tabular: true, color: ink))
                    HStack(spacing: 3) {
                        ForEach(1...5, id: \.self) { index in
                            RoundedRectangle(cornerRadius: PublicRadius.pip)
                                .fill(index <= (owned?.rank ?? 0) ? PublicColor.lcdInk : PublicColor.lcdInk.opacity(0.15))
                                .frame(width: 8, height: 14)
                        }
                    }
                    .accessibilityHidden(true)
                }
            }
            .padding(.leading, 14)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .publicSurface(CodexSheetStyle.flat(PublicColor.lcdGlass, shape: .rounded(PublicRadius.instrument)))
    }

    private struct Read: Hashable {
        let name: String
        let attempt: Int
        let offline: Bool
    }
}

private struct BangbooCatalogSkills: View {
    let detail: CompanionDetail<BangbooDepthBoard>
    let owned: HoYoLABBangboo?
    let roster: AgentRoster
    let catalog: PublicCatalog
    let region: ServerRegion
    let remoteArt: Bool
    let retry: () -> Void
    @Environment(\.stationDrawerLandedLarge) private var large

    var body: some View {
        switch detail {
        case .loading:
            CodexUnreadCard(heading: "SKILLS · FROM THE WIKI", subject: "Bangboo skills", loading: true, offline: false)
        case .unavailable(let offline):
            CodexUnreadCard(heading: "SKILLS · FROM THE WIKI", subject: "Bangboo skills", loading: false, offline: offline, retry: retry)
        case .ready(let board, let date):
            VStack(alignment: .leading, spacing: 14) {
                if let date { Text(CodexSheetStyle.savedReference(date, region: region)).publicText(CodexStyle.muted) }
                if large {
                    if let skill = board.entry.activeSkill { skillCard(skill, title: "ACTIVE SKILL", active: true) }
                    if let skill = board.entry.additionalAbility { additional(skill) }
                    if let skill = board.entry.chainAttack { skillCard(skill, title: "CHAIN ATTACK", active: false) }
                    if !board.stats.isEmpty { stats(board) }
                } else {
                    index(board.entry)
                }
            }
        }
    }

    private func index(_ entry: BangbooCodexEntry) -> some View {
        VStack(spacing: 0) {
            if let skill = entry.activeSkill {
                indexRow("ACTIVE", skill: skill, trailing: cooldown(skill).map { "\($0) CD" })
                EndgameHairline()
            }
            if let skill = entry.additionalAbility {
                let count = skill.condition?.ownedCount(in: roster, catalog: catalog)
                indexRow("ADDITIONAL", skill: skill, trailing: count.map { "\($0) OWNED" })
                EndgameHairline()
            }
            if let skill = entry.chainAttack { indexRow("CHAIN", skill: skill) }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .publicSurface(CodexSheetStyle.flat(PublicColor.recess, shape: .rounded(CodexSheetStyle.cardRadius)))
    }

    private func indexRow(_ label: String, skill: BangbooSkill, trailing: String? = nil) -> some View {
        HStack(spacing: 12) {
            Text(label).publicText(CodexSheetStyle.kicker, color: PublicColor.faint)
                .frame(width: 84, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(skill.name).publicText(PublicType.rowTitle)
                if let condition = skill.condition {
                    HStack(spacing: 5) {
                        if case .faction(let faction) = condition.match {
                            CodexAssetIcon(url: CodexArtwork.icon(forFaction: faction), fallback: "·", size: 14)
                        }
                        Text(conditionTitle(condition)).publicText(PublicTextStyle(12, color: PublicColor.detail))
                    }
                }
            }
            Spacer(minLength: 0)
            if let trailing {
                Text(trailing)
                    .publicText(PublicTextStyle(10, tracking: 0.06, color: skill.condition == nil ? PublicColor.muted : PublicColor.a1Green))
                    .lineLimit(1)
            }
        }
        .frame(minHeight: skill.condition == nil ? 44 : 52)
    }

    private func skillCard(_ skill: BangbooSkill, title: String, active: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom) {
                heading(title, skill.name)
                Spacer(minLength: 4)
                if active, let cooldown = cooldown(skill) {
                    Text("\(cooldown) cooldown")
                        .publicText(PublicTextStyle(11, tabular: true, color: PublicColor.detail))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .publicSurface(CodexSheetStyle.flat(PublicColor.bezel, shape: .rounded(PublicRadius.iconWell)))
                }
            }
            CodexProse(paragraphs: skill.description.paragraphs)
            CodexLevelTable(values: scaling(skill), midpoint: 5, bonus: active ? energyBonus(skill) : nil)
        }
        .codexCard()
    }

    private func scaling(_ skill: BangbooSkill) -> [Int: String] {
        skill.values.compactMapValues { column in
            let lines = column.split(separator: "\n").filter { !$0.hasPrefix("Cooldown:") }.map { line in
                if line.hasPrefix("Energy Generation"), let value = line.split(separator: ":", maxSplits: 1).last {
                    return "Energy:\(value)"
                }
                return line.replacingOccurrences(of: "DMG Multiplier (%)", with: "DMG %")
                    .replacingOccurrences(of: "Daze Multiplier (%)", with: "Daze %")
            }
            return lines.isEmpty ? nil : lines.joined(separator: "\n")
        }
    }

    private func energyFactor(_ skill: BangbooSkill) -> Double? {
        let formula = /(?i)Bangboo(?: Level| Lv\.?)[\s×x*]+(0\.\d+)/
        return (skill.values[1] ?? skill.description.text).firstMatch(of: formula).flatMap { Double($0.1) }
    }

    private func energyBonus(_ skill: BangbooSkill) -> CodexLevelTable.Bonus? {
        guard let factor = energyFactor(skill) else { return nil }
        let value = owned.map { bangboo in
            let bonus = (Double(bangboo.level) * factor).formatted(.number.precision(.fractionLength(1)))
            return "+\(bonus) at Lv \(bangboo.level)"
        }
        return .init(label: "+ Bangboo Lv × \(factor.formatted(.number))", value: value)
    }

    private func cooldown(_ skill: BangbooSkill) -> String? {
        skill.cooldown(atLevel: 1) ?? skill.description.text.firstMatch(of: /(?i)(\d+(?:\.\d+)?\s*s)\s*(?:cooldown|CD)/)
            .map { String($0.1) }
    }

    private func additional(_ skill: BangbooSkill) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("ADDITIONAL ABILITY", skill.name)
            if let condition = skill.condition {
                HStack(spacing: 8) {
                    Text("NEEDS").publicText(CodexSheetStyle.kicker)
                    HStack(spacing: 6) {
                        if case .faction(let faction) = condition.match {
                            CodexAssetIcon(url: CodexArtwork.icon(forFaction: faction), fallback: "·", size: 22)
                        }
                        Text(conditionTitle(condition)).publicText(PublicTextStyle(13, color: PublicColor.figureDim))
                    }
                    .padding(.horizontal, 8)
                    .frame(minHeight: 30)
                    .publicSurface(CodexSheetStyle.flat(PublicColor.sidebarChamber, shape: .capsule))
                    Text("in squad").publicText(CodexStyle.muted)
                }
            }
            CodexProse(paragraphs: skill.effect(atRank: owned?.rank).paragraphs, litVariables: owned != nil)
            if let condition = skill.condition {
                let partners = matches(condition)
                EndgameHairline()
                HStack(spacing: 10) {
                    HStack(spacing: 4) {
                        ForEach(partners.prefix(5), id: \.id) { agent in
                            CodexAssetIcon(url: remoteArt ? agent.circleIcon : nil, fallback: String(agent.name.prefix(1)), size: 28)
                                .publicSurface(CodexSheetStyle.face)
                                .clipShape(Circle())
                        }
                    }
                    Text("You own \(partners.count)" + (partners.isEmpty ? "" : " · \(partners.map(\.name).joined(separator: ", "))"))
                        .publicText(CodexStyle.detail)
                }
            }
        }
        .codexCard()
    }

    private func stats(_ board: BangbooDepthBoard) -> some View {
        let yours = owned.flatMap { board.entry.statsByLevel?[$0.level] }.map(BangbooDepthBoard.amounts)
        return Grid(alignment: .trailing, horizontalSpacing: 8, verticalSpacing: 0) {
            GridRow {
                Text("BASE STATS").publicText(CodexSheetStyle.kicker).frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                if let owned, yours != nil { Text("YOURS · \(owned.level)").publicText(CodexSheetStyle.kicker).frame(width: 76) }
                Text("MAX · 60").publicText(CodexSheetStyle.kicker).frame(width: 76, alignment: .trailing)
            }
            ForEach(board.stats, id: \.stat) { value in
                EndgameHairline()
                GridRow {
                    Text(BuildFormat.mainName(value.stat)).publicText(PublicTextStyle(14, color: PublicColor.figureDim))
                        .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                    if let yours {
                        Text(yours.first { $0.stat == value.stat }.map(BuildFormat.amount) ?? "–")
                            .publicText(PublicTextStyle(13, .bold, tabular: true))
                    }
                    Text(BuildFormat.amount(value)).publicText(PublicTextStyle(13, tabular: true, color: PublicColor.muted))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .publicSurface(CodexSheetStyle.flat(PublicColor.recess, shape: .rounded(CodexSheetStyle.cardRadius)))
    }

    private func heading(_ label: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).publicText(CodexSheetStyle.kicker)
            Text(name).publicText(PublicTextStyle(17, .semibold))
        }
    }

    private func conditionTitle(_ condition: WikiCondition) -> String {
        guard case .faction(let faction) = condition.match else { return condition.text }
        return "\(condition.minimumCounts.first ?? 1)× \(faction)"
    }

    private func matches(_ condition: WikiCondition) -> [CatalogAgent] {
        Set(roster.agents?.value.map(\.id) ?? roster.builtAgents).compactMap(catalog.agent).filter { agent in
            switch condition.match {
            case .faction(let faction): agent.faction == faction
            case .specialties(let list): list.contains(agent.specialty)
            case nil: false
            }
        }.sorted { $0.name < $1.name }
    }
}

struct BangbooDepthDetails: View {
    let name: String
    @Environment(PublicStation.self) private var station

    var body: some View {
        CompanionDetailView(subject: "Bangboo details", load: { await station.loadBangbooDepth(named: name) }) { board in
            CodexSkillSection(title: "Skills", rows: board.skills)
            if !board.stats.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Base stats").publicText(CodexStyle.sectionTitle).accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 8)
                        Text("Lv 60/60").publicText(CodexStyle.muted)
                    }
                    VStack(spacing: 8) {
                        ForEach(board.stats, id: \.stat) { stat in
                            HStack(alignment: .firstTextBaseline) {
                                Text(BuildFormat.mainName(stat.stat)).publicText(CodexStyle.detail)
                                Spacer(minLength: 8)
                                Text(stat.value.formatted(.number) + (stat.stat.isPercent ? "%" : ""))
                                    .publicText(CodexStyle.statSmall)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(PublicMetric.slabPadding)
                    .publicSurface(.drawerGroup(radius: PublicRadius.drawerGroup))
                }
            }
        }
        .id(name)
    }
}
