import StationCore
import StationDesignKit
import SwiftUI

struct ShiyuFrontierSheet: View {
    let cycleID: String?

    var body: some View {
        StationDrawer(.workspace) {
            StationDrawerHeader("Shiyu Defense", subtitle: "Critical Node")
            ShiyuFrontierDetails(cycleID: cycleID)
        }
    }
}

struct ShiyuFrontierDetails: View {
    let cycleID: String?
    @Environment(PublicStation.self) private var station

    var body: some View {
        let region = station.inputs.region
        CompanionDetailView(subject: "Shiyu frontiers", load: { await station.loadShiyuFrontiers(cycleID: cycleID) }) { board in
            ShiyuFrontierContent(board: board, format: EndgameFormat(region: region))
                .id(board.cycleID)
        }
        .id(region)
        .id(cycleID)
    }
}

private struct ShiyuFrontierContent: View {
    let board: ShiyuFrontierBoard
    let format: EndgameFormat
    @State private var selectedNumber: Int?

    var body: some View {
        let stage = board.stages.first { $0.number == selectedNumber } ?? board.stages.first
        VStack(alignment: .leading, spacing: PublicMetric.sectionGap) {
            Text(format.range(board.opens, board.closes)).publicText(CodexStyle.muted)
            if let buff = board.buff {
                DisclosureGroup("Cycle buff") {
                    StructuredMechanicVerbatim(mechanic: buff).padding(.top, 8)
                }
                .publicText(CodexStyle.cardTitle)
                .tint(PublicColor.detail)
            }
            if let stage {
                Menu {
                    ForEach(board.stages) { option in
                        Button {
                            selectedNumber = option.number
                        } label: {
                            if option.number == stage.number {
                                Label("Frontier \(option.number)", systemImage: "checkmark")
                            } else {
                                Text("Frontier \(option.number)")
                            }
                        }
                    }
                } label: {
                    CodexMenuLabel(title: "Frontier \(stage.number)")
                }
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .accessibilityLabel("Frontier \(stage.number), choose frontier")
                if let target = stage.target {
                    ShiyuRankTarget(target: target)
                }
                ForEach(stage.encounters) { encounter in
                    ShiyuEncounterCard(encounter: encounter)
                }
            }
        }
        .sensoryFeedback(PublicHaptics.selection, trigger: stage?.number)
    }
}

private struct ShiyuEncounterCard: View {
    let encounter: ShiyuFrontierBoard.Encounter

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(encounter.title).publicText(CodexStyle.cardTitle).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if let level = encounter.enemyLevel {
                    Text("Enemy Lv \(level)").publicText(CodexStyle.muted)
                }
            }
            if !encounter.enemyNames.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(encounter.enemyNames, id: \.self) { enemy in
                        Text(enemy).publicText(CodexStyle.detail)
                    }
                }
            }
            affinityRow("Recommended", encounter.recommendedAttributes)
            affinityRow("Weaknesses", encounter.weaknesses)
            affinityRow("Resistances", encounter.resistances)
            if let target = encounter.target {
                ShiyuRankTarget(target: target)
            }
        }
        .padding(PublicMetric.slabPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.drawerGroup(radius: PublicRadius.drawerGroup))
    }

    @ViewBuilder private func affinityRow(_ title: String, _ attributes: [Attribute]) -> some View {
        if !attributes.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).publicText(CodexStyle.muted)
                PublicFlowLayout(spacing: 5, lineSpacing: 4) {
                    ForEach(Array(attributes.enumerated()), id: \.offset) { _, attribute in
                        CodexAttributePill(attribute: attribute, role: .neutral)
                    }
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}

private struct ShiyuRankTarget: View {
    let target: StructuredMechanic

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("S-rank target").publicText(CodexStyle.bodyStrong)
            StructuredMechanicVerbatim(mechanic: target)
        }
    }
}

struct ShiyuFrontierLink: View {
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                Text("Shiyu Defense frontiers").publicText(CodexStyle.cardTitle)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").publicText(CodexStyle.detail)
            }
            .padding(.horizontal, PublicMetric.slabPadding)
            .frame(minHeight: PublicMetric.tap)
            .contentShape(.rect)
            .publicSurface(.slab())
        }
        .buttonStyle(.plain)
    }
}
