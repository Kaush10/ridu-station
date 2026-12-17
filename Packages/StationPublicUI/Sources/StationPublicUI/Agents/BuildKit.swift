import StationCore
import StationDesignKit
import SwiftUI

struct BuildKit: View {
    let board: BuildBoard
    let openMindscape: () -> Void
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selected: SkillKind = .core
    @State private var position = ScrollPosition(edge: .top)
    @Namespace private var selection

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            controls
            descriptions
        }
    }

    private var controls: some View {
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
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3),
                                     count: typeSize.isAccessibilitySize ? 3 : 6), spacing: 4) {
                ForEach(SkillKind.allCases, id: \.self) { kind in
                    skill(kind)
                }
            }
            .padding(4)
            .publicSurface(.well(radius: 18))
        }
        .sensoryFeedback(PublicHaptics.segment, trigger: selected)
    }

    private var descriptions: some View {
        let name = station.inputs.catalog.agent(board.agent.id)?.fullName ?? board.agent.name
        return ScrollView {
            CompanionDetailView(subject: "agent kit", load: { await station.loadBuildKit(named: name) }) { entry in
                VStack(alignment: .leading, spacing: 12) {
                    if selected == .core {
                        if let passive = entry.corePassive {
                            let level = board.build?.skills[.core]
                            Text("CORE PASSIVE").publicText(PublicType.kicker)
                            Text(passive.name).publicText(BuildStyle.title)
                            CodexProse(paragraphs: passive.coreEffect(atLevel: level).paragraphs, litVariables: level != nil)
                            if let values = passive.levelValues { CodexLevelTable(values: values, selected: level, core: true) }
                        }
                        if let ability = entry.additionalAbility {
                            if entry.corePassive != nil { StationHairline() }
                            BuildKitAbility(ability: ability)
                        }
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
            }
            .id(name)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .scrollPosition($position)
        .onChange(of: selected) { position.scrollTo(edge: .top) }
    }

    private func skill(_ kind: SkillKind) -> some View {
        let level = board.build?.skills[kind]
        let value = level.map { kind == .core ? BuildFormat.core($0) : String($0) } ?? "–"
        let active = kind == selected
        return Button {
            withAnimation(PublicMotion.reducedToFade(PublicMotion.tabSnap, reduceMotion)) { selected = kind }
        } label: {
            VStack(spacing: 5) {
                KitSkillIcon(kind: kind, size: 30)
                    .publicSurface(AgentSheetStyle.lcd(15))
                Text(BuildFormat.skill(kind))
                    .publicText(PublicTextStyle(12, .medium, maxScale: 1.3), color: active ? PublicColor.chromeSatinInk : PublicColor.figureDim)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Text(value).publicText(AgentSheetStyle.tier(15), color: active ? PublicColor.chromePolishedInk : PublicColor.text)
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, minHeight: 86)
            .background {
                if active {
                    Color.clear.publicSurface(AgentSheetStyle.satin(14))
                        .matchedGeometryEffect(id: "skill", in: selection)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(AgentsPressStyle())
        .accessibilityLabel(BuildFormat.skill(kind))
        .accessibilityValue(level == nil ? "Unknown" : "Level \(value)")
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct KitSkillIcon: View {
    let kind: SkillKind
    let size: CGFloat
    @Environment(PublicStation.self) private var station

    var body: some View {
        PublicRemoteImage(station.inputs.remoteArt ? CodexDrawerArt.skill(kind) : nil, fit: true) {
            Image(systemName: symbol)
                .fixedPublicFont(.symbol(size == 30 ? 19 : 14, .semibold))
                .foregroundStyle(PublicColor.figureDim)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var symbol: String {
        switch kind {
        case .basic: "hand.raised.fill"
        case .dodge: "chevron.up.2"
        case .assist: "person.2.fill"
        case .special: "sparkle"
        case .chain: "link"
        case .core: "circle.hexagongrid.fill"
        }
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
                VStack(alignment: .leading, spacing: 6) {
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
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .publicSurface(.well(radius: 14))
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
                    HStack(spacing: 6) {
                        Text(expanded ? "Show less" : "\(paragraphs.count - 1) more lines")
                        StationDisclosure(expanded: expanded)
                    }
                    .publicText(BuildStyle.small)
                    .frame(minHeight: PublicMetric.tap)
                    .contentShape(.rect)
                }
                .buttonStyle(AgentsPressStyle())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sensoryFeedback(PublicHaptics.selection, trigger: expanded)
    }
}
