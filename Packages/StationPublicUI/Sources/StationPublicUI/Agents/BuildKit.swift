import StationCore
import StationDesignKit
import SwiftUI

struct BuildKit: View {
    let board: BuildBoard
    @Environment(PublicStation.self) private var station

    var body: some View {
        let name = station.inputs.catalog.agent(board.agent.id)?.fullName ?? board.agent.name
        CompanionDetailView(subject: "agent kit", load: { await station.loadBuildKit(named: name) }) { entry, cachedAt in
            BuildKitSkills(entry: entry, board: board, cachedAt: cachedAt)
            BuildKitCinema(mindscapes: entry.mindscapes, owned: board.agent.mindscape)
        }
        .id(name)
    }
}

private struct BuildKitSkills: View {
    let entry: AgentKitCodexEntry
    let board: BuildBoard
    let cachedAt: Date?
    private let categories: [(AgentSkillCategory, SkillKind)] = [
        (.basic, .basic), (.dodge, .dodge), (.assist, .assist), (.special, .special), (.chain, .chain),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AgentSheetKicker(text: "Skills · Level") {
                if let cachedAt { AgentSavedReference(date: cachedAt) }
            }
            VStack(spacing: 0) {
                ForEach(categories, id: \.0) { category, kind in
                    let moves = entry.moves(in: category)
                    if let main = moves.first {
                        BuildKitDisclosure(
                            title: "\(BuildFormat.skill(kind)) · \(main.name)",
                            extra: moves.count > 1 ? "+\(moves.count - 1)" : nil,
                            level: board.build?.skills[kind].map(String.init) ?? "–"
                        ) {
                            ForEach(Array(moves.enumerated()), id: \.offset) { _, move in
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(move.name).publicText(BuildStyle.rowTitle)
                                    BuildKitMechanic(mechanic: move.description)
                                }
                            }
                        }
                        AgentSheetStyle.hairline.frame(height: 1)
                    }
                }
                if let passive = entry.corePassive {
                    let level = board.build?.skills[.core]
                    BuildKitDisclosure(title: "Core · \(passive.name)", level: BuildFormat.core(level)) {
                        BuildKitMechanic(mechanic: passive.coreEffect(atLevel: level))
                    }
                }
            }
            .padding(.horizontal, 10)
            .publicSurface(AgentSheetStyle.well(14))
            if let ability = entry.additionalAbility {
                BuildKitAbility(ability: ability)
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
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
            BuildKitMechanic(mechanic: ability.effect, maxParagraphs: 1)
            if paragraphs.count > 1 {
                if expanded, let continuation = ability.effect.continuation {
                    BuildKitMechanic(mechanic: continuation)
                }
                Button {
                    withAnimation(PublicMotion.reducedToFade(PublicMotion.tabSnap, reduceMotion)) { expanded.toggle() }
                } label: {
                    Label(expanded ? "Show less" : "\(paragraphs.count - 1) more lines",
                          systemImage: expanded ? "chevron.up" : "chevron.down")
                        .publicText(BuildStyle.small)
                        .frame(minHeight: 38)
                }
                .buttonStyle(AgentsPressStyle())
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(AgentSheetStyle.well(14))
    }
}

private struct BuildKitDisclosure<Content: View>: View {
    let title: String
    var extra: String?
    let level: String
    @ViewBuilder let content: Content
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(PublicMotion.reducedToFade(PublicMotion.tabSnap, reduceMotion)) { expanded.toggle() }
            } label: {
                HStack(spacing: 5) {
                    Text(title).publicText(BuildStyle.rowTitle).lineLimit(1)
                    if let extra { Text(extra).publicText(BuildStyle.small, color: PublicColor.amber) }
                    Spacer(minLength: 3)
                    Text(level).publicText(AgentSheetStyle.tier(15))
                    Image(systemName: "chevron.right")
                        .fixedPublicFont(.text(10, .semibold))
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .foregroundStyle(PublicColor.muted)
                        .frame(width: 14)
                }
                .frame(minHeight: 42)
                .contentShape(.rect)
            }
            .buttonStyle(AgentsPressStyle())
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            if expanded {
                VStack(alignment: .leading, spacing: 12) { content }
                    .padding(.bottom, 10)
            }
        }
    }
}

private struct BuildKitMechanic: View {
    let mechanic: StructuredMechanic
    var maxParagraphs: Int?

    var body: some View {
        let paragraphs = mechanic.paragraphs.prefix(maxParagraphs ?? mechanic.paragraphs.count)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                StructuredMechanicVerbatim.rendered(highlighting(paragraph))
                    .publicText(PublicTextStyle(14, color: PublicColor.figureDim))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func highlighting(_ paragraph: StructuredMechanic.Paragraph) -> StructuredMechanic.Paragraph {
        StructuredMechanic.Paragraph(spans: paragraph.spans.flatMap { span in
            guard span.style == .plain else { return [span] }
            let matches = span.text.matches(of: /\b(?:Ultimate|Perfect Assist|Technique Points)\b/)
            guard !matches.isEmpty else { return [span] }
            var spans: [StructuredMechanic.Span] = []
            var start = span.text.startIndex
            for match in matches {
                if start < match.range.lowerBound {
                    spans.append(.init(text: String(span.text[start..<match.range.lowerBound]), style: .plain))
                }
                spans.append(.init(text: String(span.text[match.range]), style: .highlighted))
                start = match.range.upperBound
            }
            if start < span.text.endIndex {
                spans.append(.init(text: String(span.text[start...]), style: .plain))
            }
            return spans
        })
    }
}

private struct BuildKitCinema: View {
    let mindscapes: [AgentMindscape]
    let owned: Int
    @State private var selection = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !mindscapes.isEmpty {
            ZStack(alignment: .bottom) {
                HStack(spacing: 6) {
                    ForEach(1...6, id: \.self) { level in
                        let bonus = mindscapes.first { $0.level == level }?.skillLevelBonus
                        AgentDrawerTab(title: "M\(level)", readout: bonus.map { "+\($0)" } ?? "—",
                                       selected: selection == level, height: 58) {
                            selection = level
                        }
                    }
                }
                .padding(.horizontal, 12)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("MINDSCAPE CINEMA · M\(selection)").publicText(AgentSheetStyle.sectionLabel)
                        Spacer(minLength: 4)
                        Text(owned == 0 ? "M0 · NONE UNLOCKED" : "M\(owned) UNLOCKED")
                            .publicText(AgentSheetStyle.sectionLabel, color: PublicColor.muted)
                    }
                    if let mindscape = mindscapes.first(where: { $0.level == selection }) {
                        Text(mindscape.name).publicText(BuildStyle.title)
                        BuildKitMechanic(mechanic: mindscape.description)
                    } else {
                        Text("No saved reference").publicText(BuildStyle.small)
                    }
                }
                .padding(EdgeInsets(top: 14, leading: 16, bottom: 16, trailing: 16))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(rgba: 0x17181BFF), in: .rect(cornerRadius: PublicRadius.banner))
                .overlay { RoundedRectangle(cornerRadius: PublicRadius.banner).strokeBorder(Color(rgba: 0xFFFFFF0F)) }
                .padding(.bottom, 38)
            }
            .animation(PublicMotion.reducedToFade(PublicMotion.land, reduceMotion), value: selection)
            .sensoryFeedback(PublicHaptics.segment, trigger: selection)
        }
    }
}
