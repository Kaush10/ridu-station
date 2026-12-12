import StationCore
import StationDesignKit
import SwiftUI

struct BuildKit: View {
    let board: BuildBoard
    let openMindscape: () -> Void
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selected: SkillKind = .core
    @Namespace private var selection

    var body: some View {
        let name = station.inputs.catalog.agent(board.agent.id)?.fullName ?? board.agent.name
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Skills").publicText(BuildStyle.sectionTitle).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: openMindscape) {
                    HStack(spacing: 6) {
                        Image(systemName: "film")
                        Text("Mindscape M\(board.agent.mindscape)")
                        Image(systemName: "chevron.right")
                    }
                    .publicText(PublicTextStyle(13, .semibold, color: PublicColor.figureDim))
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(AgentsPressStyle())
            }
            core
            HStack(spacing: 4) {
                ForEach(AgentSkillCategory.allCases, id: \.self) { category in
                    skill(category)
                }
            }
        }
        .sensoryFeedback(PublicHaptics.segment, trigger: selected)
        CompanionDetailView(subject: "agent kit", load: { await station.loadBuildKit(named: name) }) { entry, cachedAt in
            VStack(alignment: .leading, spacing: 12) {
                StationHairline()
                if selected == .core {
                    if let passive = entry.corePassive {
                        let level = board.build?.skills[.core]
                        Text("CORE PASSIVE").publicText(PublicType.kicker)
                        Text(passive.name).publicText(BuildStyle.title)
                        CodexProse(paragraphs: passive.coreEffect(atLevel: level).paragraphs, litVariables: level != nil)
                        if let values = passive.levelValues { CodexLevelTable(values: values, selected: level, core: true) }
                    }
                    if let ability = entry.additionalAbility { BuildKitAbility(ability: ability) }
                    if entry.corePassive == nil && entry.additionalAbility == nil {
                        Text("Core skill details unavailable").publicText(BuildStyle.body)
                    }
                } else if let category = AgentSkillCategory(rawValue: selected.rawValue) {
                    let moves = entry.moves(in: category)
                    if moves.isEmpty { Text("No moves available").publicText(BuildStyle.body) }
                    ForEach(Array(moves.enumerated()), id: \.offset) { index, move in
                        KitMoveCard(move: move, level: board.build?.skills[selected], startsOpen: index == 0)
                    }
                }
            }
            .deckFace(selected)
            if let cachedAt { AgentSavedReference(date: cachedAt) }
        }
        .id(name)
    }

    private var core: some View {
        let level = board.build?.skills[.core]
        return Button { select(.core) } label: {
            HStack(spacing: 10) {
                icon(.core, fallback: "circle.hexagongrid.fill")
                Text("Core").publicText(BuildStyle.rowTitle)
                Spacer(minLength: 0)
                ForEach(0..<6, id: \.self) { index in
                    let unlocked = index + 2 <= (level ?? 0)
                    Text(BuildFormat.core(index + 2))
                        .publicText(PublicTextStyle(13, .bold), color: unlocked ? PublicColor.onLit : PublicColor.muted)
                        .frame(maxWidth: 28, minHeight: 26)
                        .background(unlocked ? PublicColor.liveGreen : PublicColor.black.opacity(0.32), in: Circle())
                }
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 52)
            .background { highlight(.core) }
            .contentShape(.rect)
        }
        .buttonStyle(AgentsPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Core skill")
        .accessibilityValue(level.map { BuildFormat.core($0) } ?? "Unknown")
        .accessibilityAddTraits(selected == .core ? .isSelected : [])
    }

    @ViewBuilder private func skill(_ category: AgentSkillCategory) -> some View {
        if let kind = SkillKind(rawValue: category.rawValue) {
            let level = board.build?.skills[kind]
            Button { select(kind) } label: {
                VStack(spacing: 6) {
                    icon(kind, fallback: fallback(category))
                    Text(BuildFormat.skill(kind)).publicText(PublicTextStyle(12, .medium, color: PublicColor.figureDim))
                        .lineLimit(1).minimumScaleFactor(0.8)
                    Text(level.map(String.init) ?? "–").publicText(AgentSheetStyle.tier(16))
                }
                .frame(maxWidth: .infinity, minHeight: 94)
                .background { highlight(kind) }
                .contentShape(.rect)
            }
            .buttonStyle(AgentsPressStyle())
            .accessibilityLabel(BuildFormat.skill(kind))
            .accessibilityValue(level.map { "Level \($0)" } ?? "Unknown")
            .accessibilityAddTraits(selected == kind ? .isSelected : [])
        }
    }

    private func icon(_ kind: SkillKind, fallback: String) -> some View {
        PublicRemoteImage(station.inputs.remoteArt ? CodexDrawerArt.skill(kind) : nil, fit: true) {
            Image(systemName: fallback).fixedPublicFont(.symbol(19, .semibold)).foregroundStyle(PublicColor.figureDim)
        }
        .frame(width: 30, height: 30)
        .accessibilityHidden(true)
    }

    private func fallback(_ category: AgentSkillCategory) -> String {
        switch category {
        case .basic: "hand.raised.fill"
        case .dodge: "chevron.up.2"
        case .assist: "person.2.fill"
        case .special: "sparkle"
        case .chain: "link"
        }
    }

    private func highlight(_ kind: SkillKind) -> some View {
        let shape = PublicShape.continuous(PublicRadius.instrument)
        return CodexSheetStyle.flat(PublicColor.black.opacity(0.22), shape: shape)
            .overlay {
                if selected == kind {
                    CodexSheetStyle.flat(PublicColor.amber.opacity(0.24), shape: shape)
                        .matchedGeometryEffect(id: "skill", in: selection)
                }
            }
    }

    private func select(_ kind: SkillKind) {
        withAnimation(PublicMotion.unlessReduced(PublicMotion.tabSnap, reduceMotion)) { selected = kind }
    }
}

struct BuildMindscapeSheet: View {
    let board: BuildBoard
    @Environment(PublicStation.self) private var station

    var body: some View {
        let name = station.inputs.catalog.agent(board.agent.id)?.fullName ?? board.agent.name
        StationDrawer(.heroPeek) {
            VStack(alignment: .leading, spacing: 12) {
                Text(board.agent.name).publicText(PublicType.kicker)
                CompanionDetailView(subject: "agent kit", load: { await station.loadBuildKit(named: name) }) { entry in
                    if entry.mindscapes.isEmpty {
                        Text("Mindscape details unavailable").publicText(BuildStyle.body)
                    } else {
                        KitMindscapeDeck(entries: entry.mindscapes, owned: board.agent.mindscape)
                    }
                }
            }
        }
    }
}

private struct BuildKitAbility: View {
    let ability: AgentSkillSummary
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let paragraphs = ability.effect.paragraphs
        VStack(alignment: .leading, spacing: 8) {
            Text("ADDITIONAL ABILITY").publicText(PublicType.kicker)
            Text(ability.name).publicText(BuildStyle.title)
            if let condition = ability.condition {
                HStack(spacing: 6) {
                    Text("SQUAD NEEDS").publicText(PublicType.kicker)
                    HStack(spacing: 4) {
                        switch condition.match {
                        case .specialties(let specialties):
                            ForEach(specialties, id: \.self) { specialty in
                                OfficialIcon(specialty, size: 15)
                            }
                            Text(specialties.map(\.rawValue).joined(separator: " / ")).publicText(BuildStyle.small)
                        case .faction(let faction):
                            OfficialIcon(faction: faction, size: 15)
                            Text(faction).publicText(BuildStyle.small)
                        case nil:
                            Text(condition.text).publicText(BuildStyle.small)
                        }
                    }
                    .padding(.horizontal, 8)
                    .frame(minHeight: 30)
                    .publicSurface(AgentSheetStyle.well(10))
                }
            }
            CodexProse(paragraphs: Array(paragraphs.prefix(1)))
            if paragraphs.count > 1 {
                if expanded, let continuation = ability.effect.continuation {
                    CodexProse(paragraphs: continuation.paragraphs)
                }
                Button {
                    withAnimation(PublicMotion.reducedToFade(PublicMotion.tabSnap, reduceMotion)) { expanded.toggle() }
                } label: {
                    Label(expanded ? "Show less" : "\(paragraphs.count - 1) more lines",
                          systemImage: expanded ? "chevron.up" : "chevron.down")
                        .publicText(BuildStyle.small)
                        .frame(minHeight: 44)
                }
                .buttonStyle(AgentsPressStyle())
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(AgentSheetStyle.well(14))
    }
}
