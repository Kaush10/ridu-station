import StationCore
import StationDesignKit
import SwiftUI

struct CodexScreen: View {
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @State private var category = CodexCategory.bosses
    @State private var query = CodexQuery()
    @State private var openedExtras: [String: String] = [:]

    var body: some View {
        let inputs = station.inputs
        let board = station.codexBoard
        PublicHead(detent: navigation.detentBinding(for: .codex),
                   lip: board.isOffline ? .amber : .unlit,
                   readout: board.readout(category: category, query: query),
                   title: "Codex") {
            Text("CODEX").publicText(CodexStyle.wordmark)
        } medium: {
            CodexInstrument(board: board, category: $category)
        } content: {
            CodexBody(board: board, category: $category, query: $query, open: openSheet)
        }
        .toolbar {
            if board.currentCycleBuffCount > 0 {
                ToolbarItem(placement: .primaryAction) {
                    Button("Stage buffs", systemImage: "sparkles") {
                        openSheet(.stageBuffs(cycleId: inputs.companion.currentAssaultBrief?.cycleId))
                    }
                }
            }
        }
        .sheet(item: navigation.codexSheetBinding(of: .codex)) { route in
            CodexPresentedSheet(route: route, root: .codex)
        }
        .task {
            apply(navigation.extras(of: .codex))
            await station.loadAssaultBriefs()
        }
        .task(id: station.inputs.uid) {
            await loadRosterIfNeeded()
        }
        .onChange(of: navigation.extras(of: .codex)) { _, extras in
            apply(extras)
        }
    }

    private func loadRosterIfNeeded() async {
        if station.inputs.roster?.builtAgents.isEmpty ?? true {
            await station.readAgents()
        }
    }

    private func openSheet(_ route: CodexSheetRoute) {
        navigation.present(route, on: .codex)
    }

    private func apply(_ extras: [String: String]) {
        guard extras != openedExtras else { return }
        openedExtras = extras
        if let raw = extras["category"], let parsed = CodexCategory(rawValue: raw) {
            category = parsed
        }
        if let search = extras["search"] {
            query.text = search
        }
        if let weakness = extras["weakness"] {
            query.weakness = Attribute(rawValue: weakness)
        }
        if let specialty = extras["specialty"] {
            query.specialty = Specialty(rawValue: specialty)
        }
    }
}

struct CodexPresentedSheet: View {
    let route: CodexSheetRoute
    let root: PublicRoot

    var body: some View {
        switch route {
        case .bossDossier(let bossName, let cycleId, let tab):
            BossDossierSheet(bossName: bossName, cycleId: cycleId, initialTab: tab, root: root)
        case .wEngine(let id, let name):
            WEngineInspectSheet(engineID: id, engineName: name)
        case .driveDisc(let id, let name):
            DriveDiscInspectSheet(discID: id, discName: name, root: root)
        case .bangboo(let name):
            CodexBangbooSheet(name: name)
        case .agentKit(let name):
            CodexAgentKitSheet(name: name)
        case .shiyuFrontiers(let cycleID):
            ShiyuFrontierSheet(cycleID: cycleID)
        case .stageBuffs(let cycleId):
            StageBuffsSheet(cycleId: cycleId)
        }
    }
}

private struct CodexInstrument: View {
    let board: CodexBoard
    @Binding var category: CodexCategory

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                metric(.bosses, board.bosses.count)
                metric(.wEngines, board.wEngines.count)
            }
            HStack(spacing: 8) {
                metric(.driveDiscs, board.driveDiscs.count)
                metric(.bangboos, board.bangboos.count)
                metric(.agents, board.agents.count)
            }
        }
        .padding(EdgeInsets(top: 16, leading: PublicMetric.gutter, bottom: 6, trailing: PublicMetric.gutter))
    }

    private func metric(_ item: CodexCategory, _ count: Int) -> some View {
        let active = category == item
        // style: allow-top-drawer-nav: select a Codex category
        return Button {
            category = item
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title.uppercased())
                    .publicText(CodexStyle.kicker, color: active ? PublicColor.onLit : PublicColor.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                PublicFigure("\(count)", style: CodexStyle.statFigure,
                             color: active ? PublicColor.onLit : PublicColor.text)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: PublicMetric.tap, alignment: .leading)
            .background {
                if active {
                    PublicSurface.litKey(shape: .rounded(PublicRadius.instrument)).equatable()
                } else {
                    PublicSurface.well(radius: PublicRadius.instrument).equatable()
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

private struct CodexBody: View {
    let board: CodexBoard
    @Binding var category: CodexCategory
    @Binding var query: CodexQuery
    let open: (CodexSheetRoute) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            categoryPills
            if category == .bosses {
                ShiyuFrontierLink { open(.shiyuFrontiers()) }
            }
            searchBar
            filtersBar
            contentList
        }
        .padding(EdgeInsets(top: 16, leading: PublicMetric.gutter, bottom: 40, trailing: PublicMetric.gutter))
    }

    private var categoryPills: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(CodexCategory.allCases) { item in
                    Button(item.title) {
                        category = item
                        query.weakness = nil
                        query.specialty = nil
                        query.rarity = nil
                    }
                    .buttonStyle(.publicKey(category == item ? .lit : .metal, compact: true))
                    .accessibilityIdentifier("codex.category.\(item.rawValue)")
                }
            }
            .padding(.horizontal, PublicMetric.gutter)
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -PublicMetric.gutter)
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .publicText(CodexStyle.detail)
                .accessibilityHidden(true)
            TextField(searchPrompt, text: $query.text)
                .publicText(CodexStyle.bodyStrong)
                .autocorrectionDisabled()
                .accessibilityIdentifier("codex.search")
            if !query.text.isEmpty {
                Button {
                    query.text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .publicText(CodexStyle.detail)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background { CodexStyle.searchWell.equatable() }
    }

    private var searchPrompt: String {
        switch category {
        case .bosses: "Search bosses or factions"
        case .wEngines: "Search W-Engines or agents"
        case .driveDiscs: "Search Drive Discs or Area Patrol stages"
        case .bangboos: "Search Bangboos or factions"
        case .agents: "Search agents or factions"
        }
    }

    @ViewBuilder private var filtersBar: some View {
        if category == .bosses || category == .wEngines || category == .bangboos {
            VStack(alignment: .leading, spacing: 8) {
                if category == .bosses || category == .bangboos {
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            elementChip(nil)
                            ForEach(CodexStyle.filterAttributes, id: \.self) { attribute in
                                elementChip(attribute)
                            }
                        }
                        .padding(.horizontal, PublicMetric.gutter)
                        .padding(.vertical, 1)
                    }
                    .scrollIndicators(.hidden)
                    .padding(.horizontal, -PublicMetric.gutter)
                }
                if category == .bosses || category == .wEngines {
                    HStack(spacing: 16) {
                        specialtyMenu
                        if category == .wEngines {
                            rarityMenu
                        }
                        if query.isFiltered {
                            Button("Clear") {
                                query.weakness = nil
                                query.specialty = nil
                                query.rarity = nil
                            }
                            .buttonStyle(.publicKey(.metal, compact: true))
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    private func elementChip(_ attribute: Attribute?) -> some View {
        let selected = query.weakness == attribute
        return Button {
            query.weakness = attribute
        } label: {
            HStack(spacing: 5) {
                if let attribute, attribute != .wind {
                    EndgameAttributeGlyph(attribute: attribute, size: 11)
                }
                Text(attribute?.rawValue ?? "All Elements")
                    .publicText(CodexStyle.chip,
                                color: selected ? PublicColor.onLit : (attribute == .wind ? Attribute.wind.tint : PublicColor.figureDim))
                    .lineLimit(1)
            }
            .padding(.horizontal, 11)
            .frame(height: 30)
            .background {
                if selected {
                    PublicSurface.litKey().equatable()
                } else {
                    PublicSurface.metalKey().equatable()
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var specialtyMenu: some View {
        Menu {
            Button("All Specialties") { query.specialty = nil }
            ForEach(CodexStyle.filterSpecialties, id: \.self) { specialty in
                Button {
                    query.specialty = specialty
                } label: {
                    if query.specialty == specialty {
                        Label(specialty.rawValue, systemImage: "checkmark")
                    } else {
                        Text(specialty.rawValue)
                    }
                }
            }
        } label: {
            CodexMenuLabel(title: query.specialty?.rawValue ?? "All specialties")
        }
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
    }

    private var rarityMenu: some View {
        Menu {
            Button("All Ranks") { query.rarity = nil }
            ForEach([Rarity.s, .a, .b], id: \.self) { rarity in
                Button {
                    query.rarity = rarity
                } label: {
                    if query.rarity == rarity {
                        Label("\(rarity.rawValue)-Rank", systemImage: "checkmark")
                    } else {
                        Text("\(rarity.rawValue)-Rank")
                    }
                }
            }
        } label: {
            CodexMenuLabel(title: query.rarity.map { "\($0.rawValue)-Rank" } ?? "All ranks")
        }
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
    }

    @ViewBuilder private var contentList: some View {
        switch category {
        case .bosses:
            let rows = board.filteredBosses(query)
            if rows.isEmpty {
                emptyState("No matching bosses")
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(rows) { boss in
                        CodexBossCard(boss: boss) {
                            open(.bossDossier(bossName: boss.name))
                        }
                    }
                }
            }
        case .wEngines:
            let rows = board.filteredWEngines(query)
            if rows.isEmpty {
                emptyState("No matching W-Engines")
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(rows) { engine in
                        CodexWEngineCard(engine: engine) {
                            open(.wEngine(id: engine.id, name: engine.name))
                        }
                    }
                }
            }
        case .driveDiscs:
            let rows = board.filteredDriveDiscs(query)
            if rows.isEmpty {
                emptyState("No matching Drive Disc sets")
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(rows) { disc in
                        CodexDriveDiscCard(disc: disc) {
                            open(.driveDisc(id: disc.id, name: disc.name))
                        }
                    }
                }
            }
        case .bangboos:
            let rows = board.filteredBangboos(query)
            if rows.isEmpty {
                emptyState("No matching Bangboos")
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(rows) { bangboo in
                        CodexBangbooCard(bangboo: bangboo) {
                            open(.bangboo(name: bangboo.name))
                        }
                    }
                }
            }
        case .agents:
            let rows = board.filteredAgents(query)
            if rows.isEmpty {
                emptyState("No matching agents")
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(rows) { agent in
                        CodexAgentRow(agent: agent) { open(.agentKit(name: agent.referenceName)) }
                    }
                }
            }
        }
    }

    private func emptyState(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).publicText(CodexStyle.cardTitle)
            Text("Try clearing search or filter chips.").publicText(CodexStyle.detail)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.slab())
    }
}

private struct CodexAgentRow: View {
    let agent: CodexBoard.AgentRow
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                AgentsPortrait(name: agent.name, art: agent.art, attribute: agent.attribute,
                               radius: PublicRadius.drawerTile, depth: .strip)
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(agent.name).publicText(CodexStyle.cardTitle)
                    Text("\(agent.attribute.rawValue) · \(agent.specialty.rawValue)").publicText(CodexStyle.detail)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").publicText(CodexStyle.detail)
            }
            .padding(12)
            .contentShape(.rect)
            .publicSurface(.slab())
        }
        .buttonStyle(.plain)
    }
}

private struct CodexBossCard: View {
    let boss: CodexBoard.BossRow
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 14) {
                EndgameArt(url: boss.art, name: boss.shortName,
                           tint: boss.weaknesses.first?.tint ?? PublicColor.muted,
                           focus: UnitPoint(x: 0.5, y: 0.3), radius: 14, depth: .card,
                           initials: EndgameStyle.bossInitials)
                    .frame(width: 84, height: 96)

                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .top, spacing: 6) {
                        Text(boss.name)
                            .publicText(CodexStyle.cardTitle)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if boss.isAdversity {
                            CodexAdversityBadge()
                        }
                    }
                    if let meta = bossMeta {
                        Text(meta).publicText(CodexStyle.muted).lineLimit(1)
                    }
                    PublicFlowLayout(spacing: 5, lineSpacing: 5) {
                        if boss.showsAllResZero {
                            CodexAllResZeroPill()
                        } else {
                            ForEach(boss.weaknesses, id: \.self) { attribute in
                                CodexAttributePill(attribute: attribute, role: .weak)
                            }
                            ForEach(boss.resistances, id: \.self) { attribute in
                                CodexAttributePill(attribute: attribute, role: .resist)
                            }
                        }
                        if let duration = boss.stunDuration {
                            let mult = boss.stunMultiplier.map { " · \(CodexFormat.stunMultiplier($0))" } ?? ""
                            CodexBadgeChip(label: "Stun \(CodexFormat.stunDuration(duration))\(mult)")
                        }
                        if let specialty = boss.suggestedSpecialty {
                            CodexBadgeChip(label: specialty.rawValue)
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .publicSurface(.slab())
        }
        .buttonStyle(EndgamePressStyle())
    }

    private var bossMeta: String? {
        let parts = [boss.tier, boss.faction, boss.isInCurrentCycle ? "In cycle" : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

private struct CodexWEngineCard: View {
    let engine: CodexBoard.WEngineRow
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    ZStack(alignment: .bottom) {
                        AgentsPortrait(name: engine.name, art: engine.icon, radius: 14, depth: .strip, monogram: 20)
                        if let rarity = AgentsStyle.rarity(engine.rarity) {
                            RarityLine(rarity)
                        }
                    }
                    .frame(width: 48, height: 48)
                    .clipShape(.rect(cornerRadius: 14))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(engine.specialty.rawValue).publicText(CodexStyle.kicker)
                        Text("\(engine.rarity.rawValue)-Rank")
                            .publicText(CodexStyle.chip,
                                        color: engine.rarity == .s ? PublicColor.rankS : engine.rarity == .a ? PublicColor.rankA : PublicColor.detail)
                    }
                    Spacer(minLength: 0)
                }

                Text(engine.name)
                    .publicText(CodexStyle.cardTitle)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Spacer(minLength: 0)

                HStack(spacing: 6) {
                    if let signature = engine.signatureAgentName {
                        Text(signature).publicText(CodexStyle.muted).lineLimit(1)
                    } else if let base = engine.baseATK {
                        Text("ATK \(base.upperBound)").publicText(CodexStyle.muted).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if engine.equippedCount > 0 {
                        CodexBadgeChip(label: "Equipped · \(engine.equippedCount)", color: PublicColor.up)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 136, alignment: .topLeading)
            .publicSurface(.slab())
        }
        .buttonStyle(EndgamePressStyle())
    }
}

private struct CodexDriveDiscCard: View {
    let disc: CodexBoard.DriveDiscRow
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                AgentsDiscGlyph(set: disc.name, size: 44)
                    .frame(width: 50, height: 50)
                    .background { PublicSurface.well(radius: 25).equatable() }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(disc.name).publicText(CodexStyle.cardTitle).lineLimit(1)
                        Spacer(minLength: 4)
                        if disc.equippedCount > 0 {
                            CodexBadgeChip(label: "Equipped · \(disc.equippedCount)", color: PublicColor.up)
                        }
                    }
                    Text(disc.twoPieceText)
                        .publicText(CodexStyle.detail)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(disc.domainName) · Area Patrol · 60")
                        .publicText(CodexStyle.muted)
                        .lineLimit(1)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .publicSurface(.slab())
        }
        .buttonStyle(EndgamePressStyle())
    }
}

private struct CodexBangbooCard: View {
    let bangboo: CodexBoard.BangbooRow
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    ZStack(alignment: .bottom) {
                        AgentsPortrait(name: bangboo.name, art: bangboo.art, attribute: bangboo.attribute,
                                       radius: 14, depth: .strip, monogram: 18)
                        if let rarity = AgentsStyle.rarity(bangboo.rarity) {
                            RarityLine(rarity)
                        }
                    }
                    .frame(width: 48, height: 48)
                    .clipShape(.rect(cornerRadius: 14))

                    VStack(alignment: .leading, spacing: 3) {
                        if let attribute = bangboo.attribute {
                            CodexAttributePill(attribute: attribute, role: .neutral)
                        } else {
                            CodexBadgeChip(label: "\(bangboo.rarity.rawValue)-Rank")
                        }
                        if let level = bangboo.ownedLevel, let rank = bangboo.ownedRank {
                            Text("Lv \(level) · R\(rank)").publicText(CodexStyle.muted)
                        }
                    }
                    Spacer(minLength: 0)
                }

                Text(bangboo.name)
                    .publicText(CodexStyle.cardTitle)
                    .lineLimit(1)
                if let faction = bangboo.faction {
                    Text(faction).publicText(CodexStyle.muted).lineLimit(1)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            .publicSurface(.slab())
        }
        .buttonStyle(EndgamePressStyle())
    }
}
