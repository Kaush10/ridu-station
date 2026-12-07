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
        let wordmark = BrushWordmark.Name.codex
        PublicHead(detent: navigation.detentBinding(for: .codex),
                   lip: board.isOffline ? .amber : .unlit,
                   readout: board.readout(category: category, query: query),
                   title: wordmark.title) {
            BrushWordmark(wordmark)
        } medium: {
            CodexInstrument(board: board, category: $category)
        } content: {
            CodexBody(board: board, category: $category, query: $query, open: openSheet)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            CodexSearchPill(text: $query.text)
        }
        .scrollDismissesKeyboard(.immediately)
        .toolbar {
            if board.currentCycleBuffCount > 0 {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        openSheet(.stageBuffs(cycleId: inputs.companion.currentAssaultBrief?.cycleId))
                    } label: {
                        Image(systemName: "calendar.badge.checkmark").foregroundStyle(PublicColor.onLit)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(PublicColor.white)
                    .accessibilityLabel("Stage buffs")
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

/// Which filter controls each category's strip shows.
private struct CodexFilters {
    let specialty: Bool
    let rank: Bool
    let elements: Bool

    init(_ category: CodexCategory) {
        specialty = category == .bosses || category == .wEngines
        rank = category == .wEngines
        elements = category == .bosses || category == .bangboos
    }

    var isEmpty: Bool { !specialty && !rank && !elements }
}

private struct CodexBody: View {
    let board: CodexBoard
    @Binding var category: CodexCategory
    @Binding var query: CodexQuery
    let open: (CodexSheetRoute) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private let columns = [GridItem(.flexible(), spacing: CodexStyle.gridSpacing),
                           GridItem(.flexible(), spacing: CodexStyle.gridSpacing)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            tabBar
            filterStrip
            contentGrid
                .padding(.top, 4)
        }
        .padding(EdgeInsets(top: 16, leading: PublicMetric.gutter, bottom: 24, trailing: PublicMetric.gutter))
    }

    private var tabBar: some View {
        let index = CodexStyle.tabs.firstIndex(of: category)
        return HStack(spacing: 0) {
            ForEach(CodexStyle.tabs) { item in
                let on = category == item
                Button {
                    select(item)
                } label: {
                    Text(item.title)
                        .publicText(on ? CodexStyle.segmentOn : CodexStyle.segment)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .publicHitOutset(vertical: (PublicMetric.tap - CodexStyle.tabHeight) / 2 + 3)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("codex.category.\(item.rawValue)")
            }
        }
        .background(alignment: .leading) {
            if let index {
                GeometryReader { box in
                    let width = box.size.width / CGFloat(CodexStyle.tabs.count)
                    Color.clear
                        .frame(width: width, height: box.size.height)
                        .publicSurface(CodexStyle.tabThumb)
                        .offset(x: width * CGFloat(index))
                }
            }
        }
        .padding(3)
        .frame(height: CodexStyle.tabHeight)
        .publicSurface(CodexStyle.tabTrack)
    }

    private func select(_ item: CodexCategory) {
        withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) {
            category = item
        }
        query.weakness = nil
        query.specialty = nil
        query.rarity = nil
    }

    @ViewBuilder private var filterStrip: some View {
        let filters = CodexFilters(category)
        if !filters.isEmpty {
            if typeSize.publicStacks, filters.specialty, filters.elements {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 6) {
                        allKey
                        specialtyMenu
                    }
                    HStack(spacing: 6) { elementKeys }
                }
            } else {
                HStack(spacing: 6) {
                    allKey
                    if filters.specialty { specialtyMenu }
                    if filters.rank { rarityMenu }
                    Spacer(minLength: 0)
                    if filters.elements {
                        if filters.specialty {
                            CodexStyle.divider.frame(width: 1, height: 18)
                        }
                        elementKeys
                    }
                }
                .frame(height: CodexStyle.filterHeight)
            }
        }
    }

    private var elementKeys: some View {
        ForEach(CodexStyle.filterElements, id: \.self) { attribute in
            elementKey(attribute)
        }
    }

    private var allKey: some View {
        let lit = !query.isFiltered
        return Button {
            query.weakness = nil
            query.specialty = nil
            query.rarity = nil
        } label: {
            Text("All")
                .publicText(CodexStyle.filterKey, color: lit ? PublicColor.onLit : PublicColor.figureDim)
                .padding(.horizontal, 14)
                .frame(height: CodexStyle.filterHeight)
                .publicSurface(lit ? .litKey() : .metalKey())
                .publicHitOutset(vertical: (PublicMetric.tap - CodexStyle.filterHeight) / 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(lit ? "All" : "Clear filters")
        .accessibilityAddTraits(lit ? .isSelected : [])
    }

    private func elementKey(_ attribute: Attribute) -> some View {
        let lit = query.weakness == attribute
        return Button {
            query.weakness = lit ? nil : attribute
        } label: {
            EndgameAttributeGlyph(attribute: attribute, size: 18)
                .frame(width: CodexStyle.filterHeight, height: CodexStyle.filterHeight)
                .publicSurface(CodexStyle.elementKey(lit: lit ? attribute : nil))
                // 40 pt wide: the keys sit 6 pt apart, so a wider area would only overlap the next one.
                .publicHitOutset(horizontal: 3, vertical: (PublicMetric.tap - CodexStyle.filterHeight) / 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(attribute.rawValue)
        .accessibilityAddTraits(lit ? .isSelected : [])
        .accessibilityIdentifier("codex.element.\(attribute.rawValue)")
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
            CodexMenuLabel(title: query.specialty?.rawValue ?? "Specialty",
                           style: CodexStyle.filterMenu, chevron: CodexStyle.filterChevron)
                .padding(.horizontal, 6)
                .padding(.vertical, -5)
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
            CodexMenuLabel(title: query.rarity.map { "\($0.rawValue)-Rank" } ?? "Rank",
                           style: CodexStyle.filterMenu, chevron: CodexStyle.filterChevron)
                .padding(.horizontal, 6)
                .padding(.vertical, -5)
        }
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
    }

    @ViewBuilder private var contentGrid: some View {
        switch category {
        case .bosses:
            let rows = board.filteredBosses(query)
            if rows.isEmpty {
                emptyState("No matching bosses")
            } else {
                LazyVGrid(columns: columns, spacing: CodexStyle.gridSpacing) {
                    ForEach(rows) { boss in
                        CodexBossCard(boss: boss) { open(.bossDossier(bossName: boss.name)) }
                    }
                }
            }
        case .wEngines:
            let rows = board.filteredWEngines(query)
            if rows.isEmpty {
                emptyState("No matching W-Engines")
            } else {
                LazyVGrid(columns: columns, spacing: CodexStyle.gridSpacing) {
                    ForEach(rows) { engine in
                        CodexWEngineCard(engine: engine) { open(.wEngine(id: engine.id, name: engine.name)) }
                    }
                }
            }
        case .driveDiscs:
            let rows = board.filteredDriveDiscs(query)
            if rows.isEmpty {
                emptyState("No matching Drive Disc sets")
            } else {
                LazyVStack(spacing: CodexStyle.gridSpacing) {
                    ForEach(rows) { disc in
                        CodexDriveDiscCard(disc: disc) { open(.driveDisc(id: disc.id, name: disc.name)) }
                    }
                }
            }
        case .bangboos:
            let rows = board.filteredBangboos(query)
            if rows.isEmpty {
                emptyState("No matching Bangboos")
            } else {
                LazyVGrid(columns: columns, spacing: CodexStyle.gridSpacing) {
                    ForEach(rows) { bangboo in
                        CodexBangbooCard(bangboo: bangboo) { open(.bangboo(name: bangboo.name)) }
                    }
                }
            }
        case .agents:
            let rows = board.filteredAgents(query)
            if rows.isEmpty {
                emptyState("No matching agents")
            } else {
                LazyVGrid(columns: columns, spacing: CodexStyle.gridSpacing) {
                    ForEach(rows) { agent in
                        CodexAgentCard(agent: agent) { open(.agentKit(name: agent.referenceName)) }
                    }
                }
            }
        }
    }

    private func emptyState(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).publicText(CodexStyle.cardTitle)
            Text("Try clearing search or filters.").publicText(CodexStyle.detail)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(CodexStyle.gridCard)
    }
}

private struct CodexSearchPill: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .publicText(CodexStyle.searchGlyph)
                .accessibilityHidden(true)
            TextField(text: $text, prompt: Text("Search the Codex").foregroundStyle(PublicColor.muted)) {
                Text("Search the Codex")
            }
            .publicText(CodexStyle.search)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .accessibilityIdentifier("codex.search")
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .publicText(CodexStyle.searchGlyph)
                        .frame(width: 28, height: 28)
                        .publicHitOutset(horizontal: 8, vertical: 8)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: CodexStyle.searchHeight)
        .publicSurface(.glass())
        .padding(EdgeInsets(top: 8, leading: PublicMetric.gutter, bottom: 4, trailing: PublicMetric.gutter))
    }
}

private struct CodexBossCard: View {
    let boss: CodexBoard.BossRow
    let open: () -> Void

    var body: some View {
        CodexGridCard(name: boss.name, tint: boss.weaknesses.first?.tint ?? PublicColor.muted,
                      isAdversity: boss.isAdversity, open: open) {
            PublicRemoteImage(boss.art, focus: UnitPoint(x: 0.5, y: 0.25)) {
                Text(EndgameArt.initials(of: boss.shortName))
                    .publicText(EndgameStyle.bossInitials, color: PublicColor.muted)
            }
        } footer: {
            PublicFlowLayout(spacing: 5, lineSpacing: 5) {
                if boss.showsAllResZero {
                    CodexResChip(chip: nil)
                } else {
                    ForEach(boss.resChips, id: \.self) { CodexResChip(chip: $0) }
                }
            }
        }
    }
}

private struct CodexWEngineCard: View {
    let engine: CodexBoard.WEngineRow
    let open: () -> Void

    var body: some View {
        CodexGridCard(name: engine.name, tint: rankColor, open: open) {
            PublicRemoteImage(engine.icon, fit: true) {
                Text(EndgameArt.initials(of: engine.name))
                    .publicText(EndgameStyle.bossInitials, color: PublicColor.muted)
            }
            .padding(EdgeInsets(top: 12, leading: 24, bottom: 30, trailing: 24))
        } footer: {
            PublicFlowLayout(spacing: 5, lineSpacing: 5) {
                CodexBadgeChip(label: "\(engine.rarity.rawValue)-Rank", color: rankColor)
                CodexBadgeChip(label: engine.specialty.rawValue)
                if engine.equippedCount > 0 {
                    CodexBadgeChip(label: "Equipped · \(engine.equippedCount)", color: PublicColor.up)
                }
            }
        }
    }

    private var rankColor: Color {
        switch engine.rarity {
        case .s: PublicColor.rankS
        case .a: PublicColor.rankA
        default: PublicColor.detail
        }
    }
}

private struct CodexDriveDiscCard: View {
    let disc: CodexBoard.DriveDiscRow
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 12) {
                AgentsDiscGlyph(set: disc.name, size: 44)
                    .frame(width: 50, height: 50)
                    .background { PublicSurface.well(radius: 25).equatable() }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(disc.name).publicText(CodexStyle.gridName).publicLineLimit()
                        Spacer(minLength: 4)
                        if disc.equippedCount > 0 {
                            CodexBadgeChip(label: "Equipped · \(disc.equippedCount)", color: PublicColor.up)
                        }
                    }
                    Text(disc.twoPieceText)
                        .publicText(CodexStyle.detail)
                        .publicLineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(disc.domainName) · Area Patrol · 60")
                        .publicText(CodexStyle.muted)
                        .publicLineLimit()
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .publicSurface(CodexStyle.gridCard)
            .contentShape(.rect(cornerRadius: PublicRadius.tile, style: .continuous))
        }
        .buttonStyle(EndgamePressStyle())
    }
}

private struct CodexBangbooCard: View {
    let bangboo: CodexBoard.BangbooRow
    let open: () -> Void

    var body: some View {
        CodexGridCard(name: bangboo.name, tint: bangboo.attribute?.tint ?? PublicColor.muted, open: open) {
            PublicRemoteImage(bangboo.art, focus: UnitPoint(x: 0.5, y: 0.3)) {
                Text(EndgameArt.initials(of: bangboo.name))
                    .publicText(EndgameStyle.bossInitials, color: PublicColor.muted)
            }
        } footer: {
            PublicFlowLayout(spacing: 5, lineSpacing: 5) {
                if let attribute = bangboo.attribute {
                    CodexAttributePill(attribute: attribute, role: .neutral)
                }
                CodexBadgeChip(label: "\(bangboo.rarity.rawValue)-Rank")
                if let level = bangboo.ownedLevel, let rank = bangboo.ownedRank {
                    CodexBadgeChip(label: "Lv \(level) · R\(rank)", color: PublicColor.up)
                }
            }
        }
    }
}

private struct CodexAgentCard: View {
    let agent: CodexBoard.AgentRow
    let open: () -> Void

    var body: some View {
        CodexGridCard(name: agent.name, tint: agent.attribute.tint, open: open) {
            PublicRemoteImage(agent.art, focus: UnitPoint(x: 0.5, y: 0.3)) {
                Text(EndgameArt.initials(of: agent.name))
                    .publicText(EndgameStyle.bossInitials, color: PublicColor.muted)
            }
        } footer: {
            PublicFlowLayout(spacing: 5, lineSpacing: 5) {
                CodexAttributePill(attribute: agent.attribute, role: .neutral)
                CodexBadgeChip(label: agent.specialty.rawValue)
            }
        }
    }
}
