import StationCore
import StationDesignKit
import SwiftUI

struct BuildStats: View {
    let board: BuildBoard
    var isReading = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if board.build == nil || (board.priorityStats.isEmpty && board.remainingStats.isEmpty) {
            Text(isReading ? "Reading \(board.agent.name)’s build…" : "No stats available for \(board.agent.name) yet.")
                .publicText(BuildStyle.body)
        } else {
            let priority = board.priorityStats
            let remaining = board.remainingStats
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(priority.isEmpty ? "Stats" : "Key stats").publicText(BuildStyle.sectionTitle)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text("Outside combat").publicText(BuildStyle.label)
                }
                if !priority.isEmpty {
                    let columns = typeSize.isAccessibilitySize ? 1 : 2
                    Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                        ForEach(Array(stride(from: 0, to: priority.count, by: columns)), id: \.self) { start in
                            GridRow {
                                if columns == 2 && start + 1 < priority.count {
                                    priorityStat(priority[start])
                                    priorityStat(priority[start + 1])
                                } else {
                                    priorityStat(priority[start], wide: true)
                                        .gridCellColumns(columns)
                                }
                            }
                        }
                    }
                }
                if let report = board.report, report.kitFloorApplied,
                   let floor = BuildOverviewWords.kitFloor(from: BuildGrade.Tier(score: report.discScore), to: report.undockedTier) {
                    Text(floor).publicText(BuildStyle.body)
                }
            }
            if !remaining.isEmpty {
                VStack(spacing: 0) {
                    ForEach(remaining, id: \.stat) { stat in
                        if !priority.isEmpty || stat != remaining.first { StationHairline() }
                        HStack(spacing: 10) {
                            BuildStatSymbol(stat: stat.stat)
                            Text(BuildFormat.mainName(stat.stat)).publicText(PublicTextStyle(15, color: PublicColor.figureDim))
                            Spacer(minLength: 4)
                            Text(BuildFormat.amount(stat)).publicText(PublicTextStyle(16, .semibold, tabular: true))
                        }
                        .frame(minHeight: 42)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func priorityStat(_ amount: StatAmount, wide: Bool = false) -> some View {
        let targets = board.report?.kitTargets.filter { $0.stat == amount.stat } ?? []
        let recommendation = amount.stat == .critRate ? board.critRecommendation : nil
        let missed = targets.contains { !$0.isMet } || (recommendation.map { $0 > amount.value } ?? false)
        let horizontal = wide && !typeSize.isAccessibilitySize
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: 6)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
        return VStack(alignment: .leading, spacing: 7) {
            layout {
                HStack(spacing: 6) {
                    BuildStatSymbol(stat: amount.stat)
                    Text(BuildFormat.mainName(amount.stat))
                        .publicText(PublicTextStyle(13, .medium, color: PublicColor.figureDim))
                        .minimumScaleFactor(0.85)
                }
                if horizontal { Spacer(minLength: 0) }
                Text(BuildFormat.amount(amount))
                    .publicText(AgentSheetStyle.tier(horizontal ? 20 : 23))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            ForEach(targets, id: \.self) { target in
                goal(target.target, stat: amount.stat, status: BuildOverviewWords.kitStatus(target),
                     met: target.isMet, reason: target.reason)
            }
            if let recommendation {
                let gap = recommendation - amount.value
                goal(recommendation, stat: amount.stat, status: gap > 0 ? "\(BuildFormat.value(gap, stat: amount.stat)) short" : "Met",
                     met: gap <= 0, reason: "Recommended")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(missed ? PublicColor.amber.opacity(0.06) : PublicColor.black.opacity(0.22), in: .rect(cornerRadius: PublicRadius.drawerTile))
        .overlay {
            if missed { RoundedRectangle(cornerRadius: PublicRadius.drawerTile).strokeBorder(PublicColor.amber.opacity(0.65)) }
        }
        .accessibilityElement(children: .combine)
    }

    private func goal(_ value: Double, stat: StatKind, status: String, met: Bool, reason: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Target \(BuildFormat.value(value, stat: stat))").publicText(BuildStyle.body)
            Label(status, systemImage: met ? "checkmark.circle.fill" : "arrow.up.circle")
                .publicText(BuildStyle.labelStrong, color: met ? PublicColor.up : PublicColor.amber)
            Text(reason).publicText(BuildStyle.small)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct BuildStatSymbol: View {
    let stat: StatKind

    var body: some View {
        Image(systemName: symbol)
            .fixedPublicFont(.symbol(13, .semibold))
            .foregroundStyle(PublicColor.detail)
            .frame(width: 17, height: 17)
            .accessibilityHidden(true)
    }

    private var symbol: String {
        switch stat {
        case .hp, .flatHP, .hpPercent: "heart.fill"
        case .atk, .flatATK, .atkPercent: "bolt.fill"
        case .def, .flatDEF, .defPercent: "shield.fill"
        case .impact, .impactPercent: "burst.fill"
        case .critRate: "scope"
        case .critDMG: "sparkles"
        case .pen, .penRatio: "arrow.up.forward.circle.fill"
        case .anomalyProficiency: "waveform"
        case .anomalyMastery, .anomalyMasteryPercent: "atom"
        case .energyRegen, .energyRegenPercent: "battery.100percent.bolt"
        case .sheerForce: "diamond.fill"
        case .physicalDMG: "circle.hexagongrid.fill"
        case .fireDMG: "flame.fill"
        case .iceDMG: "snowflake"
        case .electricDMG: "bolt.circle.fill"
        case .etherDMG: "hexagon.fill"
        case .windDMG: "wind"
        }
    }
}
