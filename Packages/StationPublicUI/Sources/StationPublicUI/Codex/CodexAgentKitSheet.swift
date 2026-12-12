import StationCore
import StationDesignKit
import SwiftUI

struct CodexAgentKitSheet: View {
    let name: String
    let root: PublicRoot

    @State private var activeName: String?
    @State private var selection: SkillKind?
    @State private var jump: SkillKind?
    @State private var expanded = false
    @State private var read = CodexRead()
    @State private var detail: CompanionDetail<AgentKitBoard> = .loading
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let inputs = station.inputs
        let name = activeName ?? self.name
        let deck = inputs.catalog.agents
        let agent = inputs.catalog.agent(named: name)
        let index = agent.flatMap { current in deck.firstIndex { $0.id == current.id } }
        let build = agent.flatMap { inputs.roster?.build(of: $0.id)?.value }
        let entry = detail.value?.entry

        ScrollViewReader { scroll in
            StationDrawer(.heroPeek, spacing: 14, prefersFull: expanded || CodexDrawerFixture.opensFull) {
                VStack(alignment: .leading, spacing: 14) {
                    CodexSavedStatus(offline: detail.offline || inputs.companion.isOffline || inputs.isOffline,
                                     date: detail.savedAt, region: inputs.region)
                    hero(agent, name: name, index: index, deck: deck, remoteArt: inputs.remoteArt)
                    ownedRow(agent, build: build, remoteArt: inputs.remoteArt)
                    if let entry { tileGrid(entry, build: build) }
                    if entry == nil { status }
                }
                .stationHero()
                if let entry {
                    AgentKitSections(entry: entry, build: build, selection: selection ?? .basic, jump: $jump, requestedFull: $expanded, scroll: scroll)
                        .id(name)
                }
            }
        }
        .sensoryFeedback(PublicHaptics.selection, trigger: selection)
        .codexRead($read, resource: name, offline: inputs.isOffline) {
            detail = .loading
            guard !CodexDrawerFixture.matches("07.8-loading") else { return true }
            let result = fixtureState(await station.loadAgentKit(named: name))
            guard !Task.isCancelled else { return false }
            withAnimation(PublicMotion.headFade) { detail = result }
            return result.value != nil
        }
        .task(id: inputs.uid) {
            if inputs.uid != nil, inputs.roster?.builtAgents.isEmpty ?? true { await station.readAgents() }
        }
    }

    private func fixtureState(_ actual: CompanionDetail<AgentKitBoard>) -> CompanionDetail<AgentKitBoard> {
        if CodexDrawerFixture.matches("07.8-offline") { return .unavailable(offline: true) }
        if CodexDrawerFixture.matches("07.8-unavailable") { return .unavailable(offline: false) }
        if CodexDrawerFixture.matches("07.8-saved"), let value = actual.value {
            return .ready(value, cachedAt: station.inputs.now.addingTimeInterval(-41_400))
        }
        return actual
    }

    private func hero(_ agent: CatalogAgent?, name: String, index: Int?, deck: [CatalogAgent], remoteArt: Bool) -> some View {
        let framing = agent.flatMap { station.inputs.catalog.artFace(for: $0.id) }
            .flatMap { AgentsOnDeckArtFraming(face: $0) }
        return CodexCatalogHero(art: remoteArt ? agent?.portrait : nil,
                                artSize: CGSize(width: 254, height: 350), artOffset: CGSize(width: 0, height: -6),
                                agentFraming: framing, subject: "agent", position: index, count: deck.count) { direction in
            guard let index, deck.indices.contains(index + direction) else { return }
            withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) {
                activeName = deck[index + direction].name
                selection = nil
                jump = nil
                detail = .loading
            }
        } identity: {
            VStack(alignment: .leading, spacing: 6) {
                if let agent {
                    HStack(spacing: 8) {
                        CodexRankStamp(rank: agent.rarity)
                        if let faction = agent.faction {
                            CodexAssetIcon(url: CodexArtwork.icon(forFaction: faction), fallback: "·", size: 18)
                            Text(faction.uppercased())
                                .publicText(PublicTextStyle(10, .medium, tracking: 0.14, color: PublicColor.figureDim))
                        }
                    }
                }
                StationDisplayHeading(agent?.name ?? name, size: 46, lineLimit: 2)
                    .accessibilityAddTraits(.isHeader)
                if let agent {
                    HStack(spacing: 6) {
                        let attribute = agent.subAttribute?.rawValue ?? agent.attribute.rawValue
                        CodexAssetIcon(url: CodexArtwork.icon(for: agent.attribute, subAttribute: agent.subAttribute),
                                       fallback: "·", size: 15)
                        Text(attribute).publicText(PublicTextStyle(13, .semibold, color: PublicColor.figureDim))
                        Text("·").publicText(CodexStyle.muted)
                        CodexAssetIcon(url: CodexArtwork.icon(for: agent.specialty), fallback: "·", size: 15)
                        Text(agent.specialty.rawValue).publicText(PublicTextStyle(13, .semibold, color: PublicColor.figureDim))
                    }
                }
            }
            .frame(maxWidth: 220, alignment: .leading)
        } action: {
            if let agent, station.inputs.uid != nil {
                let starred = station.inputs.roster?.starred.contains(agent.id) == true
                Button {
                    Task { await station.setStarred(!starred, agent: agent.id) }
                } label: {
                    Image(systemName: starred ? "star.fill" : "star")
                        .publicText(PublicTextStyle(15, .semibold, color: starred ? PublicColor.amber : PublicColor.text))
                        .id(agent.id)
                        .symbolEffect(.bounce, options: .nonRepeating, value: !reduceMotion && starred)
                        .frame(width: 34, height: 34)
                        .stationInteractiveGlass(in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(AgentsPressStyle())
                .accessibilityLabel(starred ? "Unstar \(agent.name)" : "Star \(agent.name)")
            }
        }
    }

    @ViewBuilder
    private func ownedRow(_ agent: CatalogAgent?, build: AgentBuild?, remoteArt: Bool) -> some View {
        let owned = agent.flatMap { current in
            station.inputs.roster?.agents?.value.first { $0.id == current.id }
        }
        if let agent, build != nil || owned != nil {
            Button { navigation.presentBuild(of: agent.id, on: root) } label: {
                HStack(spacing: 12) {
                    CodexAssetIcon(url: remoteArt ? agent.circleIcon : nil, fallback: String(agent.name.prefix(1)), size: 44)
                        .publicSurface(CodexSheetStyle.face)
                        .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text("ON YOUR SHELF").publicText(PublicTextStyle(9, tracking: 0.1, color: PublicColor.a1Green))
                        let tier = station.agentsBoard.agents.first { $0.id == agent.id }?.tier?.rawValue
                        let core = build?.skills[.core].map { "Core \(BuildFormat.core($0))" }
                        let pieces = [(build?.level ?? owned?.level).map { "Lv \($0)" },
                                      (build?.mindscape ?? owned?.mindscape).map { "M\($0)" }, core, tier]
                        Text(pieces.compactMap(\.self).joined(separator: " · ")).publicText(PublicType.rowTitle)
                    }
                    Spacer(minLength: 0)
                    Text("Open build").publicText(PublicTextStyle(14, .semibold))
                    Image(systemName: "chevron.right").publicText(CodexStyle.muted)
                }
                .padding(.trailing, 4)
                .frame(minHeight: 52)
                .contentShape(.rect)
            }
            .buttonStyle(AgentsPressStyle())
            .accessibilityIdentifier("codexKit.build")
        } else {
            Text("NOT ON YOUR SHELF" + (agent.map { " · \($0.rarity.rawValue)-RANK" } ?? ""))
                .publicText(CodexSheetStyle.kicker)
                .frame(minHeight: 52)
        }
    }

    private func tileGrid(_ entry: AgentKitCodexEntry, build: AgentBuild?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(SkillKind.allCases, id: \.self) { kind in
                    let count = kind == .core ? [entry.corePassive, entry.additionalAbility].compactMap(\.self).count : moves(entry, kind).count
                    Button {
                        withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) {
                            selection = kind
                            jump = kind
                            expanded = true
                        }
                    } label: {
                        HStack(spacing: 8) {
                            CodexAssetIcon(url: station.inputs.remoteArt ? CodexDrawerArt.skill(kind) : nil, fallback: "", size: 20)
                                .saturation(kind == .chain ? 0 : 1)
                                .opacity(0.85)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(BuildFormat.skill(kind)).publicText(PublicTextStyle(13, .semibold))
                                let level = build?.skills[kind].map { kind == .core ? BuildFormat.core($0) : "Lv \($0)" }
                                if let level {
                                    Text("\(count) · \(Text(level).foregroundStyle(PublicColor.a1Green))")
                                        .publicText(PublicTextStyle(10, color: PublicColor.muted))
                                } else {
                                    Text("\(count)").publicText(PublicTextStyle(10, color: PublicColor.muted))
                                }
                            }
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                        }
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                        .publicSurface(CodexSheetStyle.flat(
                            selection == kind || (CodexDrawerFixture.matches("07.6") && kind == .basic)
                                ? PublicColor.machined : PublicColor.recess,
                            shape: .rounded(PublicRadius.instrument), glass: selection == kind ? .tile : .well))
                        .contentShape(.rect)
                    }
                    .buttonStyle(AgentsPressStyle())
                    .disabled(count == 0)
                    .accessibilityAddTraits(selection == kind ? .isSelected : [])
                    .accessibilityIdentifier("codexKit.tile.\(kind.rawValue)")
                }
            }
            if let condition = entry.additionalAbility?.condition, case .specialties(let specialties) = condition.match {
                PublicFlowLayout(spacing: 8, lineSpacing: 6) {
                    Text("TEAMS WITH").publicText(CodexSheetStyle.kicker, color: PublicColor.faint)
                    ForEach(specialties, id: \.self) { CodexSpecialtyChip(specialty: $0) }
                }
                .padding(.top, 4)
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        switch detail {
        case .loading:
            CodexUnreadCard(heading: "KIT · FROM THE WIKI", subject: "agent kit", loading: true, offline: false)
        case .unavailable(let offline):
            CodexUnreadCard(heading: "KIT · FROM THE WIKI", subject: "agent kit", loading: false, offline: offline) {
                read.retry()
            }
        case .ready:
            EmptyView()
        }
    }

}

private func moves(_ entry: AgentKitCodexEntry, _ kind: SkillKind) -> [AgentSkillSummary] {
    AgentSkillCategory(rawValue: kind.rawValue).map { entry.moves(in: $0) } ?? []
}

private struct AgentKitSections: View {
    /// The tile grid already uses SkillKind as its identity in this scroll view.
    private struct SectionID: Hashable {
        let kind: SkillKind
    }

    let entry: AgentKitCodexEntry
    let build: AgentBuild?
    let selection: SkillKind
    @Binding var jump: SkillKind?
    @Binding var requestedFull: Bool
    let scroll: ScrollViewProxy
    @Environment(\.stationDrawerLandedLarge) private var large
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Keep the targets laid out while the sheet rises. Only scroll after it lands.
        LazyVStack(alignment: .leading, spacing: 16, pinnedViews: [.sectionHeaders]) {
            ForEach(SkillKind.allCases, id: \.self) { kind in
                if kind == .core {
                    coreSection
                        .id(SectionID(kind: kind))
                } else {
                    let entries = moves(entry, kind)
                    if !entries.isEmpty {
                        section(kind, entries: entries)
                            .id(SectionID(kind: kind))
                    }
                }
            }
            if !entry.mindscapes.isEmpty {
                KitMindscapeDeck(entries: entry.mindscapes, owned: build?.mindscape)
            }
        }
        .onChange(of: large, initial: true) { _, full in
            if full { requestedFull = false }
        }
        .task(id: large ? jump : nil) {
            guard large, let jump else { return }
            withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) {
                scroll.scrollTo(SectionID(kind: jump), anchor: .top)
            }
            self.jump = nil
        }
    }

    private func section(_ kind: SkillKind, entries: [AgentSkillSummary]) -> some View {
        let level = build?.skills[kind]
        return Section {
            ForEach(Array(entries.enumerated()), id: \.offset) { index, move in
                KitMoveCard(move: move, level: level, startsOpen: kind == selection && index == 0)
                    .id("\(kind.rawValue)-\(index)-\(kind == selection)")
            }
        } header: {
            sectionHeader(kitTitle(kind), detail: "\(entries.count) MOVE\(entries.count == 1 ? "" : "S")"
                          + (level.map { " · YOURS LV \($0)" } ?? ""))
        }
    }

    @ViewBuilder
    private var coreSection: some View {
        if entry.corePassive != nil || entry.additionalAbility != nil {
            Section {
                if let core = entry.corePassive {
                    let level = build?.skills[.core]
                    VStack(alignment: .leading, spacing: 12) {
                        Text(core.name).publicText(PublicTextStyle(17, .semibold))
                        CodexProse(paragraphs: core.coreEffect(atLevel: level).paragraphs, litVariables: level != nil)
                        if let values = core.levelValues { CodexLevelTable(values: values, selected: level, core: true) }
                    }
                    .codexCard()
                }
                if let ability = entry.additionalAbility {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("ADDITIONAL ABILITY").publicText(CodexSheetStyle.kicker)
                        Text(ability.name).publicText(PublicTextStyle(17, .semibold))
                        if let condition = ability.condition {
                            if case .specialties(let needs) = condition.match {
                                PublicFlowLayout(spacing: 8, lineSpacing: 6) {
                                    ForEach(needs, id: \.self) { CodexSpecialtyChip(specialty: $0) }
                                }
                            } else {
                                Text(condition.text).publicText(CodexStyle.detail)
                            }
                        }
                        CodexProse(paragraphs: ability.effect.paragraphs)
                    }
                    .codexCard()
                }
            } header: {
                sectionHeader("Core Passive", detail: build?.skills[.core].map { "CORE \(BuildFormat.core($0))" } ?? "")
            }
        }
    }

    private func sectionHeader(_ title: String, detail: String) -> some View {
        HStack {
            Text(title).publicText(CodexSheetStyle.cardTitle).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            Text(detail).publicText(PublicTextStyle(11, color: PublicColor.muted))
        }
        .padding(.vertical, 6)
        .publicSurface(CodexSheetStyle.flat(PublicColor.slabTop, shape: .rounded(0)))
    }

    private func kitTitle(_ kind: SkillKind) -> String {
        switch kind {
        case .basic: "Basic Attack"
        case .special: "Special Attack"
        case .chain: "Chain Attack"
        default: BuildFormat.skill(kind)
        }
    }
}

private struct KitMoveCard: View {
    let move: AgentSkillSummary
    let level: Int?
    @State private var expanded: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(move: AgentSkillSummary, level: Int?, startsOpen: Bool) {
        self.move = move
        self.level = level
        self._expanded = State(initialValue: startsOpen)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(PublicMotion.reducedToFade(PublicMotion.tabSnap, reduceMotion)) { expanded.toggle() }
            } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(move.name).publicText(PublicTextStyle(expanded ? 17 : 15, .semibold))
                        if !expanded, let input = move.condition?.text ?? move.moveType {
                            Text(input).publicText(PublicTextStyle(12, color: PublicColor.muted)).lineLimit(2)
                        }
                    }
                    Spacer(minLength: 0)
                    if !expanded, move.description.text.localizedCaseInsensitiveContains("invulnerable") {
                        Text("INVULN.").publicText(CodexSheetStyle.kicker)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .publicSurface(CodexSheetStyle.flat(PublicColor.bezel, shape: .rounded(PublicRadius.iconWell)))
                    }
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").publicText(CodexStyle.muted)
                }
                .frame(minHeight: expanded ? 22 : 28)
                .contentShape(.rect)
            }
            .buttonStyle(AgentsPressStyle())
            if expanded {
                if let input = move.condition?.text {
                    HStack(spacing: 8) {
                        Text("INPUT").publicText(CodexSheetStyle.kicker)
                        Text(input)
                            .publicText(PublicTextStyle(13, color: PublicColor.figureDim))
                            .padding(.horizontal, 10)
                            .frame(minHeight: 28)
                            .publicSurface(CodexSheetStyle.flat(PublicColor.sidebarChamber, shape: .capsule))
                    }
                }
                CodexProse(paragraphs: move.effect.paragraphs)
                if let values = move.levelValues { CodexLevelTable(values: values, selected: level, midpoint: 12, dazeDisclosure: true) }
            }
        }
        .codexCard()
    }
}

private struct KitMindscapeDeck: View {
    let entries: [AgentMindscape]
    let owned: Int?
    @State private var selection = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let selected = entries[selection]
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Mindscape Cinema").publicText(CodexSheetStyle.cardTitle).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 6)
                Text(owned.map { "M\($0) · \($0) OF 6" } ?? "Not owned").publicText(CodexStyle.muted)
            }
            VStack(spacing: -12) {
                HStack(spacing: 4) {
                    ForEach(Array(entries.enumerated()), id: \.element.level) { index, entry in
                        Button { select(index) } label: {
                            VStack(spacing: 2) {
                                Text("M\(entry.level)")
                                if let bonus = entry.skillLevelBonus { Text("+\(bonus)") }
                                else if entry.level > (owned ?? 0) { Image(systemName: "lock.fill") }
                            }
                            .publicText(PublicTextStyle(11, .semibold, color: index == selection
                                                       ? PublicColor.chromePolishedInk : PublicColor.figureDim))
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .padding(.bottom, 12)
                            .publicSurface(index == selection ? DeckSlab.satinTab : DeckSlab.darkTab)
                            .contentShape(.rect)
                        }
                        .buttonStyle(DeckTabPressStyle(selected: index == selection))
                        .accessibilityAddTraits(index == selection ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 6)
                VStack(alignment: .leading, spacing: 12) {
                    Text(selected.name).publicText(CodexSheetStyle.cardTitle)
                    if let lore = selected.lore {
                        CodexLoreBlock(title: "Lore", pullQuote: lore.pullQuote.text, paragraphs: lore.body.paragraphs,
                                       closingQuote: lore.closingQuote?.text, attribution: lore.attribution)
                            .id(selected.level)
                    }
                    CodexProse(paragraphs: selected.description.paragraphs)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { PublicSlabBacking(cornerRadius: 28, contact: true) }
                .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { drag in
                    guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                    let next = selection + (drag.translation.width < 0 ? 1 : -1)
                    if entries.indices.contains(next) { select(next) }
                })
            }
        }
        .sensoryFeedback(PublicHaptics.selection, trigger: selection)
    }

    private func select(_ index: Int) {
        withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) { selection = index }
    }
}

struct AgentKitDetails: View {
    let name: String
    @Environment(PublicStation.self) private var station

    var body: some View {
        CompanionDetailView(subject: "agent kit", load: { await station.loadAgentKit(named: name) }) { board in
            CodexSkillSection(title: "Skills", rows: board.skills)
            CodexSkillSection(title: "Mindscape Cinema", rows: board.mindscapes)
        }
        .id(name)
    }
}
